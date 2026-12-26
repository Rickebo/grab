# Desktop setup

## Install on Linux

Download the Linux x86-64 archive from
[GitHub Releases](https://github.com/Rickebo/grab/releases/latest) and extract it.
The archive needs system Qt 6.10 or later (including Qt Widgets, Qt Quick and the Qt Wayland
plugin), libarchive, libcurl, and PipeWire. For clipboard images and links, install
`wl-clipboard` on Wayland or `xclip` on X11. Screenshot notifications use `notify-send`
when available.

On KDE Wayland, install the LayerShellQt QML module for an overlay without a
window animation. The package is `layer-shell-qt` on Arch Linux and
`qml6-module-org-kde-layershell` on Debian and Ubuntu.

Run `./bin/grab settings` from the extracted directory. Add its `bin` directory to
your PATH to run `grab` from anywhere.

## Install on macOS

The release requires macOS 15 or newer.
Download and extract the [macOS ZIP](https://github.com/Rickebo/grab/releases/latest).
Choose `macos-arm64` for Apple Silicon or `macos-x86_64` for Intel. Move
`Grab.app` to **Applications**, open it, and select **Settings**.
The app is ad-hoc signed. If Gatekeeper blocks the first launch, use
**Open Anyway** under **System Settings → Privacy & Security**.

For screenshots and file uploads, use the bundled CLI from Terminal.

```sh
/Applications/Grab.app/Contents/MacOS/grab snip
/Applications/Grab.app/Contents/MacOS/grab upload path/to/file
```

Allow Grab to record the screen under **System Settings → Privacy & Security**
when macOS prompts on the first capture.

In Finder, right-click a file or folder and choose **Services → Upload and Copy
Link with Grab**. If the action is disabled, enable it under **System Settings →
Keyboard → Keyboard Shortcuts → Services**. Grab uses the destination and archive
format chosen in **Settings**.

## Install on Windows

Download and extract the [Windows x64 ZIP](https://github.com/Rickebo/grab/releases/latest).
Open `bin\grab-desktop.exe` and select **Settings**. Keep the extracted
files together so the executables can load their bundled libraries.
From PowerShell in the extracted folder, use `grab.exe` for screenshots and uploads.

```powershell
.\bin\grab.exe snip
.\bin\grab.exe upload path\to\file
```

To add **Upload and copy link with Grab** to File Explorer, run the bundled
script from PowerShell in the extracted folder.

```powershell
powershell -NoProfile -ExecutionPolicy RemoteSigned -File .\explorer-menu.ps1
```

On Windows 11 the action is under **Show more options**. Run the script again if
you move Grab. Pass `-Remove` to remove the action from your account.

## Connect to a destination

For a [Grab server](server.md), enter its URL and upload token in **Settings**.
Save to apply the settings to the desktop and command line. A static upload
token works until the server operator changes or removes it. With a saved token,
`grab login` checks that the server accepts it without changing your settings.

For a server with OpenID Connect enabled, leave the token empty and choose **Sign
in with browser** or run `grab login`. Open the printed address on the computer
running Grab within five minutes. Browser sessions last 24 hours by default.
`grab logout` removes the local session and leaves static tokens alone.

For a private server, HTTP 403 can mean that the request went through a public
proxy. Check VPN access and DNS before changing credentials. If your VPN provides
a SOCKS5 proxy, set `"socks5Proxy": "socks5://127.0.0.1:1080"` in Grab's
`config.json`, using your proxy's actual port. Grab sends its server requests and
DNS lookups through that proxy. Browser links still use the browser's network
settings. Remove the field to restore the default network route.

Choose ZIP or TAR.ZST for folders and a retention period within the server's
limits. Select **Server default** to use the destination's policy. Folder archives
include dotfiles and skip symbolic links.

### S3, FTP, FTPS, and SFTP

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

## Set a screenshot shortcut

- **KDE Plasma** — Open **System Settings → Keyboard → Shortcuts** and assign
  <kbd>Print Screen</kbd> to **grab → Capture with Grab**. Remove the same key
  from **Spectacle → Launch Spectacle** if it already uses it. You can also
  bind the `grab snip` command or choose another key.
- **Windows** — Turn off **Use the Print screen key to open screen capture**
  under **Settings → Accessibility → Keyboard** to release <kbd>Print Screen</kbd>.
  Run the following in PowerShell from the extracted Grab release folder.
  This starts the listener and adds it to your sign-in startup. Run the script
  with `-Remove` to remove the shortcut.

  ```powershell
  Unblock-File .\shortcut.ps1
  powershell -NoProfile -ExecutionPolicy RemoteSigned -File .\shortcut.ps1
  ```

- **macOS** — Run the following in Terminal after moving Grab to Applications.
  This enables <kbd>Command</kbd>+<kbd>Shift</kbd>+<kbd>9</kbd> now and at your
  next sign-in. Pass `--remove` to remove the shortcut.

  ```sh
  /Applications/Grab.app/Contents/Resources/install-shortcut.sh
  ```

Choose the starting capture mode in **Settings**. Drag a region within a display
or choose **Display** on the overlay you want to capture, then press <kbd>Enter</kbd>
to upload. Choose **Copy image** or press <kbd>Ctrl+C</kbd> to copy the selection
without uploading. This also works without a configured server. After uploading,
<kbd>Ctrl+C</kbd> copies the link. Press <kbd>Esc</kbd> to cancel. Multi-display selection on Wayland
requires a screenshot portal that returns all connected displays.
Choose **Window** in the overlay or run `grab window` to open the window picker.
Window capture requires a Linux ScreenCast portal that offers window sources.
KDE Wayland can capture windows covered by other windows.

Some desktop portal versions also save a local screenshot in your Pictures folder.
A region upload sends the selected crop.

## Manage uploads

Open **Grab** from the app launcher or run `grab` to see active shares from
your Grab server, including uploads made through Dolphin and the command line.
Choose **Copy link** to share a file again or **Delete** to revoke its public
link. **Settings** opens the destination, capture, and archive preferences.
`grab history` and `grab settings` open those views directly.

## Add the Dolphin action

From the extracted release directory, run the following command and reopen
Dolphin. Make sure `grab-desktop` is on your desktop session's PATH.

```sh
install -Dm755 share/kio/servicemenus/grab-upload.desktop \
  "$HOME/.local/share/kio/servicemenus/grab-upload.desktop"
```

Right-click a file or folder and choose **Upload and copy link**. From the command
line, `grab upload <path>` uploads a file or folder and prints the share URL.

## Track file manager uploads on KDE and Windows

Reinstall the Dolphin action or rerun the Explorer menu script after upgrading.
Hover over the Grab tray icon for progress or right-click it and choose **Cancel
upload**. Longer uploads also show a progress window. Canceling stops the current
transfer and skips remaining items. Already uploaded files stay online and Grab
copies their links. On success Grab requests a system sound and a notification.

If you see HTTP 413, the server or a reverse proxy rejected the upload size.
Check both limits or try a smaller file.
