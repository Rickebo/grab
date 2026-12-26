"""Exercise the CLI, desktop UI and Go server over a real local HTTP connection."""
import argparse
from contextlib import contextmanager
import io
import json
import os
import pathlib
import socket
import subprocess
import tarfile
import tempfile
import time
import urllib.error
import urllib.request
import zipfile


TEST_TOKEN = "grab-integration-test"
DESKTOP_TESTS = pathlib.Path(__file__).resolve().parent / "desktop"


def local_address():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return f"127.0.0.1:{sock.getsockname()[1]}"


def read_url(url):
    with urllib.request.urlopen(url, timeout=3) as response:
        return response.read(), response.headers


def wait_for_server(server, url):
    for _ in range(100):
        if server.poll() is not None:
            raise RuntimeError(f"server exited with status {server.returncode}")
        try:
            read_url(url + "/healthz")
            return
        except (urllib.error.URLError, TimeoutError):
            time.sleep(0.1)
    raise RuntimeError("local server failed to start")


def upload(grab, path, env, url, share_path="/s/"):
    link = subprocess.check_output(
        [grab, "upload", "--", str(path)], env=env, text=True, timeout=20
    ).strip()
    if not link.startswith(url + share_path):
        raise AssertionError(f"unexpected share URL: {link}")
    return link


def cli_sign_in(grab, env, browse, *, expect_success=True):
    with subprocess.Popen([grab, "login"], env=env, stderr=subprocess.PIPE, text=True) as process:
        try:
            assert "Open this address" in process.stderr.readline()
            url = process.stderr.readline().strip()
            browse(url)
            _, message = process.communicate(timeout=20)
            assert (process.returncode == 0) == expect_success, message
        finally:
            if process.poll() is None:
                process.kill()


def check_unauthenticated(url):
    try:
        urllib.request.urlopen(urllib.request.Request(url + "/api/v1/uploads?name=unauthorized.txt", data=b"no"), timeout=5)
    except urllib.error.HTTPError as error:
        assert error.code == 401
    else:
        raise AssertionError("Anonymous upload succeeded")


@contextmanager
def run_server(grabd, data, address, url, env):
    server = subprocess.Popen(
        [grabd, "-data", str(data), "-listen", address, "-public-url", url,
         "-retention=24h", "-max-retention=72h"], env={**env, "GRAB_TOKEN": TEST_TOKEN}
    )
    try:
        wait_for_server(server, url)
        yield
    finally:
        server.terminate()
        try:
            server.wait(timeout=10)
        except subprocess.TimeoutExpired:
            server.kill()
            server.wait(timeout=5)


def run_desktop(test, env, url, config):
    subprocess.run([test, "-input", str(DESKTOP_TESTS)], check=True, timeout=90, env={
        **env,
        "QT_QPA_PLATFORM": "offscreen",
        "QT_QUICK_BACKEND": "software",
        "QT_QUICK_CONTROLS_STYLE": "Basic",
        "GRAB_TEST_URL": url,
        "GRAB_TEST_TOKEN": TEST_TOKEN,
    })
    settings = json.loads(config.read_text(encoding="utf-8"))
    assert settings.items() >= {
        "provider": "http", "serverUrl": url, "token": TEST_TOKEN,
        "retentionDays": 2, "archiveFormat": "tar.zst",
    }.items()


def wait_until_expired(link):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        try:
            read_url(link)
        except urllib.error.HTTPError as error:
            if error.code == 404:
                return
            raise
        time.sleep(0.15)
    raise AssertionError("the short-lived upload remains available")


