# Discovery: cross-cutting UX, platform, accessibility, feedback, tests

Author: discovery agent (claude-sonnet-5-5). Scope: everything outside snip-overlay internals and settings fields.
Statements marked (verify) are platform behaviors I am not certain of and the implementer must confirm on a real system before depending on them.

## 0. Constraints that shape everything

- No resident process. Every entry point is a short-lived `grab` process that must (a) do the work, (b) tell the user the outcome, (c) put the URL where the user can use it, (d) exit.
- Two QML surfaces exist in core.md (SettingsWindow, SnipWindow). Entry points `grab upload` and Dolphin have no window at all. They need a third, tiny surface (section 7).
- Wayland facts that drive the design:
  - A client cannot position its own top-level window (compositor decides). A "toast in the bottom-right corner" is not achievable with plain Qt windows. Corner placement needs `wlr-layer-shell`/LayerShellQt (KDE) which is not portable. Therefore corner toasts = desktop notification service; our own windows are centered dialog-like windows.
  - A Wayland client can set the clipboard only with a valid input serial (needs a focused surface that just received input) (verify, Qt `QClipboard` on Wayland). A headless CLI process with no window may fail to set the clipboard.
  - When the clipboard owner exits, the selection is gone unless a clipboard manager (Klipper on Plasma) took a copy. GNOME has no such manager by default. The "URL copied" promise is therefore only true if (1) the process lingers, or (2) a manager holds it, or (3) wl-data-control is used (KDE/wlroots only, not GNOME). See contract gap G4.

## 1. Entry points, flows and feedback surfaces

### 1.1 Minimal set of surfaces (decision)

| Surface | Used by | Owner | Notes |
|---|---|---|---|
| S1 Snip overlay (SnipWindow) | `grab snip` | QML | Own busy/status/error/retry (already in core.md). |
| S2 Result window "UploadWindow" (small, transient, QML) | `grab upload`, Dolphin, optionally snip success | QML (new) | Progress + success + failure + retry. Centered by compositor. |
| S3 Desktop notification (freedesktop `org.freedesktop.Notifications`, KNotification optional) | success/failure when S2 not shown or already dismissed | C++ | Corner placement, history in Plasma/GNOME notification center. No actions that need a live process unless we linger. |
| S4 CLI stdout/stderr + exit code | all CLI use, scripts, SSH sessions | C++ | Authoritative for scripting; never prints secrets. |
| S5 SettingsWindow | not-configured, "open settings" actions | QML | Opened by `grab settings` or from S2/S3 action. |

Rule: S2 and S3 never both announce the same event at the same time. S2 visible and focused -> no notification. S2 closed/hidden or unfocused for >N s and event arrives -> notification.

Recommendation on notifications: talk to `org.freedesktop.Notifications` directly via QtDBus (works on KDE, GNOME, most DEs; no KF6 dependency, small footprint) rather than KNotification (extra KF6 libs hurt startup/RAM and are Linux-KDE-specific). Windows: toast via a thin wrapper (later), macOS: UNUserNotificationCenter (needs bundle id/signing) (later). Define a single C++ `Notifier` interface so QML never sees the difference.

### 1.2 State model shared by all entry points

States (a single enum the C++ job exposes; same names for CLI, S2, S3):
`idle -> preparing (archiving/capturing) -> uploading (progress 0..1 or indeterminate) -> success(url) | error(kind, message) | cancelled`
Error kinds (drives wording and action buttons):
- `notConfigured` (no server URL/token) -> action "Open settings"
- `auth` (401/403) -> "Open settings" (token), "Retry"
- `network` (DNS/refused/timeout/TLS) -> "Retry", "Open settings" (URL)
- `server` (5xx, quota 413) -> "Retry", show server message
- `local` (file missing, unreadable, archive failed, disk full) -> no retry for missing file; "Choose another"
- `capture` (portal denied/cancelled/unsupported) -> "Try again", "Why?" (link text explaining portal consent)
- `clipboard` (upload ok, copy failed) -> this is success with a warning: show URL, button "Copy"
Cancelled by the user is not an error: no error notification, exit code 130 (CLI).

### 1.3 Flow A: shortcut -> `grab snip` (main flow)

1. Shortcut fires (KDE/GNOME custom command, section 2). Process starts; no UI until a frame exists (core.md: show window only after frame acquired).
2. First run or no stored permission: portal consent dialog (system UI, not ours). Our app shows nothing while it is open. If the user cancels -> process exits with code 130 silently (no error toast; cancel is intentional). If portal reports failure -> S3 notification "Screenshot failed: <reason>" + action to open docs/settings (no resident -> action only works if we linger; otherwise body text only).
3. Frozen frame appears (S1). User selects, confirms with Enter/Space/double-click. Core uploads; SnipWindow shows busy + status.
4. Success: URL is copied. Proposed behavior: SnipWindow switches to a compact success state ("Link copied", URL text, `Open`, `Copy again`, `Close`), auto-closes after 2 s unless it has pointer/keyboard focus interaction. Also send S3 notification only if the window was closed/unfocused before success arrived (user pressed Esc during upload does NOT cancel the upload once confirmed; see 1.3.6).
5. Failure: window stays open, selection preserved, status message + `Retry` (same rect) and `Cancel`. Error text from core is shown verbatim plus a plain-language headline from the error kind (needs `statusKind`/`errorKind`, gap G2).
6. Esc during `uploading`: first Esc is ignored visually except a hint "Upload in progress. Esc again to cancel upload" (avoid losing work by a reflexive Esc); second Esc within 2 s calls `cancel()` which must abort the HTTP request. If core cannot abort, Esc only hides the window and the process continues in the background until done, then notifies via S3. Decide with Codex (open question Q2).
7. Exit codes (also used by scripts wrapping the shortcut): 0 success, 1 generic failure, 2 usage/not configured, 3 network, 4 auth, 5 capture failed/denied, 130 cancelled.

