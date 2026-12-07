# Bundled libraries

Grab's license is in `LICENSE` at the root of the archive.

Grab dynamically links to Qt. The Qt libraries in this archive are distributed
under the GNU LGPL version 3. See `LGPL-3.0-only.txt` and `GPL-3.0-only.txt`.
The corresponding source and third-party notices are available from the
[Qt 6.10.3 source archives](https://download.qt.io/official_releases/qt/6.10/6.10.3/submodules/).
You can replace Qt with a compatible modified build. On macOS, sign the changed
bundle again with `codesign --force --deep --sign - Grab.app`.

The other notices in this directory come from the Homebrew or vcpkg packages
used to build the client.
