"""Install the chart on a disposable kind cluster, then exercise the HTTP service."""
import argparse
from contextlib import ExitStack, contextmanager
import json
import pathlib
import subprocess
import tempfile
import urllib.error
import urllib.request
import uuid

from upload_smoke import TEST_TOKEN, local_address, post_upload, read_url, upload, wait_for_server, wait_until_expired


@contextmanager
def forward(kubectl, port):
    with subprocess.Popen(kubectl + ["port-forward", "svc/grab", f"{port}:8080"],
                          stdout=subprocess.DEVNULL) as process:
        try:
            wait_for_server(process, f"http://127.0.0.1:{port}")
            yield
        finally:
            process.terminate()


def run_cluster(chart, image, load, grab=None):
    repository, tag = image.rsplit(":", 1)
    port = local_address().rsplit(":", 1)[-1]
    url = f"http://127.0.0.1:{port}"
    cluster = "grab-smoke-" + uuid.uuid4().hex[:8]
    with tempfile.TemporaryDirectory() as working:
        kubeconfig = str(pathlib.Path(working) / "kubeconfig")
        kubectl = ["kubectl", "--kubeconfig", kubeconfig]
        helm = ["helm", "--kubeconfig", kubeconfig]
        kind = ["kind"]
        live = ExitStack()
        try:
            subprocess.run(kind + ["create", "cluster", "--name", cluster,
                                    "--kubeconfig", kubeconfig, "--wait", "120s"], check=True)
            if load:
                subprocess.run(kind + ["load", "docker-image", image, "--name", cluster], check=True)
            if grab:
                from authentik_smoke import install_authentik, test_authentik

                issuer, password = live.enter_context(
                    install_authentik(kubectl, pathlib.Path(working), url)
                )
                authentication = [
                    "--set-string", "oidc.issuer=" + issuer,
                    "--set-string", "oidc.clientId=grab",
                    "--set-string", "oidc.existingSecret=grab-oidc",
                    "--set-string", "oidc.caConfigMap=authentik-ca",
                ]
            else:
                subprocess.run(kubectl + ["create", "secret", "generic", "upload-token",
                                           "--from-literal=token=" + TEST_TOKEN], check=True)
                authentication = ["--set-string", "existingSecret=upload-token"]
            subprocess.run(helm + ["install", "grab", chart, "--wait", "--timeout", "120s",
                                    "--set-string", "publicUrl=" + url,
                                    "--set-string", "image.repository=" + repository,
                                    "--set-string", "image.tag=" + tag,
                                    "--set-string", "upload.defaultRetention=4s",
                                    "--set-string", "upload.maxRetention=48h",
                                    "--set-string", "storage.size=64Mi"] + authentication, check=True)

            with forward(kubectl, port):
                if grab:
                    durable, short, sample, env = test_authentik(
                        grab, pathlib.Path(working), url, password
                    )
                    expected = sample.read_bytes()
                else:
                    try:
                        post_upload(url, b"denied", "name=no-token.txt", token=None)
                    except urllib.error.HTTPError as error:
                        assert error.code == 401, error
                    else:
                        raise AssertionError("Kubernetes deployment accepted an anonymous upload")
                    expected = b"persisted"
                    durable = post_upload(url, expected, "name=durable.txt&retention_seconds=86400")
                    short = post_upload(url, b"expired", "name=default-ttl.txt")
                    assert durable.startswith(url + "/s/") and short.startswith(url + "/s/")
                    assert read_url(short)[0] == b"expired"
                    wait_until_expired(short)

            subprocess.run(kubectl + ["rollout", "restart", "deployment/grab"], check=True)
            subprocess.run(kubectl + ["rollout", "status", "deployment/grab", "--timeout=90s"], check=True)
            with forward(kubectl, port):
                assert read_url(durable)[0] == expected, "the upload was lost on pod replacement"
                if grab:
                    assert read_url(upload(grab, sample, env, url))[0] == expected
                wait_until_expired(short)
                if not grab:
                    api = url + "/api/v1/uploads"
                    headers = {"Authorization": "Bearer " + TEST_TOKEN}
                    with urllib.request.urlopen(urllib.request.Request(api, headers=headers), timeout=5) as reply:
                        shares = json.load(reply)["items"]
                    assert [share["url"] for share in shares] == [durable]
                    delete = urllib.request.Request(api + "/" + shares[0]["id"], headers=headers, method="DELETE")
                    with urllib.request.urlopen(delete, timeout=5) as reply:
                        assert reply.status == 204
                    wait_until_expired(durable)
        except Exception:
            if pathlib.Path(kubeconfig).exists():
                subprocess.run(kubectl + ["get", "pods,pvc,events"], timeout=15, check=False)
                subprocess.run(kubectl + ["logs", "deployment/grab"], timeout=15, check=False)
                if grab:
                    subprocess.run(kubectl + ["logs", "authentik", "--all-containers", "--tail=60"],
                                   timeout=15, check=False)
            raise
        finally:
            live.close()
            subprocess.run(kind + ["delete", "cluster", "--name", cluster, "--kubeconfig", kubeconfig],
                           check=True, timeout=90)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--chart", required=True)
    parser.add_argument("--image", required=True)
    parser.add_argument("--load", action="store_true", help="load a locally built image into kind")
    parser.add_argument("--grab", type=pathlib.Path, help="test an OIDC-only deployment with Authentik using this CLI")
    args = parser.parse_args()
    run_cluster(args.chart, args.image, args.load, args.grab.resolve() if args.grab else None)
