# grab

Grab uploads screenshots, files, and folders to your own server and gives you a link to share.

[Download Grab](https://github.com/Rickebo/grab/releases/latest) · [Host a Grab server](docs/server.md) · [Desktop setup](docs/desktop.md)

![Grab’s snipping overlay with a region selected and the Upload button ready](docs/images/snipping.webp)

## What you can share

- **Screenshots.** Drag a region on a connected display or capture a whole display. On KDE Wayland, you can also pick a window even when another window covers it.
- **Files and folders.** Upload from Finder, File Explorer, Dolphin, or the command line. Grab packs folders into a ZIP or TAR.ZST archive before uploading.
- **Links from your own storage.** Use the Grab server, S3, FTP, FTPS, or SFTP. The Grab server can delete uploads automatically after a retention period you choose.
- **Share management.** Open Grab to browse, copy, or delete your active shares on a Grab server and change your settings.

## Get started

1. Get the [latest release](https://github.com/Rickebo/grab/releases/latest) for macOS (Apple Silicon or Intel), Windows x64, or Linux x86-64. Extract it and follow the [desktop setup for your platform](docs/desktop.md).
2. Open Grab and select **Settings**. Connect to your upload destination and save. If you need a destination, [start a local Grab server with Docker](docs/server.md#try-it-locally-with-docker).
3. Run `grab snip` using the executable for your platform, drag over an area, and press <kbd>Enter</kbd> to upload and copy the share link. Press <kbd>Ctrl+C</kbd> to copy the image without uploading. To share a file, run `grab upload path/to/file`.

You can also [bind Grab to Print Screen](docs/desktop.md#set-a-screenshot-shortcut) or [add it to Dolphin’s right-click menu](docs/desktop.md#add-the-dolphin-action).

## Documentation

- [Desktop setup](docs/desktop.md) covers shortcuts, clipboard setup, and upload destinations.
- [Server setup](docs/server.md) covers Docker, Kubernetes, retention, and [browser sign-in with Authentik](docs/server.md#openid-connect-with-authentik).
- [Development](docs/development.md) covers building from source, integration tests, and releases.

[MIT License](LICENSE)
