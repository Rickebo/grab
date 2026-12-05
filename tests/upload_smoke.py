"""Exercise the packaged CLI and Go server over a real local HTTP connection."""
import argparse
import io
import json
import os
import pathlib
import socket
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
import zipfile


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


def fetch_upload(grab, path, env):
    link = subprocess.check_output(
        [grab, "upload", "--", str(path)], env=env, text=True, timeout=20
    ).strip()
    if not link.startswith(env["GRAB_SERVER_URL"] + "/s/"):
        raise AssertionError(f"unexpected share URL: {link}")
    return read_url(link)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--grab", required=True, type=lambda s: str(pathlib.Path(s).resolve()))
    parser.add_argument("--grabd", required=True, type=lambda s: str(pathlib.Path(s).resolve()))
    args = parser.parse_args()
    address = local_address()
    url = f"http://{address}"
    env = os.environ.copy()
    env.update(GRAB_SERVER_URL=url, GRAB_TOKEN="grab-integration-test")
    for display in ("DISPLAY", "WAYLAND_DISPLAY"):
        env.pop(display, None)

    with tempfile.TemporaryDirectory() as working:
        workspace = pathlib.Path(working)
        env["GRAB_CONFIG_FILE"] = str(workspace / "config.json")
        data = workspace / "storage"
        server = subprocess.Popen(
            [args.grabd, "-data", str(data), "-listen", address, "-public-url", url], env=env
        )
        try:
            wait_for_server(server, url)
            file = workspace / "résumé + 50%.txt"
            file.write_bytes(b"grab test data\n")
            content, headers = fetch_upload(args.grab, file, env)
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
            content, headers = fetch_upload(args.grab, folder, env)
            assert headers["Content-Type"] == "application/octet-stream"
            with zipfile.ZipFile(io.BytesIO(content)) as archive:
                assert archive.read("test folder/test.txt") == b"archive contents"
                assert archive.read("test folder/.hidden") == b"hidden contents"
                assert archive.getinfo("test folder/empty/").is_dir()
                assert "test folder/linked.txt" not in archive.namelist()

            pathlib.Path(env["GRAB_CONFIG_FILE"]).write_text(
                json.dumps({"archiveFormat": "tar.zst"}), encoding="utf-8"
            )
            content, headers = fetch_upload(args.grab, folder, env)
            assert content.startswith(bytes.fromhex("28 b5 2f fd"))
            assert "test folder.tar.zst" in headers["Content-Disposition"]
        finally:
            server.terminate()
            server.wait(timeout=25)


if __name__ == "__main__":
    main()
