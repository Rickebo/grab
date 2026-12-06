# grab

Capture a region or upload a file to your own server and get a share link. The
first release targets KDE Plasma on Linux. It uses its own Qt Quick snipping
window. The desktop portal supplies the screen image on Wayland.

## Use grab

Run `grab settings` to enter your server URL and upload token. Choose ZIP or
TAR.ZST for directories and a retention period within the server's limits.
Leave retention at the server default to use the operator's policy.

- Bind `grab snip` to a custom KDE keyboard shortcut, such as Print Screen.
  In the overlay, drag a region or choose **Display**, then press Enter to
  upload. Escape cancels. On KDE Wayland, grab uses KWin's active display
  when the compositor reports it.
- Run `grab upload <path>` from the terminal or choose **Upload and copy link**
  in Dolphin. A directory is archived before upload. The archive includes dotfiles and
  skips symbolic links. The terminal prints share
  URLs to stdout.
- On Wayland, install `wl-clipboard` to copy links. On X11, install `xclip`.
  Dolphin notifications use `notify-send` when available.

The first release uploads to the self-hosted HTTP API. Use HTTPS through your
reverse proxy for remote access. The server controls expiry. Anyone who has a
share URL can open its file before it expires. Store the upload token separately
from share links.

Direct S3, FTP/FTPS and SFTP uploads and capture of individual windows,
including windows behind others, are planned. The macOS and Windows clients
build from source and run in CI. The download targets Linux.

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

## Build from source

You need a C++20 compiler, CMake, Qt 6.8 or newer with Qt Quick and, on Linux,
Qt D-Bus, plus libarchive with Zstandard support. The server needs Go 1.25 or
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
and the Qt Wayland plugin, plus libarchive. Add the archive's `bin` directory
to your PATH. To enable the Dolphin action from an extracted archive, install
`share/kio/servicemenus/grab-upload.desktop` as an executable file in
`~/.local/share/kio/servicemenus`.

## Testing

- Linux, macOS, and Windows runners test the QML interactions and use the
  production desktop controllers against a running Go server. They sign in
  with an upload token, save settings, and compare the downloaded snips to the
  selected source pixels. The CLI smoke test extracts both archive formats and
  checks share expiry, disk cleanup, and persistence across a server restart.
- The KDE Wayland runner tests the installed binaries in a virtual Plasma
  session, including portal capture, the clipboard, and the Dolphin action.
- The Kubernetes smoke test installs the chart on a disposable kind cluster.
  It exercises authentication, public download, retention, and persistence
  across pod replacement. Release CI also deploys the image and chart that
  were pushed to GHCR.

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
