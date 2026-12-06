"""Configure Authentik in kind and sign the real CLI into the installed grab chart."""
from contextlib import contextmanager
import json
import os
import pathlib
import secrets
import subprocess
import time

from playwright.sync_api import sync_playwright

from upload_smoke import check_unauthenticated, cli_sign_in, local_address, read_url, upload, wait_until_expired


FIXTURES = pathlib.Path(__file__).with_name("fixtures")
HOST = "authentik.default.svc.cluster.local"


@contextmanager
def install_authentik(kubectl, working, public_url):
    port = local_address().rsplit(":", 1)[-1]
    origin = f"https://{HOST}:{port}"
    issuer = origin + "/application/o/grab/"

    def kubectl_run(*args):
        subprocess.run(kubectl + list(args), check=True)

    key, cert = working / "authentik.key", working / "authentik.crt"
    subprocess.run(["openssl", "req", "-x509", "-nodes", "-newkey", "rsa:2048", "-days", "1",
                    "-subj", f"/CN={HOST}", "-addext", f"subjectAltName=DNS:{HOST}",
                    "-keyout", key, "-out", cert], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    password, secret = secrets.token_urlsafe(24), secrets.token_urlsafe(32)
    blueprint = working / "grab.yaml"
    blueprint.write_text((FIXTURES / "authentik-blueprint.yaml").read_text()
                         .replace("@PUBLIC_URL@", public_url).replace("@CLIENT_SECRET@", secret))
    variables = working / "authentik.env"
    variables.write_text("\n".join(f"{key}={value}" for key, value in {
        "AUTHENTIK_SECRET_KEY": secrets.token_urlsafe(64),
        "AUTHENTIK_WEB__BASE_URL": origin,
        "AUTHENTIK_POSTGRESQL__HOST": "127.0.0.1",
        "AUTHENTIK_POSTGRESQL__USER": "authentik",
        "AUTHENTIK_POSTGRESQL__NAME": "authentik",
        "AUTHENTIK_POSTGRESQL__PASSWORD": secrets.token_urlsafe(32),
        "AUTHENTIK_BOOTSTRAP_PASSWORD": password,
        "AUTHENTIK_DISABLE_STARTUP_ANALYTICS": "true",
        "AUTHENTIK_ERROR_REPORTING__ENABLED": "false",
    }.items()))
    client_secret = working / "oidc-client"
    client_secret.write_text(secret)
    kubectl_run("create", "secret", "generic", "authentik-env", f"--from-env-file={variables}")
    kubectl_run("create", "secret", "tls", "authentik-tls", f"--cert={cert}", f"--key={key}")
    kubectl_run("create", "secret", "generic", "grab-oidc", f"--from-file=client-secret={client_secret}")
    kubectl_run("create", "configmap", "authentik-ca", f"--from-file=authentik.crt={cert}")
    kubectl_run("create", "configmap", "authentik-test", f"--from-file=grab.yaml={blueprint}",
                f"--from-file=default.conf={FIXTURES / 'authentik-nginx.conf'}")
    manifest = working / "authentik.yaml"
    manifest.write_text((FIXTURES / "authentik.yaml").read_text().replace("@AUTHENTIK_PORT@", port))
    kubectl_run("apply", "-f", str(manifest))
    kubectl_run("wait", "--for=condition=Ready", "pod/authentik", "--timeout=240s")

    with subprocess.Popen(kubectl + ["port-forward", "--address", "127.0.0.1",
                                     "svc/authentik", f"{port}:{port}"], stdout=subprocess.DEVNULL) as forward:
        try:
            discovery = issuer + ".well-known/openid-configuration"
            deadline = time.monotonic() + 180
            while time.monotonic() < deadline and forward.poll() is None:
                result = subprocess.run(["curl", "--silent", "--fail", "--max-time", "3", "--noproxy", HOST,
                                         "--connect-to", f"{HOST}:{port}:127.0.0.1:{port}",
                                         "--cacert", cert, discovery], capture_output=True, text=True)
                if result.returncode == 0:
                    metadata = json.loads(result.stdout)
                    assert metadata["issuer"] == issuer, metadata
                    break
                time.sleep(2)
            else:
                raise RuntimeError("Authentik's Grab provider did not become ready")
            yield issuer, password
        finally:
            forward.terminate()


def test_authentik(grab, working, public_url, password):
    check_unauthenticated(public_url)
    config = working / "grab.json"
    config.write_text(json.dumps({"serverUrl": public_url}), encoding="utf-8")
    env = {**os.environ, "GRAB_CONFIG_FILE": str(config), "GRAB_SERVER_URL": public_url}
    env.pop("GRAB_TOKEN", None)
    with sync_playwright() as playwright, playwright.chromium.launch(
        args=[f"--host-resolver-rules=MAP {HOST} 127.0.0.1", "--no-proxy-server"],
    ) as browser:
        page = browser.new_page(ignore_https_errors=True)

        def submit(selector, value):
            field = page.locator(selector)
            field.click()
            page.keyboard.insert_text(value)
            if field.input_value() != value:
                raise AssertionError("Authentik did not accept the entered form value")
            form = page.locator("form").filter(has=field)
            with page.expect_response(lambda response: response.request.method == "POST"
                                      and "/api/v3/flows/executor/" in response.url, timeout=10000) as submitted:
                field.press("Enter")
            if value not in submitted.value.request.post_data_json.values():
                raise AssertionError("Authentik did not submit the entered form value")

        def browse(url):
            page.goto(url, wait_until="domcontentloaded")
            try:
                submit("input[name=uidField]", "akadmin")
                submit("ak-stage-password input[type=password]", password)
                page.wait_for_url("http://127.0.0.1:*/callback?**", timeout=25000)
            except Exception:
                print(page.locator("body").aria_snapshot().replace(password, "[redacted]"), flush=True)
                raise
            assert "Return to grab to finish signing in." in page.locator("body").inner_text()

        cli_sign_in(grab, env, browse)

    contents = b"Authenticated by Authentik"
    sample = working / "authentik.txt"
    sample.write_bytes(contents)
    short = upload(grab, sample, env, public_url)
    assert read_url(short)[0] == contents
    wait_until_expired(short)
    config.write_text(json.dumps({"serverUrl": public_url, "retentionDays": 1}), encoding="utf-8")
    durable = upload(grab, sample, env, public_url)
    assert read_url(durable)[0] == contents
    return durable, short, sample, env