### 1.4 Flow B: CLI `grab upload <file|dir>...`

Interactive TTY (stdout is a terminal):
- stdout: one line per input `<url>` only on success (pipe-friendly); progress goes to stderr as a single updating line (`name  42%  3.1 MB/s`) only if stderr is a TTY; `--quiet` suppresses it; `--json` prints `{"url":...,"name":...}` per input.
- On failure stderr: `grab: upload failed: <kind>: <message>` and the hint line `run "grab settings" to configure` for `notConfigured`/`auth`.
- Copy to clipboard by default? In a terminal session default is copy + print; flag `--no-copy`. Because of the Wayland clipboard caveat (section 0), CLI from a terminal has no focused window; the CLI should print a note on stderr when copy could not be guaranteed ("clipboard not available; URL printed above").
- Exit codes as 1.3.7. Multiple inputs: exit code is the worst error; partial success prints URLs for successes.
Non-interactive (no TTY, launched from launcher/desktop file, `--gui` or not a TTY): behaves like Dolphin flow C (S2 + S3).
Directories: print `archiving <dir> (zip) ...` on stderr; format taken from settings, override `--archive zip|tar.zst`. A directory with more than N entries or > M bytes shows size before uploading only in S2 (informational, not a blocker).
Large uploads: if elapsed >1.5 s or expected bytes > 8 MB and no TTY -> show S2 (progress).

### 1.5 Flow C: Dolphin service menu "Upload with grab"

- Menu appears for files and directories (`MimeType=all/all;inode/directory;`, `X-KDE-Submenu` not needed for one action, `X-KDE-Priority=TopLevel`), executing `grab upload --gui %F`. Multiple selection allowed: one job per item, or one ZIP? Decision: each file separately, one result list; directories archived each. Option "Upload as one archive" is a v2 feature (open question Q5).
- Dolphin does not give the user any feedback itself; our S2 is the only surface. S2 must appear within 300 ms of start (so users know the click registered) with "Preparing <name>" state, even before the first byte is sent.
- Directory flow: S2 title `Archiving <dirname> (ZIP)` with indeterminate bar (archiving size unknown) -> `Uploading <dirname>.zip` with determinate progress -> success.
- Success: S2 shows URL list, auto-closes 8 s after last success only if nothing was focused; S3 notification "Link copied" if S2 lost focus. For multiple items: the clipboard receives newline-joined URLs.
- Failure per item: row turns into error with `Retry` for that item; global `Retry failed` button. Window stays until closed.
- Not configured: S2 does not start uploading; it shows "grab is not set up yet" + primary `Open settings` + secondary `Close`. After settings save, S2 re-enables `Try again` (no automatic start).

### 1.6 State table of the Result window (S2) and notification (S3)

| State | S2 content | Primary action | Secondary | S3 text (if used) |
|---|---|---|---|---|
| preparing | name, "Preparing...", indeterminate bar | Cancel | - | none |
| archiving (dir) | "Archiving <dir> as ZIP", indeterminate | Cancel | - | none |
| uploading | name, bytes done/total, % , bar, speed optional | Cancel | - | none |
| success | check icon, URL (selectable), "Copied to clipboard" | Open link | Copy again, Close | "Link copied" + URL + filename |
| success, copy failed | URL, warning "Could not copy automatically" | Copy | Open link, Close | "Uploaded. Copy failed" + URL |
| error (retryable) | error headline + server/OS reason, kind | Retry | Open settings (if auth/network/notConfigured), Close | "Upload failed: <reason>" |
| error (fatal) | reason | Close | Open settings | same |
| notConfigured | explanation | Open settings | Close | "grab is not configured" |
| cancelled | window closes immediately | - | - | none |

Windows size: fixed ~ 380x150 logical px for single item; grows to a list (max 6 visible rows, scroll) for multiple items. Role: Qt.Dialog, always on top is NOT requested (focus-stealing prevention on Wayland would ignore it); uses `xdg-activation` token when launched from Dolphin if available.

### 1.7 Privacy and copy
- Notifications and CLI never print the token. URLs may be shown (they are the product). Notification body for screenshots must not include image thumbnails by default (shoulder-surfing, notification history). Setting later: "show thumbnail in notification", default off.

## 2. Platform differences

### 2.1 Summary matrix

