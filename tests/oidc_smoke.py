"""Exercise the desktop and CLI sign-in against grabd and a signed test OIDC issuer."""
import argparse
import base64
from contextlib import contextmanager
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import pathlib
import secrets
import subprocess
import tempfile
import threading
import time
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlencode, urlsplit

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import padding, rsa

from upload_smoke import (
    DESKTOP_TESTS, check_unauthenticated, cli_sign_in, local_address, read_url, upload, wait_for_server,
)


def b64(data):
    return base64.urlsafe_b64encode(data).decode().rstrip("=")


class Issuer(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send_json(self, data, status=200):
        body = json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        target = urlsplit(self.path)
        issuer = self.server.issuer
        if target.path == "/.well-known/openid-configuration":
            self.send_json({
                "issuer": issuer, "authorization_endpoint": issuer + "/authorize",
                "token_endpoint": issuer + "/token", "jwks_uri": issuer + "/keys",
                "id_token_signing_alg_values_supported": ["RS256"],
            })
        elif target.path == "/keys":
            key = self.server.key.public_key().public_numbers()
            self.send_json({"keys": [{
                "kty": "RSA", "kid": "test-key", "alg": "RS256", "use": "sig",
                "e": b64(key.e.to_bytes(3)), "n": b64(key.n.to_bytes(256)),
            }]})
        elif target.path == "/authorize":
            fields = parse_qs(target.query)
            if (fields["client_id"] != ["grab"] or fields["scope"] != ["openid"]
                    or fields["response_type"] != ["code"] or fields["code_challenge_method"] != ["S256"]):
                return self.send_error(400)
            result = {"state": fields["state"][0]}
            if self.server.deny_login:
                result["error"] = "access_denied"
            else:
                code = secrets.token_urlsafe(32)
                self.server.codes[code] = fields
                result["code"] = code
            self.send_response(302)
            self.send_header("Location", fields["redirect_uri"][0] + "?" + urlencode(result))
            self.send_header("Content-Length", "0")
            self.end_headers()
        else:
            self.send_error(404)

    def do_POST(self):
        if self.path != "/token":
            return self.send_error(404)
        parameters = parse_qs(self.rfile.read(int(self.headers["Content-Length"])).decode())
        if self.headers.get("Authorization") != "Basic " + base64.b64encode(b"grab:grab-secret").decode():
            return self.send_json({"error": "invalid_client"}, status=401)
        flow = self.server.codes.pop(parameters.get("code", [""])[0], None)
        if (not flow or parameters["grant_type"] != ["authorization_code"]
                or parameters["redirect_uri"] != flow["redirect_uri"]
                or [b64(hashlib.sha256(parameters["code_verifier"][0].encode()).digest())] != flow["code_challenge"]):
            return self.send_json({"error": "invalid_grant"}, status=400)
        now = int(time.time())
        fields = {
            "iss": self.server.issuer, "sub": "uploader", "aud": "grab",
            "nonce": flow["nonce"][0], "iat": now, "exp": now + 300,
        }
        jwt = ".".join(b64(json.dumps(part).encode()) for part in (
            {"alg": "RS256", "kid": "test-key"}, fields,
        ))
        signature = self.server.key.sign(jwt.encode(), padding.PKCS1v15(), hashes.SHA256())
        self.send_json({"access_token": "fixture-access-token", "token_type": "Bearer", "id_token": jwt + "." + b64(signature)})


@contextmanager
def issuer():
    with ThreadingHTTPServer(("127.0.0.1", 0), Issuer) as server:
        server.issuer = f"http://127.0.0.1:{server.server_port}"
        server.codes = {}
        server.deny_login = False
        server.key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        client = threading.Thread(target=server.serve_forever)
        client.start()
        try:
            yield server
        finally:
            server.shutdown()
            client.join(timeout=5)


def check_browser_rejected(url):
    try:
        read_url(url)
    except HTTPError as error:
        assert error.code == 400
        assert b"Sign-in failed" in error.read()
    else:
        raise AssertionError("The browser accepted the rejected sign-in")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--grab", required=True, type=pathlib.Path)
    parser.add_argument("--grabd", required=True, type=pathlib.Path)
    parser.add_argument("--desktop-test", required=True, type=pathlib.Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="grab-oidc-") as temp, issuer() as provider:
        root = pathlib.Path(temp)
        address = local_address()
        url = f"http://{address}"
        config = root / "grab.json"
        config.write_text(json.dumps({"serverUrl": url}), encoding="utf-8")
        env = os.environ.copy()
        env.pop("GRAB_TOKEN", None)
        env.pop("GRAB_TEST_TOKEN", None)
        env.update(GRAB_CONFIG_FILE=str(config), GRAB_SERVER_URL=url, GRAB_TEST_URL=url,
                   GRAB_OIDC_ISSUER=provider.issuer, GRAB_OIDC_CLIENT_ID="grab",
                   GRAB_OIDC_CLIENT_SECRET="grab-secret", QT_QPA_PLATFORM="offscreen",
                   QT_QUICK_BACKEND="software")
        command = [args.grabd.resolve(), "-data", str(root / "data"), "-listen", address,
                   "-public-url", url, "-retention=24h", "-max-retention=72h"]
        with subprocess.Popen(command, env=env) as server:
            try:
                wait_for_server(server, url)
                check_unauthenticated(url)
                sample = root / "example.txt"
                sample.write_bytes(b"browser-authenticated upload")
                provider.deny_login = True
                cli_sign_in(args.grab.resolve(), env, check_browser_rejected, expect_success=False)
                provider.deny_login = False
                cli_sign_in(args.grab.resolve(), env, read_url)
                share = upload(args.grab.resolve(), sample, env, url)
                assert read_url(share)[0] == sample.read_bytes()

                subprocess.run([args.grab.resolve(), "logout"], check=True, env=env, timeout=10)
                result = subprocess.run([args.grab.resolve(), "upload", sample], env=env, text=True,
                                        capture_output=True, timeout=10)
                assert result.returncode != 0 and "Sign in again" in result.stderr
                config.unlink()
                subprocess.run([args.desktop_test.resolve(), "-input", DESKTOP_TESTS], env=env, check=True, timeout=120)
            finally:
                server.terminate()
                server.wait(timeout=10)


if __name__ == "__main__":
    main()
