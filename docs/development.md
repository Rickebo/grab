# Development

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

## Testing

- Linux, macOS, and Windows runners test the QML interactions and use the
  production desktop controllers against a running Go server. They sign in
  with an upload token and through a local OIDC provider, save settings, and
  compare the downloaded snips to the selected source pixels. The CLI smoke test extracts both archive formats and
  checks share expiry, disk cleanup, and persistence across a server restart.
- The client release jobs test extracted archives on Linux x86-64, macOS
  Apple Silicon and Intel, and Windows x64. They launch the desktop and use
  the packaged CLI to archive and upload a directory.
- Windows and macOS release tests invoke the installed File Explorer verb or
  Finder service through the operating system. They check the clipboard, public
  file contents, and directory ZIP. Where the runner allows desktop capture
  and input, the packaged desktop snips a known on-screen fixture and the test
  checks the returned region and full display. Look for screenshots and macOS
  permission results in the `grab-native-desktop-*` workflow artifacts. Set
  `GRAB_REQUIRE_NATIVE_DESKTOP=1` on a Mac with the appropriate permissions to
  require the display scenarios.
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

Run the [interactive UI prototype](../design/prototype/README.md) to try the
snip and settings flows. The [UX test records](../design/ux-tests/) include the
Sonnet walkthroughs and the regression checks for their findings.