| Topic | KDE Plasma Wayland (first) | GNOME Wayland | X11 (any DE) | Windows | macOS |
|---|---|---|---|---|---|
| Capture | `org.freedesktop.portal.Screenshot` (frame as file URI) or ScreenCast+PipeWire; consent dialog by xdg-desktop-portal-kde; persistence of grant (verify; ScreenCast has restore_token, Screenshot permission-store behavior differs) | portal Screenshot (GNOME shows its own selection UI for interactive; non-interactive returns full frame) | direct XGetImage/XShm (no consent) | DXGI Desktop Duplication / Graphics Capture API | CGDisplayStream / ScreenCaptureKit; requires Screen Recording TCC permission (app restart required after grant) |
| Global shortcut, no resident | User binds command `grab snip` in System Settings > Keyboard > Shortcuts > Add Command (and unbind Spectacle from Print) | Settings > Keyboard > Custom Shortcuts (Print is taken by GNOME Shell screenshot UI) | same as DE | needs a resident hotkey listener (`RegisterHotKey`) or a user-created shortcut to `grab.exe snip` | needs a resident agent or a Shortcuts.app/Automator service; not possible without a process |
| Dolphin/file manager entry | Service menu `.desktop` in `~/.local/share/kio/servicemenus/` (Plasma 6 path; executable bit or `X-KDE-...` trusted) | Nautilus: Python extension or script in `~/.local/share/nautilus/scripts/` (no service menu standard) | DE-specific | Explorer context menu (registry `HKCU\Software\Classes\*\shell`) | Finder Quick Action (Services) |
| Notifications | freedesktop D-Bus / KNotification | freedesktop D-Bus (GNOME Shell implements it) | D-Bus daemon | toast (WinRT) | UNUserNotificationCenter |
| Window decorations | server-side by KWin for Qt (xdg-decoration), our content is not drawn | client-side decorations (GNOME has no SSD); Qt draws a basic frame via `qt6-wayland` decoration plugin (bradient) which looks dated | WM decorates | native | native |
| Clipboard persistence after exit | Klipper keeps | no manager; lost on exit | clipboard manager varies; X11 selection lost on exit too | OS keeps | OS keeps |
| Window positioning | not controllable | not controllable | controllable | controllable | controllable |
| Fullscreen overlay | `showFullScreen()` on the target screen; KWin may show it with panels hidden | similar; GNOME may keep top bar (verify) | override-redirect possible | borderless topmost | `NSWindow` level above menu bar needs care |

### 2.2 What the UI must adapt (concrete)
1. Window chrome: Settings window uses the platform window frame (no custom title bar) on all platforms. Do not set `Qt.FramelessWindowHint` for Settings/Result. The snip overlay is the only frameless window. On GNOME Wayland rely on qt6-wayland's decoration plugin or `QT_WAYLAND_DECORATION=adwaita` (verify availability); the app must still lay out correctly when no SSD exists (min size includes decoration).
2. Fonts: never hardcode a family. Use `Qt.application.font` / `SystemPalette` and `Qt.font`; derive sizes from `font.pixelSize`/`pointSize` of the platform default so Plasma "Fonts" and Windows Segoe UI Variable / macOS SF are respected. Monospace (URLs, token, dimensions): use `Qt.styleHints`-independent `Qt.font({ family: ... })`? Better: C++ exposes `QFontDatabase::systemFont(FixedFont)` as `theme.monoFont`. Apply tabular figures (`font.features`/`font.letterSpacing` not needed; use `font.kerning:false`) for dimension readout so it does not jitter while dragging.
3. Native dialogs: use `QtQuick.Dialogs` (`FileDialog`, `MessageDialog`) - they use native dialogs when the platform theme provides them (KDE: via KIO/xdg-desktop-portal FileChooser). For a settings window we need none in v1 (no file pickers) except maybe "export config". Do not draw custom file pickers.
4. Menus: `Menu`/`MenuBar` from Controls are in-window by default; on macOS native menu bar needs `Qt.labs.platform` `MenuBar` or Qt 6.x `MenuBar` with native support (verify per Qt version). v1 Settings has no menu bar; avoid needing one.
5. Shortcut display: show text `Print` etc. via `StandardKey`/`Qt.platform.os` mapping (Cmd symbols on macOS). On Linux, the shortcut itself is configured outside (system UI); our UI shows the command string `grab snip` with a copy button and a deep-link/button "Open shortcut settings" (`kcmshell6 kcm_keys` on KDE, `gnome-control-center keyboard` on GNOME) when the command exists (C++ `canOpenShortcutSettings`, `openShortcutSettings()`).
6. High DPI: Qt 6 enables HiDPI scaling always; fractional scale is supported on Wayland via `wp-fractional-scale` (Qt 6.x). Use `Screen.devicePixelRatio` only in snip; settings uses logical units and `Layout`, never hard pixels for fonts.
7. Reduced motion, dark mode: see section 3.

### 2.3 Qt Quick Controls style recommendation

