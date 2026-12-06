# Host a Grab server

The server stores uploads and gives each one a share link. Uploads require a
token or browser sign-in. Anyone with a link can open the file until it expires.

## Try it locally with Docker

Run this on the same computer as the desktop app. The named volume keeps uploads
between runs.

```sh
export GRAB_PUBLIC_URL=http://127.0.0.1:8080
export GRAB_TOKEN="$(openssl rand -hex 32)"
GRAB_VERSION=0.2.0
printf 'Upload token: %s\n' "$GRAB_TOKEN"
docker run --rm -p 127.0.0.1:8080:8080 \
  -e GRAB_PUBLIC_URL -e GRAB_TOKEN \
  -v grab-data:/data \
  ghcr.io/rickebo/grab:"$GRAB_VERSION"
```

Leave the server running. In another terminal, open `grab settings`, enter
`http://127.0.0.1:8080` as the server URL, and paste the token printed above.
Links from this local setup open on this computer.

## Share links from your own server

For links that other people can open, set `GRAB_PUBLIC_URL` to the HTTPS address
of your server, such as `https://grab.example.org`, and route requests to Grab
through a reverse proxy. Keep the upload token private. Use a matching image
version from [GitHub Releases](https://github.com/Rickebo/grab/releases).

Set `-retention=168h`, `-max-retention=2160h`, and `-max-upload-bytes` as
needed. The default upload size limit is 1 GiB. Keep a single server instance
per data volume. Back up the entire persistent data directory together. The
server stores file contents and SQLite metadata there.

## Kubernetes

Create a Kubernetes Secret containing the upload token under the key `token`.
Use the Secret name and your public URL when installing the chart.

```sh
helm upgrade --install grab oci://ghcr.io/rickebo/charts/grab \
  --version 0.2.0 \
  --set-string publicUrl=https://grab.example.org \
  --set-string existingSecret=grab-auth
```

Enable the optional Ingress or route traffic to the Service from your existing
reverse proxy. Configure any proxy upload limit to match the server. For a
private GHCR image, set `imagePullSecrets` to a list containing the name of a
registry Secret.

To store uploaded files on a separate volume, create a PVC and set
`storage.objectsClaim` to its name. Grab mounts it at `/data/objects` and keeps
its SQLite database on the chart's main data PVC. Give the container (UID 65532)
write access to the files volume. Use `supplementalGroups` if the volume grants
access through a group. For an existing installation, stop Grab and move the
contents of `/data/objects` to the new volume before enabling the mount.

## OpenID Connect with Authentik

Create an OAuth2/OpenID provider of type **Confidential** with an asymmetric
signing key. Enable the authorization-code grant and the `openid` scope.
Use **Each provider has a different issuer** and register the
strict redirect URI `https://grab.example.org/auth/callback`. Associate the
provider with an application such as `grab`. Use the application's policies to
decide which users may upload.

Set these variables on `grabd`, using your own Authentik domain and app slug.

```sh
export GRAB_OIDC_ISSUER=https://authentik.example.org/application/o/grab/
export GRAB_OIDC_CLIENT_ID=grab
export GRAB_OIDC_CLIENT_SECRET=your-client-secret
```

For Helm, create a Kubernetes Secret with a `client-secret` key, then set the
following values.

```yaml
publicUrl: https://grab.example.org
oidc:
  issuer: https://authentik.example.org/application/o/grab/
  clientId: grab
  existingSecret: grab-oidc
  sessionLifetime: 24h
```

For a private certificate authority, set `oidc.caConfigMap` to a ConfigMap
containing its PEM certificate. The desktop and browser also need to trust the
CA for the HTTPS endpoints they use.

The OIDC client secret belongs on the server. Grab sessions last 24 hours by
default. Set `-oidc-session-lifetime` or the Helm value above to change this.
Configure `GRAB_TOKEN` or Helm's `existingSecret` as well if you need static
token uploads.

Upload history and deletion are scoped to the signed-in account. When upgrading
from Grab 0.2, sign in again to create a session with an account identity.
Existing public links remain valid until expiry. Use the static server token
to manage shares created before the upgrade.
