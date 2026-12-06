"""Upload and download through real S3, FTP, FTPS and SFTP services."""
import argparse
from contextlib import contextmanager
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import io
import json
import os
import pathlib
import socket
import subprocess
import tempfile
import threading
import time
from urllib.parse import unquote
import uuid
import zipfile

import boto3
from botocore.config import Config
from botocore.exceptions import ClientError, ConnectionClosedError, EndpointConnectionError
from pyftpdlib.authorizers import DummyAuthorizer
from pyftpdlib.handlers import FTPHandler, TLS_FTPHandler
from pyftpdlib.servers import FTPServer

from upload_smoke import local_address, read_url, upload


S3_IMAGE = "rustfs/rustfs@sha256:69bd3c4d8d79b74723bfd68c9fbd9085155d4d4b44a5a136d87502f3075cc68c"
SFTP_IMAGE = "atmoz/sftp@sha256:c5fb9e4beb8b7054a4c0b65c5e11df47cc20da95ad6002e88aecff62bab06372"
USERNAME = "grab-fixture"
PASSWORD = "local-test-password"


@contextmanager
def container(image, port, options=(), arguments=()):
    name = "grab-transfer-" + uuid.uuid4().hex[:8]
    address = local_address()
    subprocess.run(["docker", "run", "--rm", "--detach", "--name", name,
                    "--publish", f"{address}:{port}", *options, image, *arguments],
                   stdout=subprocess.DEVNULL, check=True, timeout=120)
    try:
        yield name, address
    except Exception:
        subprocess.run(["docker", "logs", "--tail", "30", name], check=False, timeout=10)
        raise
    finally:
        subprocess.run(["docker", "rm", "-f", name], stdout=subprocess.DEVNULL, check=False, timeout=30)


@contextmanager
def public_files(directory):
    handler = partial(SimpleHTTPRequestHandler, directory=directory)
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}"
        finally:
            server.shutdown()
            thread.join(timeout=5)


@contextmanager
def ftp(directory, tls_files=None):
    authorizer = DummyAuthorizer()
    authorizer.add_user(USERNAME, PASSWORD, directory, perm="elwm")
    if tls_files:
        class Handler(TLS_FTPHandler):
            certfile, keyfile = map(str, tls_files)
            tls_control_required = tls_data_required = True
    else:
        class Handler(FTPHandler):
            pass
    Handler.authorizer = authorizer
    server = FTPServer(("127.0.0.1", 0), Handler)
    stop = threading.Event()

    def serve():
        while not stop.is_set():
            server.serve_forever(timeout=0.1, blocking=False, handle_exit=False)

    thread = threading.Thread(target=serve)
    thread.start()
    try:
        yield f"ftp://127.0.0.1:{server.socket.getsockname()[1]}"
    finally:
        stop.set()
        thread.join(timeout=5)
        server.close_all()


def wait_until(get, exceptions):
    deadline = time.monotonic() + 35
    while time.monotonic() < deadline:
        try:
            return get()
        except exceptions:
            time.sleep(0.3)
    raise RuntimeError("Test service did not become ready")


def test_s3(grab, settings, sample, env):
    with container(S3_IMAGE, 9000, options=(
        "-e", f"RUSTFS_ACCESS_KEY={USERNAME}", "-e", f"RUSTFS_SECRET_KEY={PASSWORD}",
    )) as (_, address):
        endpoint = "http://" + address
        s3 = boto3.client("s3", endpoint_url=endpoint, region_name="us-east-1", aws_access_key_id=USERNAME,
                          aws_secret_access_key=PASSWORD, config=Config(
                              retries={"total_max_attempts": 1}, connect_timeout=3,
                              s3={"addressing_style": "path"},
                          ))
        wait_until(s3.list_buckets, (ClientError, ConnectionClosedError, EndpointConnectionError))
        s3.create_bucket(Bucket="grab")
        s3.put_bucket_policy(Bucket="grab", Policy=json.dumps({
            "Version": "2012-10-17", "Statement": [{
                "Effect": "Allow", "Principal": "*", "Action": "s3:GetObject", "Resource": "arn:aws:s3:::grab/shared/*",
            }],
        }))
        base = endpoint + "/grab/shared"
        settings.write_text(json.dumps({
            "provider": "s3", "remoteUrl": base, "shareBaseUrl": base, "retentionDays": 7,
            "username": USERNAME, "secret": PASSWORD,
        }), encoding="utf-8")
        share = upload(grab, sample, env, base, "/")
        assert read_url(share)[0] == sample.read_bytes()
        key = "shared/" + unquote(share.removeprefix(base + "/"))
        assert s3.get_object_tagging(Bucket="grab", Key=key)["TagSet"] == [
            {"Key": "grab-retention-days", "Value": "7"},
        ]