def post_upload(url, payload, query, token=TEST_TOKEN):
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    request = urllib.request.Request(url + "/api/v1/uploads?" + query, data=payload, headers=headers)
    with urllib.request.urlopen(request, timeout=3) as response:
        return json.load(response)["url"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--grab", required=True, type=lambda s: str(pathlib.Path(s).resolve()))
    parser.add_argument("--grabd", required=True, type=lambda s: str(pathlib.Path(s).resolve()))
    parser.add_argument("--desktop-test", type=lambda s: str(pathlib.Path(s).resolve()))
    args = parser.parse_args()
    address = local_address()
    url = f"http://{address}"
    env = os.environ.copy()
    for key in ("DISPLAY", "WAYLAND_DISPLAY", "GRAB_SERVER_URL", "GRAB_TOKEN"):
        env.pop(key, None)

    with tempfile.TemporaryDirectory() as working:
        workspace = pathlib.Path(working)
        config = workspace / "config.json"
        env["GRAB_CONFIG_FILE"] = str(config)
        data = workspace / "storage"
        with run_server(args.grabd, data, address, url, env):
            if args.desktop_test:
                run_desktop(args.desktop_test, env, url, config)
            else:
                config.write_text(json.dumps({"serverUrl": url, "token": TEST_TOKEN,
                                               "archiveFormat": "tar.zst"}), encoding="utf-8")

            saved = config.read_bytes()
            for overrides, code, message in [
                ({}, 0, "Upload token accepted"),
                ({"GRAB_TOKEN": "invalid"}, 1, "rejected the upload token"),
                ({"GRAB_CONFIG_FILE": str(workspace / "no-token.json"), "GRAB_SERVER_URL": url},
                 1, "Browser sign-in is unavailable"),
            ]:
                result = subprocess.run([args.grab, "login"], env={**env, **overrides},
                                        capture_output=True, text=True, timeout=15)
                assert result.returncode == code and message in result.stderr, result.stderr
                assert config.read_bytes() == saved

            file = workspace / "résumé + 50%.txt"
            file.write_bytes(b"grab test data\n")
            durable_link = upload(args.grab, file, env, url)
            content, headers = read_url(durable_link)
            assert content == file.read_bytes()
            assert "attachment" in headers["Content-Disposition"]
            assert "50%" in headers["Content-Disposition"].replace("%25", "%")

            folder = workspace / "test folder"
            folder.mkdir()
            (folder / "test.txt").write_bytes(b"archive contents")
            (folder / ".hidden").write_bytes(b"hidden contents")
            (folder / "empty").mkdir()
            if os.name != "nt":
                (folder / "linked.txt").symlink_to(file)
            content, headers = read_url(upload(args.grab, folder, env, url))
            assert "test folder.tar.zst" in headers["Content-Disposition"]
            with tarfile.open(fileobj=io.BytesIO(content), mode="r:zst") as archive:
                assert archive.extractfile("test folder/test.txt").read() == b"archive contents"
                assert archive.extractfile("test folder/.hidden").read() == b"hidden contents"
                assert archive.getmember("test folder/empty").isdir()
                assert "test folder/linked.txt" not in archive.getnames()

            settings = json.loads(config.read_text(encoding="utf-8"))
            settings["archiveFormat"] = "zip"
            config.write_text(json.dumps(settings), encoding="utf-8")
            content, headers = read_url(upload(args.grab, folder, env, url))
            assert headers["Content-Type"] == "application/octet-stream"
            with zipfile.ZipFile(io.BytesIO(content)) as archive:
                assert archive.read("test folder/test.txt") == b"archive contents"
                assert archive.read("test folder/.hidden") == b"hidden contents"
                assert archive.getinfo("test folder/empty/").is_dir()
                assert "test folder/linked.txt" not in archive.namelist()

            short_link = post_upload(url, b"temporary", "name=short.txt&retention_seconds=4")
            short_object = data / "objects" / short_link.rsplit("/", 1)[-1]
            assert read_url(short_link)[0] == b"temporary"
            assert short_object.is_file()
            wait_until_expired(short_link)

        with run_server(args.grabd, data, address, url, env):
            assert read_url(durable_link)[0] == file.read_bytes()
            wait_until_expired(short_link)
            deadline = time.monotonic() + 5
            while short_object.exists() and time.monotonic() < deadline:
                time.sleep(0.1)
            assert not short_object.exists(), "startup cleanup retained an expired object"


if __name__ == "__main__":
    main()
