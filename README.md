# grab

Capture a region or upload a file to your own server and get a share link. The
first release targets KDE Plasma on Linux. It uses its own Qt Quick snipping
window. The desktop portal supplies the screen image on Wayland.

## Use grab

Run `grab settings` and enter your server URL. Enter an upload token or use
**Sign in with browser** when your server uses OpenID Connect. Save the settings
to apply them to the CLI and the snipping tool. Choose ZIP or TAR.ZST for
directories and a retention period within the server's limits. Leave retention
at the server default to use the operator's policy.

`grab login` prints a browser sign-in URL for the configured HTTP destination.
Open it on the computer running the CLI. The desktop and CLI reuse the same
saved sign-in until it expires. `grab logout` removes the local session.

- Bind `grab snip` to a custom KDE keyboard shortcut, such as Print Screen.
  In the overlay, drag a region or choose **Display**, then press Enter to
  upload. Escape cancels. On KDE Wayland, grab uses KWin's active display
  when the compositor reports it. Choose **Window** in the overlay or run
  `grab window` to open the desktop window picker. On KDE Wayland the picker
  can capture a window covered by another one. Settings controls the starting
  capture mode.
- Run `grab upload <path>` from the terminal or choose **Upload and copy link**
  in Dolphin. A directory is archived before upload. The archive includes dotfiles and
  skips symbolic links. The terminal prints share
  URLs to stdout.
- On Wayland, install `wl-clipboard` to copy links. On X11, install `xclip`.
  Dolphin notifications use `notify-send` when available.

The self-hosted HTTP API manages link expiry. Use HTTPS through your reverse
proxy for remote access. Anyone with a share URL can open its file before it
expires. Store the upload token separately from share links.

Window capture uses the Linux ScreenCast portal and requires a compositor
that offers window sources. The Linux client is available from Releases.
The macOS and Windows clients build from source and run in CI.

### Direct uploads

Choose S3, FTP, FTPS, or SFTP under **Upload destination**. Enter the endpoint
and the HTTP or HTTPS address where the same files are served. Grab uploads
to a unique subdirectory or key prefix below the configured endpoint and
returns the matching public URL.

- For S3, use a path-style endpoint such as `https://s3.eu-north-1.amazonaws.com/my-bucket/shared`.
  Specify the region, access key ID and secret, plus a session token if required
  by your credentials. Configure public downloads through a bucket policy or a
  reverse proxy for the upload prefix.
- S3 uploads with a retention period carry the tag `grab-retention-days`. Configure
  an S3 lifecycle expiration rule matching that tag and day count for each
  retention period you use. The bucket lifecycle policy controls uploads marked **Server default**.
  FTP, FTPS, and SFTP retention requires a server-side cleanup policy for that directory.
- For FTPS, use `ftp://` for explicit TLS or `ftps://` for implicit TLS.
  If you use a private CA, set `CURL_CA_BUNDLE` to its PEM certificate bundle.
- SFTP verifies the host against `~/.ssh/known_hosts` by default. You can use
  a dedicated known-hosts file and either a password or a private key.

## Run the server

Use a version shown under [Releases](https://github.com/Rickebo/grab/releases).
Set the token with your secret management tooling, or generate one for a new server.

```sh
export GRAB_PUBLIC_URL=https://grab.example.org
export GRAB_TOKEN="$(openssl rand -hex 32)"
GRAB_VERSION=0.1.0
docker run --rm -p 127.0.0.1:8080:8080 \
  -e GRAB_PUBLIC_URL -e GRAB_TOKEN \
  -v grab-data:/data \
  ghcr.io/rickebo/grab:"$GRAB_VERSION"
```

Set `-retention=168h`, `-max-retention=2160h`, and `-max-upload-bytes` as
needed. The default upload size limit is 1 GiB. Keep a single server instance
per data volume. Back up the entire persistent data directory together. The
server stores file contents and SQLite metadata there.

To deploy the Helm chart from `oci://ghcr.io/rickebo/charts/grab`, set
`publicUrl` and `existingSecret`. The Secret's default key is `token`.
Enable the optional Ingress or route traffic to the Service from your existing
reverse proxy. Configure any proxy upload limit to match the server. For a
private GHCR image, set `imagePullSecrets` to a list containing the name of a
registry Secret.

### OpenID Connect with Authentik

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
token uploads. Share URLs remain public until their retention period ends.

## Build from source

You need a C++20 compiler, CMake, Qt 6.8 or newer with Qt Quick and, on Linux,
Qt D-Bus and PipeWire development headers. All platforms require libarchive
with Zstandard and libcurl with SFTP support. The server needs Go 1.26 or
newer.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --parallel
ctest --test-dir build --output-on-failure
cmake --install build --prefix "$HOME/.local"

cd server
go test ./...
go build ./cmd/grabd
```

The prebuilt Linux archive uses system Qt 6.10 or later, including Qt Quick
and the Qt Wayland plugin, plus libarchive, libcurl, and PipeWire. Add the
archive's `bin` directory
to your PATH. To enable the Dolphin action from an extracted archive, install
`share/kio/servicemenus/grab-upload.desktop` as an executable file in
`~/.local/share/kio/servicemenus`.

## Testing

- Linux, macOS, and Windows runners test the QML interactions and use the
  production desktop controllers against a running Go server. They sign in
  with an upload token and through a local OIDC provider, save settings, and
  compare the downloaded snips to the selected source pixels. The CLI smoke test extracts both archive formats and
  checks share expiry, disk cleanup, and persistence across a server restart.
- Linux CI checks direct uploads against RustFS, FTP, FTPS, and OpenSSH SFTP.
- The KDE Wayland runner tests the installed binaries in a virtual Plasma
  session. It captures regions, the display, and a covered window, checks
  the share link on the clipboard, and uploads a directory from Dolphin.
- The Kubernetes smoke test installs the chart on a disposable kind cluster.
  It exercises authentication, public download, retention, and persistence
  across pod replacement. The Authentik test signs in through Chromium with
  the Linux CLI, then checks that its session still works after a pod restart.
  Release CI reruns these tests with the image and chart from GHCR.

Run the desktop/backend integration suite locally with Python 3.14 after
building the desktop and server binaries.

```sh
(cd server && go build -o ../build/grabd ./cmd/grabd)
python3 tests/upload_smoke.py --grab build/grab --grabd build/grabd \
  --desktop-test build/grab-desktop-integration
```

Use conventional commits. Release-worthy changes on `main` trigger the GitHub
release and publish matching image and Helm chart versions to GHCR.

Run the [interactive UI prototype](design/prototype/README.md) to try the
snip and settings flows. The [UX test records](design/ux-tests/) include the
Sonnet walkthroughs and the regression checks for their findings.

On some desktop portal versions, capturing a frame also creates a local
screenshot file in the user's Pictures directory. Only the selected crop is
sent by a region upload.
