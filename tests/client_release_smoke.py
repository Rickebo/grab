"""Run an extracted release with the Qt and vcpkg build environment removed."""
import argparse
from contextlib import contextmanager
import errno
import io
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import sys
import tarfile
import tempfile
import time
import zipfile

from upload_smoke import TEST_TOKEN, local_address, read_url, run_server, upload


@contextmanager
def extracted_workspace():
    workspace = tempfile.TemporaryDirectory(prefix="grab-release-smoke-")
    try:
        yield Path(workspace.name)
    finally:
        for attempt in range(6):
            try:
                workspace.cleanup()
                break
            except OSError as error:
                locked_dll = sys.platform == "win32" and isinstance(error, PermissionError)
                finder_metadata = sys.platform == "darwin" and error.errno == errno.ENOTEMPTY
                if attempt == 5 or not (locked_dll or finder_metadata):
                    raise
                time.sleep(1)


def verify_bundle(app):
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)

    # The runner can resolve Homebrew paths that won't exist on a user's Mac.
    for path in app.rglob("*"):
        if not path.is_file() or path.is_symlink():
            continue
        with path.open("rb") as stream:
            magic = stream.read(4)
        if magic not in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
            continue
        commands = subprocess.check_output(["otool", "-l", path], text=True)
        load_paths = re.findall(
            r"\bcmd LC_(?:LOAD_(?:WEAK_|UPWARD_)?DYLIB|REEXPORT_DYLIB)\n"
            r"\s+cmdsize \d+\n\s+name (/.*?) \(offset \d+\)",
            commands,
        )
        for dependency in load_paths:
            assert dependency.startswith(("/usr/lib/", "/System/Library/")), (path, dependency)


def verify_gui(command, env):
    with subprocess.Popen(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as app:
        try:
            output, _ = app.communicate(timeout=5)
        except subprocess.TimeoutExpired:
            if sys.platform == "win32" and len(command) > 1:
                subprocess.run(["taskkill", "/F", "/T", "/PID", str(app.pid)], check=True)
            else:
                app.terminate()
            app.communicate(timeout=10)
        else:
            raise AssertionError(f"{command[0]} exited during startup ({app.returncode}): {output!r}")


def verify_sftp(grab, config, sample, env):
    known_hosts = config.with_name("known_hosts")
    known_hosts.touch()
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        listener.settimeout(8)
        port = listener.getsockname()[1]
        config.write_text(json.dumps({
            "provider": "sftp",
            "remoteUrl": f"sftp://127.0.0.1:{port}/",
            "shareBaseUrl": "https://grab.example/",
            "username": "fixture",
            "knownHosts": str(known_hosts),
        }))
        with subprocess.Popen([grab, "upload", sample], env=env, stderr=subprocess.PIPE) as client:
            try:
                # TCP acceptance proves the packaged libcurl recognized SFTP and attempted a connection.
                connection, _ = listener.accept()
                connection.close()
                client.communicate(timeout=10)
                assert client.returncode != 0, "SFTP succeeded without an SSH handshake"
            finally:
                if client.poll() is None:
                    client.kill()


def verify(archive, released_version, grabd, window_fixture=None, native_output=None):
    with extracted_workspace() as working:
        extracted = working / "app"
        extracted.mkdir()
        if sys.platform == "darwin":
            subprocess.run(["ditto", "-x", "-k", archive, extracted], check=True)
            app = extracted / "Grab.app"
            verify_bundle(app)
            binaries = app / "Contents" / "MacOS"
        elif sys.platform == "win32":
            with zipfile.ZipFile(archive) as contents:
                contents.extractall(extracted)
            binaries = extracted / "bin"
            for runtime in ("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll"):
                assert (binaries / runtime).is_file(), f"The Windows package is missing {runtime}"
        else:
            with tarfile.open(archive, "r:gz") as contents:
                contents.extractall(extracted, filter="data")
            binaries = extracted / "bin"

        env = {key: value for key, value in os.environ.items()
               if not key.startswith(("QT_", "QML", "DYLD_", "GRAB_")) and not key.lower().endswith("_proxy")}
        if sys.platform == "win32":
            env["PATH"] = str(Path(os.environ["SystemRoot"]) / "System32")
        elif sys.platform == "darwin":
            env["PATH"] = "/usr/bin:/bin"
        else:
            env.update(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software")
        suffix = ".exe" if sys.platform == "win32" else ""
        grab = binaries / f"grab{suffix}"
        desktop = binaries / f"grab-desktop{suffix}"
        version = subprocess.check_output([grab, "--version"], env=env, text=True, timeout=10)
        assert version.strip() == f"grab {released_version}", version

        server = local_address()
        url = f"http://{server}"
        config = working / "grab.json"
        config.write_text(json.dumps({"serverUrl": url, "token": TEST_TOKEN}))
        env["GRAB_CONFIG_FILE"] = str(config)
        folder = working / "release-sample"
        folder.mkdir()
        (folder / "test.txt").write_bytes(b"packaged grab")

        with run_server(grabd, working / "data", server, url, env):
            link = upload(grab, folder, env, url)
            with zipfile.ZipFile(io.BytesIO(read_url(link)[0])) as uploaded:
                assert uploaded.read("release-sample/test.txt") == b"packaged grab"
            verify_gui([desktop], env)
            verify_gui([grab, "settings"], env)
            if window_fixture:
                from native_desktop import verify as verify_native

                verify_native(extracted, desktop, window_fixture, config, url, env, native_output)
        verify_sftp(grab, config, folder / "test.txt", env)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", required=True, type=Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--grabd", required=True, type=Path)
    parser.add_argument("--window-fixture", type=Path)
    parser.add_argument("--native-output", type=Path)
    args = parser.parse_args()
    if bool(args.window_fixture) != bool(args.native_output):
        parser.error("--window-fixture and --native-output must be supplied together")
    verify(args.archive.resolve(), args.version, args.grabd.resolve(),
           args.window_fixture and args.window_fixture.resolve(), args.native_output)