Facts (Qt 6):
- Built-in styles: Basic, Fusion, Imagine, Material, Universal, plus native-looking: Windows, macOS (these two via platform), FluentWinUI3 (new in 6.7, Windows 11 look and feel), and iOS/Android. Basic and Fusion exist on every platform with Qt Quick Controls 2. Platform styles ("Windows", "macOS") are available only on those OSes, and they limit customization: native style items cannot have their `background`/`contentItem` customized (documented in Qt "Customizing" restrictions for native styles).
- Linux/KDE: the look-alike style "org.kde.desktop" comes from KDE Frameworks (qqc2-desktop-style), not Qt; requires KF6 and Kirigami-type deps, huge for a 1-binary tool, not portable.
- Style must be selected before any Controls type is instantiated: `QQuickStyle::setStyle("Basic")`, `QT_QUICK_CONTROLS_STYLE` env var, or `qtquickcontrols2.conf`. Mixed/hybrid is possible for different windows? No: one style per application process (can be overridden per-control with `import QtQuick.Controls.Basic` types explicitly, which is the way to pin a style regardless of config). We will import `QtQuick.Controls.Basic` explicitly so a user's `QT_QUICK_CONTROLS_STYLE` cannot break layout.
- `Basic` is the lightest style, makes no platform assumptions, and fully customizable (every control exposes `background`, `contentItem`, `indicator`). `Fusion` looks like a classic desktop widget and honors the palette but is harder to restyle; both render via QtQuick items only (no QStyle bridge) so low RAM and no dependency on QtWidgets.
- Palette: `QGuiApplication::palette()` comes from the platform theme (Plasma's `plasma-integration` provides KColorScheme palette on Qt apps; GNOME via xdgdesktopportal/gtk theme/`QT_QPA_PLATFORMTHEME`; Windows via system colors; macOS via NSAppearance). In QML, `Window.palette`/`Control.palette` expose `window`, `windowText`, `base`, `text`, `button`, `buttonText`, `highlight`, `highlightedText`, `placeholderText`, `link`, `mid`, ... Qt 6.5+ added `Qt.styleHints.colorScheme` (Light/Dark/Unknown) with `colorSchemeChanged`; Qt 6.8 added `Qt.styleHints.colorScheme` setter (`setColorScheme`) to override. Qt 6.5+ Basic/Fusion/Universal/Material react to dark scheme (verify per style in the version we pin).

Decision: use **Basic as the base style, imported explicitly, with our own themed components** (`GButton`, `GTextField`, `GSwitch`, `GComboBox`, `GSpinBox`, `GCard`) that read colors from a `Theme.qml` singleton, which itself derives from system palette roles (not hard-coded hex) with a small set of fixed semantic accents (success/danger/warning) adjusted for light/dark. Reasons: (1) identical rendering and layout on all OSes -> UI tests are portable and screenshot-stable; (2) full control of focus ring and hit target sizes; (3) no KF6/Win-specific deps; (4) palette still honors Plasma/GNOME color scheme and dark mode, high-contrast (via palette roles). Cost: it will not match native widgets pixel-for-pixel; the restrained, neutral design reduces this gap. Do not use `Material`/`Universal`: strong identity of their own that conflicts with "native but quiet".
Fallback: if palette tracking misbehaves in Basic, `Fusion` as base is acceptable (same approach; slightly heavier rendering).

## 3. Visual system (restrained)

### 3.1 Typography (derived from system default font F; `base` = F pixel size, typically 13-14 px logical)
| Token | Size | Weight | Line height | Use |
|---|---|---|---|---|
| `caption` | base*0.86 (min 11 px) | Regular | 1.35 | helper text, hints, field descriptions |
| `body` | base (13-14) | Regular | 1.4 | default |
| `bodyStrong` | base | DemiBold (600) | 1.4 | labels, button text |
| `title` | base*1.25 | DemiBold | 1.3 | section headings in Settings |
| `heading` | base*1.5 | DemiBold | 1.25 | window/page title (Result headline) |
| `mono` | base*0.93 | Regular | 1.35 | URL, token, dimensions, command |
Rules: max 2 weights; no letter spacing tweaks; all text scales with system font scale (`font.pixelSize` computed from `Theme.baseSize`); layouts must survive 150% font scale (Plasma font DPI) without clipping (use `implicitHeight`, wrap text).

### 3.2 Spacing and radius (4 px grid)
`space-1=4, space-2=8, space-3=12, space-4=16, space-5=24, space-6=32`. Window padding 24; between form rows 12; label to field 4; section gap 24. Radius: controls 6, cards/windows 10, selection handles 2 (square-ish) and 50% for round icon buttons. Hit target minimum 32x32 logical (44 for touch-like platforms later); snip handles: visual 10 px, hit area >= 24 px.

### 3.3 Color tokens (light / dark; roles map from palette, accent from `highlight`)
| Token | Light | Dark | Source |
|---|---|---|---|
| `bg` | palette.window | palette.window | system |
| `surface` | palette.base | palette.base lightened 4% | system |
| `surfaceAlt` | mix(window, windowText, 4%) | mix(window, windowText, 6%) | derived |
| `text` | palette.windowText | palette.windowText | system |
| `textMuted` | mix(text, bg, 38%) - must still reach >= 4.5:1 | same | derived, validated in test |
| `border` | mix(text, bg, 14%) | mix(text, bg, 18%) | derived |
| `accent` | palette.highlight | palette.highlight | system |
| `onAccent` | palette.highlightedText | same | system |
| `success` | #1E7B3A (on light surface) | #5BC47B | fixed, tested for contrast |
| `danger` | #B3261E | #FF8A80 | fixed |
| `warning` | #8A5A00 | #FFC857 | fixed |
| `scrim` (snip dim) | rgba(0,0,0,0.45) | rgba(0,0,0,0.55) | fixed |
Contract: every fixed color is checked automatically against `bg`/`surface` for >= 4.5:1 (text) or >= 3:1 (icons/borders) in both schemes (test A11Y-07). Light/dark follows `Qt.styleHints.colorScheme` and palette change signals at runtime (no restart). A small override in Settings is NOT planned (follow system only), keeping the UI small.

### 3.4 Focus ring spec
- 2 px outline, color `accent` if contrast against adjacent bg >= 3:1 else `text`; 2 px offset gap (ring drawn outside control, inset gap = `bg`). Radius = control radius + 2. Visible for keyboard focus (`Qt.TabFocusReason`, `BacktabFocusReason`, `ShortcutFocusReason`) and not on mouse focus (use `visualFocus` property of `Control`, not `activeFocus`). For text inputs, ring also on mouse focus (caret context). Never `outline: none` without replacement. Windows high-contrast: ring uses `palette.highlight` or `windowText`, 3 px.
- Snip handles, toolbar buttons and the selection frame: focus ring uses the same spec but double-stroke (white inside, black outside) because the background is an arbitrary image.

### 3.5 Motion
- Durations: 120 ms (hover/press), 180 ms (state/opacity), 240 ms (window content swap). Easing `OutCubic`. Allowed animation types: opacity and a 4-8 px translate; no scale bouncing, no spring, no parallax.
- The snip selection itself is never animated (immediate follow of pointer). Progress bars: indeterminate shimmer replaced by a static partial bar if reduced motion.
- Reduced motion: Qt has no stable cross-platform API (verify for Qt 6.10+); C++ provides `readonly bool reducedMotion` (KDE: `AnimationDurationFactor` in `kdeglobals` == 0 or portal; GNOME: `gtk-enable-animations`; Windows: `SPI_GETCLIENTAREAANIMATION`; macOS: `NSWorkspace.accessibilityDisplayShouldReduceMotion`) exposed through Theme; when true, all durations are 0 and indeterminate indicators are static text "Working...".

### 3.6 Iconography without proprietary assets
- Own minimal icon set as SVG files (`client/qml/icons/*.svg`, 16/20 px, 1.5 px stroke, `currentColor`), authored in-repo under the project's license. Needed: check, warning, error, copy, link/open, settings, close, retry, folder, archive, eye/eye-off, info, camera/crop, monitor, window. Render via `Image { sourceSize }` + `ColorOverlay`-free approach: embed as QML `Shape` paths or as masked images. Avoid `QtQuick.Effects` hard dependency if possible (RAM); preferred: `Shape`/`SvgPathItem`-like path data in `Icons.qml`.
- Do NOT rely on freedesktop icon theme names (`document-save`) for core meaning: missing on Windows/macOS and differs between themes. Optionally use `icon.name` as an enhancement only.
- Every icon-only button has an accessible name and tooltip (A11Y-02).

## 4. Accessibility baseline (Qt Quick)

1. Roles and names: Controls types already map to AT roles (Button, CheckBox, ComboBox, Slider...). Add `Accessible.name` for icon-only controls, `Accessible.description` for fields with helper text (field description is read after the name), `Accessible.role` for custom items (selection frame = `Accessible.Pane`/`Grouping`, handles = `Accessible.Button`? we recommend `Accessible.Slider`-like only if keyboard-adjustable; otherwise `Accessible.Graphic` is not focusable). Status text areas get `Accessible.role: Accessible.StaticText` and live announcement via `Accessible.announce()`? (Qt 6.8 added `Accessible.announce` for live regions (verify); on older Qt, change text on a focused/`Accessible.Alert` role element and call `QAccessible::updateAccessibility(QAccessibleEvent)`.) Error and success messages must be announced (A11Y-05).
2. Keyboard-only: complete operation for all flows without a pointer (see FLOW-01, A11Y-01). Tab order = visual order, reading order top-to-bottom, left-to-right; no focus traps; `Esc` closes dialogs/windows or cancels (documented); `Enter` triggers default button; `Space` toggles. Shortcuts shown in tooltips and in a snip help overlay (`?` / `F1`).
3. Snip overlay is image-first and inherently pointer-heavy. Keyboard path required: arrow keys move selection by 1 px (Shift: 10 px), Ctrl+arrows resize (or Alt+arrows) edge, `Tab` cycles the interaction mode (region/full display/window), `Enter` confirms, `Esc` cancels, `F` full screen shortcut. Screen reader users cannot see the frozen image; they get the dimension text and mode announced ("Selection 1280 by 720 at 100, 80") on change via debounced live region (max 1/s) (A11Y-06). Details of the interactions belong to snip-overlay.md; this document only sets the requirement.
4. Focus visibility: spec 3.4; initial focus on open: Settings -> first field (server URL) if empty, else Save-less content (first tab stop); Result window -> primary button; Snip -> the overlay item (so arrow keys work immediately).
5. Contrast: text >= 4.5:1, large text (>=18 px or 14 px bold) >= 3:1, non-text UI (borders, focus ring, handle outlines, icons) >= 3:1, disabled controls exempt but must remain legible (>= 2:1) and carry a text reason. Selection dim overlay must not hide the selection dimension readout (readout has own opaque pill).
6. Not color alone: error/success states also carry icon and text, never just red/green; dimension pill contrast fixed independent of image.
7. High contrast: honor system high-contrast palette (Windows contrast themes, KDE "Breeze High Contrast" color scheme): since Theme derives from palette roles, no hard overrides when `QAccessible`/palette high contrast active; on Windows detect `SPI_GETHIGHCONTRAST` and force border width 2 + remove translucency.
8. Orca/AT-SPI notes (Linux): Qt exposes the accessibility tree through AT-SPI over D-Bus; bridging is enabled automatically when the `org.a11y.Bus` reports `IsEnabled` (or force with `QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1`). Wayland: Orca cannot read global key/position, but window content works. Test with `accerciser` or `at-spi2` + `dbus-send`; CI can assert the tree via `QAccessible::queryAccessibleInterface` in a C++ test or `Accessible` properties in QML Test (properties readable from QML: `item.Accessible.name`).
9. Text scaling: UI usable at 200% system font (no clipped text; Settings scrolls vertically; min window size adapts).
10. Time: no auto-dismiss of messages containing actions the user may need; the success auto-close (1.3.4, 1.5) is suspended when any element has focus or the pointer is over the window, and is disabled when a screen reader is active (`Qt.application` has no a11y flag; C++ `accessibilityActive` property, QAccessible::isActive()).
11. Language: all strings through `qsTr()`; no text in images; plural forms; URL and numbers not locale-reformatted.

## 5. Test strategy

### 5.1 HTML prototype (browser-driven, by Sonnet testers)
The prototype is a design artifact; tests check the experience and states, not Qt behavior.
What to check per story: (a) every state in 1.6 reachable via visible controls or a documented debug panel (fixture switcher: `?scenario=success|authError|networkError|notConfigured|slow|portalDenied`); (b) keyboard-only completion (no mouse) with a visible focus ring each step; (c) screenshot at each state, light and dark (`prefers-color-scheme` emulation), 100% and 200% text zoom; (d) reduced motion (`prefers-reduced-motion`) disables animation; (e) tab order equals visual order; Esc/Enter behaviors; (f) accessible names via the browser accessibility tree (names for icon buttons, live region announces status); (g) contrast sampled for the tokens in 3.3; (h) copy-to-clipboard feedback; (i) no external network requests (check the network log is empty besides localhost/file); (j) no console errors; (k) layouts at 1280x800 and 1920x1080 and a fractional zoom 125%/150%.
Each tester records: story id, steps with timestamps, screenshots paths, observations (success/friction/a11y/discoverability), severity, suggested fix. Fixes then retest the affected stories only.

### 5.2 Qt Quick Test for the shipping QML
- Use `QtQuickTest` (`QUICK_TEST_MAIN`/`qmltestrunner`) with `TestCase`, `SignalSpy`, `keyClick/keyPress/keyRelease`, `mouseClick/mouseDrag/mouseMove/mouseWheel`, `waitForRendering`, `tryCompare`, `grabImage`. QML test files in `client/qml/tests/` (or `client/tests/qml`), each instantiating the real component with a fixture controller (`QtObject` with properties and `function confirm(...)` recording calls into `property var calls: []`) injected as `controller` (the `required property`).
- Fixture controllers: `FixtureSnipController.qml`, `FixtureSettingsController.qml`, `FixtureUploadController.qml`, with scripted scenarios (success after N ms, error then success on retry, auth error, not configured).
- Headless: `QT_QPA_PLATFORM=offscreen` runs on Linux/macOS/Windows CI without a display; no real GPU: set `QT_QUICK_BACKEND=software` to make rendering deterministic and enable `grabImage` (software scene graph) (verify per OS runner). Offscreen platform has no real focus/Wayland features: tests verify logic, focus chain via `activeFocus`/`visualFocus`, keyboard handling, pointer math, not compositor behaviors (consent portals, layer positions, clipboard).
- Fonts: CI runners differ; tests must not assert pixel text widths; for screenshots use `QT_QPA_FONTDIR`/bundled test font (DejaVu Sans or Noto Sans, OFL) and compare with tolerance, or skip pixel compare on macOS.
- Matrix: ubuntu-latest (offscreen; add `xvfb-run` job later for xcb), windows-latest, macos-latest; each runs `ctest` with the QML tests registered via `qt_add_qml_module` + `add_test`. Qt version pinned (e.g. 6.8 LTS or newer; decision with Codex).
- Platform smoke (non-offscreen, manual/nightly): KDE Wayland session in a VM; checklist PLAT-xx.
- Mixed DPI: Qt Quick Test cannot create real mixed-DPI screens; instead test pure conversion functions (QML `SelectionMath.js`, unit-tested with ratios 1, 1.25, 1.5, 2, 3 and letterboxing); real mixed-DPI is a manual PLAT test.

### 5.3 User stories UX testing must cover (each becomes a prototype test and a QML test where applicable)
- US-01 Keyboard-driven snip: shortcut -> overlay -> adjust with arrows -> Enter -> progress -> success -> link copied (mouse never used).
- US-02 Snip cancel: Esc before confirm -> nothing uploaded, process exits 130 (prototype: no upload event); Esc after confirm during upload (confirm-protection, see 1.3.6).
- US-03 Snip failure and retry: server error -> status+Retry -> retry succeeds with same rect; second failure -> still retryable; Cancel leaves.
- US-04 First-run: not configured -> snip triggers "Open settings" -> enter server URL and token -> test connection -> save -> retry original action.
- US-05 Settings: set server and token (masked, reveal), set retention (0 = server default, number of days, server limits if known), choose archive format ZIP/tar.zst, save, reopen shows persisted values.
- US-06 Shortcut configuration: user sees the command `grab snip`, copies it, opens system shortcut settings, understands Print conflicts (Spectacle/GNOME).
- US-07 Directory upload via Dolphin: ZIP default -> archiving -> uploading -> link retrieved (copied + shown) -> open link.
- US-08 Directory with tar.zst configured: setting change affects next upload; name extension shown `.tar.zst`.
- US-09 Failure on upload (auth/network) with Open settings and retry.
- US-10 Multiple files via Dolphin: per-item states, partial failure and retry-failed.
- US-11 Link retrieval after the fact: user dismissed window, wants the URL again -> notification (in history) or `Copy again`; if v1 has no history, document the limit (open question Q4).
- US-12 Accessibility story: whole US-05 with keyboard only, and with a screen reader reading each field name/description (manual Orca check, automated via Accessible properties).
- US-13 Dark mode and 150% scale appearance of all surfaces.
- US-14 Reduced motion.
- US-15 Portal denied/cancelled and "capture unavailable" messaging (error states honest, no fake modes).

## 6. Acceptance criteria

IDs: FLOW (flows/feedback), A11Y, PLAT, plus TEST. Each is testable; method in brackets: [P] prototype browser test, [Q] Qt Quick Test, [M] manual on real platform, [C] CLI/unit.

### FLOW
- FLOW-01 [P][Q] Keyboard-only snip: from overlay open to confirmation and success state requires no pointer; focus ring visible on the overlay control; success state shows URL and "Copied".
- FLOW-02 [Q] `confirm()` is called exactly once per Enter/Space/button press and zero times on Esc or any pointer drag/release; verified by fixture call log (no accidental upload).
- FLOW-03 [P][Q] Cancel before confirm calls `cancel()`; no `confirm` call; the window closes within 200 ms (fixture).
- FLOW-04 [P][Q] Failure keeps the window open with the previous selection intact; `Retry` calls `confirm` with the same rect and display size; a failure-then-success sequence ends in the success state.
- FLOW-05 [P][Q] Every state in 1.6 is reachable and visually distinct (icon + text + action); error states show the reason text from the controller verbatim and the kind headline.
- FLOW-06 [P][Q] Not configured: any upload entry shows "Open settings" as primary action; after save, `Try again` appears; no upload attempted while unconfigured (fixture call count = 0).
- FLOW-07 [C] CLI exit codes match 1.3.7; stdout contains only URLs in the success case; progress and errors only on stderr; token never printed (grep test).
- FLOW-08 [C] `grab upload` on a directory uploads a ZIP by default and tar.zst when configured/overridden; resulting name has the extension; link copied/printed.
- FLOW-09 [P][M] Dolphin menu result window appears within 300 ms of invocation (prototype: within 300 ms of click event; real: stopwatch <=500 ms warm).
- FLOW-10 [P][Q] Multiple items: per-item progress rows; partial failure gives `Retry failed` which re-uploads only failed items.
- FLOW-11 [P][Q] Success auto-close pauses on focus/hover and never occurs while an error is present; no auto-close when screen reader active (fixture flag).
- FLOW-12 [P] URL is selectable, `Copy again` provides "Copied" confirmation text for >= 1.5 s, and URL has `Open` action.
- FLOW-13 [M] Copy-then-exit: after the process exits, pasting yields the URL on KDE Plasma Wayland (Klipper) and on GNOME Wayland; if not achievable, the UI/CLI says so (see gap G4).
- FLOW-14 [Q] Settings: serverUrl/token/archiveFormat/retentionDays edits write through to controller properties; `save()` and `testConnection()` called once; busy disables buttons and shows progress; status text displayed; retentionDays accepts 0..N integers only and shows "Server default" at 0.
- FLOW-15 [P][Q] Cancel during upload follows decision Q2; if cancellation is unsupported, no "Cancel" label is shown (honest UI).

### A11Y
- A11Y-01 [P][Q] All FLOW and settings stories complete using only Tab/Shift+Tab/Arrows/Enter/Space/Esc; no keyboard traps.
- A11Y-02 [Q][P] Every interactive item has non-empty `Accessible.name`; icon-only buttons additionally have a tooltip; test walks the item tree and fails if any `Control` with `focusPolicy != NoFocus` lacks a name.
- A11Y-03 [Q] Focus order equals visual order in Settings and Result (test asserts sequence via repeated `Tab` and `activeFocus`).
- A11Y-04 [Q][P] Focus ring is visible (`visualFocus`) on every focusable control and meets 3:1 against its background in light and dark; not shown on mouse press.
- A11Y-05 [Q][M] Status changes (uploading, success, error) are exposed as live announcements; Orca reads error text when it appears.
- A11Y-06 [Q] Snip selection changes update an accessible description "Selection W by H at X, Y" with rate limit <= 1/s.
- A11Y-07 [C][Q] Contrast checker passes for all token pairs (>= 4.5:1 text, >= 3:1 UI) in both color schemes; high-contrast palette run has all borders >= 3:1.
- A11Y-08 [P][Q] At 200% font scale no text is clipped or overlaps; Settings scrolls.
- A11Y-09 [P][Q] No information conveyed by color alone (state glyph + text).
- A11Y-10 [P][Q] Reduced motion: all animations disabled; no indeterminate motion; state changes still visible.
- A11Y-11 [Q] Required controls expose `Accessible.description` for helper text of server URL, token, retention, archive format.
- A11Y-12 [M] Orca on KDE Wayland reads Settings fields in order and announces role/value; NVDA (Windows) and VoiceOver (macOS) spot-check at the time those ports start.

### PLAT
- PLAT-01 [M] KDE Wayland: first `grab snip` shows the portal consent dialog once; the consent flow is explained in documentation and, if denied, grab shows the real error (portal message) and does not retry silently.
- PLAT-02 [M] KDE Wayland: whether permission persists across runs is documented (verify result recorded in test report).
- PLAT-03 [M] KDE: shortcut works after adding command `grab snip` in System Settings; docs note that Print must be unbound from Spectacle.
- PLAT-04 [M] KDE: Dolphin service menu appears for a file and a directory, executes `grab upload`, works for names with spaces, quotes, non-ASCII.
- PLAT-05 [M] GNOME Wayland: Settings and Result window render correctly with client-side decoration; no clipped content; shortcut doc for Settings > Keyboard.
- PLAT-06 [M] X11: overlay covers all screens/targeted screen, windows placed correctly.
- PLAT-07 [M] Mixed DPI (e.g. 100% + 150%): selection of a known 200x100 px area yields exactly a 200x100 px (physical) upload on each screen; verified by comparing uploaded dimensions.
- PLAT-08 [M][C] Dark/light switch at runtime updates all surfaces without restart (Plasma color scheme and GNOME dark mode).
- PLAT-09 [C] Startup: `grab upload --help` and the not-configured path exit within 100 ms on warm cache; `grab snip` to first frame (excluding portal time) within the budget set by Codex; idle RSS of Settings window under budget set with Codex (no QtWidgets/KF6 libs linked: `ldd` test).
- PLAT-10 [Q][C] CI: Qt Quick tests green under `QT_QPA_PLATFORM=offscreen` on Linux, Windows and macOS runners.
- PLAT-11 [M] (later) Windows: Print Screen/hotkey path and toast; macOS: Screen Recording permission prompt handled with a clear error and instructions, requires relaunch after grant.
- PLAT-12 [Q] Style pinned: all QML imports `QtQuick.Controls.Basic`; setting `QT_QUICK_CONTROLS_STYLE=Material` at runtime does not change the look (test compares Control.palette use and class names).

### TEST
- TEST-01 Fixture controllers for each QML surface exist and drive scenarios `success, networkError, authError, notConfigured, slow, portalDenied`.
- TEST-02 The prototype exposes the same scenarios via query string and a visible debug switcher.
- TEST-03 Test report committed with story id, steps, screenshots, severity, fix commit, retest result.

## 7. Contract gaps vs core.md and proposed API

G1. Third QML surface (UploadWindow) is needed for `grab upload` and Dolphin; core.md lists only two QML windows. Proposed: `UploadWindow.qml` (Window root, `required property var controller`), shown by the same entry point when `grab upload --gui` or no TTY.

Proposed `UploadController` (C++ QObject, QML_ELEMENT or context):
```
// readonly
Q_PROPERTY(QString state READ state NOTIFY stateChanged)  // "preparing"|"archiving"|"uploading"|"success"|"error"|"notConfigured"
Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)
Q_PROPERTY(QVariantList items READ items NOTIFY itemsChanged)
 // each item: { id, name, isDirectory, archiveFormat, state, bytesDone, bytesTotal, progress (-1 indeterminate),
 //              url, errorKind, errorMessage, retryable }
Q_PROPERTY(qreal progress READ progress NOTIFY progressChanged)   // aggregate, -1 indeterminate
Q_PROPERTY(QString errorKind READ errorKind NOTIFY stateChanged)  // notConfigured|auth|network|server|local|capture|clipboard
Q_PROPERTY(QString statusText READ statusText NOTIFY stateChanged)
Q_PROPERTY(QStringList urls READ urls NOTIFY urlsChanged)
Q_PROPERTY(bool clipboardOk READ clipboardOk NOTIFY clipboardChanged)
Q_PROPERTY(bool reducedMotion ...) Q_PROPERTY(bool accessibilityActive ...) // may live on a shared AppEnvironment object
// invokables
Q_INVOKABLE void cancel();              // aborts all, closes window
Q_INVOKABLE void retry(const QString &itemId = {});   // empty = all failed
Q_INVOKABLE void copyUrls();            // re-copy; updates clipboardOk
Q_INVOKABLE void openUrl(const QString &url);
Q_INVOKABLE void openSettings();
Q_INVOKABLE void close();               // allowed to end process after clipboard handoff
```
G2. Snip/Settings: `statusKind` (`idle|uploading|success|error`), `errorKind`, `progress` (-1 indeterminate), `resultUrl`, `clipboardOk` (same as the earlier status.md questions 2-3) are needed to render honest states; free text `status` alone cannot drive Retry vs Open settings.
G3. Shared environment object (`AppEnvironment` or `Theme` backing): `reducedMotion`, `accessibilityActive`, `monoFont`, `platform` (`kde|gnome|x11|windows|macos`), `canOpenShortcutSettings`, `openShortcutSettings()`, `shortcutCommand` (already planned), `configured` (bool: server URL + token present) so the UI can show not-configured proactively.
G4. Clipboard handoff on Wayland: owner process exit loses selection without a manager. Needs core decision: keep the process alive until clipboard is read once / N seconds (Result window gives a focused surface to set it), or document Klipper/GNOME limitation. UI shows `clipboardOk=false` honestly.
G5. Cancel semantics: is `cancel()` after `confirm()` an abort of the in-flight upload? Does the process continue headless after the window closes (then S3 notification)? Needed for 1.3.6.
G6. Notification API in C++ (`Notifier::notify(kind, title, body, url)`), used when no window or window unfocused; actions only when process lingers.
G7. Exit codes and `--json`, `--quiet`, `--gui`, `--no-copy`, `--archive` CLI flags (Codex-owned; listed in 1.3/1.4 for review).
G8. Single-instance behavior: a second `grab snip` while overlay is open should be ignored/raise existing (no resident, but a lock file or D-Bus name is cheap). Decide with Codex.
G9. Settings should expose `configured`, `tokenStored` (existing question 6) and `dirty/valid` or keep validation in QML (question 8).

## 8. Open questions
- Q1 Do Windows/macOS accept a tiny optional resident hotkey helper (contradicts "no resident")? Without it Print Screen cannot be bound by us.
- Q2 Is Esc after confirm an upload abort (HTTP cancel) or just a window hide? Which is acceptable to Codex?
- Q3 Qt version floor (6.5 vs 6.8 LTS+): `Qt.styleHints.colorScheme` needs 6.5, setter 6.8, `Accessible.announce` possibly newer (verify), FluentWinUI3 6.7.
- Q4 Recent-links history in v1? Without it, link retrieval after dismissal relies on notification history/clipboard manager.
- Q5 Multi-file Dolphin selection: separate uploads vs one archive?
- Q6 Does the Screenshot portal on Plasma remember consent for a non-sandboxed app? Must be tested on a real Plasma session (PLAT-02).