def test_ftp(grab, settings, sample, env, working):
    directory = working / "ftp"
    directory.mkdir()
    cert, key = working / "tls.pem", working / "tls.key"
    subprocess.run(["openssl", "req", "-x509", "-nodes", "-newkey", "rsa:2048", "-days", "1",
                    "-subj", "/CN=127.0.0.1", "-addext", "subjectAltName=IP:127.0.0.1",
                    "-keyout", key, "-out", cert], check=True, capture_output=True)
    env = {**env, "CURL_CA_BUNDLE": str(cert)}
    with public_files(directory) as public:
        for provider, tls in (("ftp", None), ("ftps", (cert, key))):
            with ftp(directory, tls) as endpoint:
                settings.write_text(json.dumps({
                    "provider": provider, "remoteUrl": endpoint, "shareBaseUrl": public,
                    "username": USERNAME, "secret": PASSWORD,
                }), encoding="utf-8")
                assert read_url(upload(grab, sample, env, public, "/"))[0] == sample.read_bytes()


def test_sftp(grab, settings, sample, env, working):
    directory = working / "sftp"
    directory.mkdir()
    with public_files(directory) as public, container(SFTP_IMAGE, 22, options=(
        "--mount", f"type=bind,source={directory},target=/home/{USERNAME}/upload",
    ), arguments=(f"{USERNAME}:{PASSWORD}:{os.getuid()}:{os.getgid()}:upload",)) as (name, address):
        host, port = address.split(":")
        host_key = wait_until(lambda: subprocess.check_output(
            ["docker", "exec", name, "cat", "/etc/ssh/ssh_host_ed25519_key.pub"],
            text=True, stderr=subprocess.DEVNULL,
        ).strip(), (subprocess.CalledProcessError,))
        def connect_ssh():
            with socket.create_connection((host, int(port)), timeout=1) as client:
                if not client.recv(256).startswith(b"SSH-"):
                    raise OSError("SSH server has not started yet")

        wait_until(connect_ssh, (OSError,))
        known = working / "known_hosts"
        known.write_text(f"[{host}]:{port} {host_key}\n", encoding="utf-8")
        settings.write_text(json.dumps({
            "provider": "sftp", "remoteUrl": f"sftp://{address}/upload", "shareBaseUrl": public,
            "username": USERNAME, "secret": PASSWORD, "knownHosts": str(known),
        }), encoding="utf-8")

        folder = working / "archive me"
        folder.mkdir()
        (folder / sample.name).write_bytes(sample.read_bytes())
        zip_bytes, _ = read_url(upload(grab, folder, env, public, "/"))
        with zipfile.ZipFile(io.BytesIO(zip_bytes)) as archive:
            assert archive.read(f"{folder.name}/{sample.name}") == sample.read_bytes()
        known.write_text("", encoding="utf-8")
        denied = subprocess.run([grab, "upload", sample], env=env, capture_output=True, timeout=20)
        assert denied.returncode != 0, "SFTP accepted an untrusted host key"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--grab", required=True, type=pathlib.Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="grab-transfers-") as temp:
        working = pathlib.Path(temp)
        settings = working / "grab.json"
        sample = working / "hi + ◌ ä.txt"
        sample.write_bytes(b"Grab direct upload")
        env = {**os.environ, "GRAB_CONFIG_FILE": str(settings)}
        env.pop("GRAB_SERVER_URL", None)
        test_s3(args.grab.resolve(), settings, sample, env)
        test_ftp(args.grab.resolve(), settings, sample, env, working)
        test_sftp(args.grab.resolve(), settings, sample, env, working)


if __name__ == "__main__":
    main()
