# grab UI prototype

An interactive HTML/CSS/JS prototype of grab's desktop UI: the snip overlay, the Settings window and
the command-line / file-manager results. It is a design and UX-testing artifact. The shipping UI is the
QML module in `client/qml/`, which uses the same states, wording, keys, tokens and the same pure logic
(`js/selection-math.js` and `js/form-logic.js` are the QML `logic/*.js` files without the
`.pragma library` line).

Nothing here talks to a server. Every outcome comes from a mock controller that follows the contract in
`design/requirements.md` section 3.

## Run

No build step, no dependencies, no network access.

```sh
# either open the file directly
xdg-open design/prototype/index.html

# or serve it
cd design/prototype && python3 -m http.server 8000   # then http://localhost:8000/
```

## Surfaces

| Link | What it is |
|---|---|
| `index.html#launcher` | Launcher with links to the surfaces and the test stories |
| `index.html#snip` | Snip overlay over a drawn "frozen desktop" (what `grab snip` shows) |
| `index.html#settings` | Settings window: Upload, Files & archives, Capture, Shortcut |
| `index.html#folder` | Simulated terminal and OS notification for `grab upload <dir>` and the file-manager action |

It is one page with hash routes, so the mock "saved config" is shared between Settings and Folder upload
even when opened from `file://`.

## Prototype controls

The dashed bar at the top and the panel on the right are prototype chrome, not part of grab.
`?dev=0` hides both; `?drawer=0` starts with the panel collapsed. `F6` moves keyboard focus between the
product UI and the panel.

| Control | Query parameter | Values |
|---|---|---|
| Scenario preset | `scenario` | `success`, `slow`, `uploadError`, `errorThenSuccess`, `authError`, `copyFailed`, `notConfigured`, `capWindowOff`, `tlsError` |
| Upload outcome | `upload` | `success`, `copyFailed` (Copy again works), `copyFailedAlways`, `serverError`, `networkError`, `authError`, `errorThenSuccess`, `slow` (8 s with progress), `slowIndeterminate` (8 s, no progress) |
| Test connection | `test` | `ok` (server info: default 30 days, max 365 days, 512 MB), `okNoInfo`, `auth`, `tls`, `network`, `slow` (20 s, shows "Still waiting") |
| Save | `save` | `ok`, `error` |
| Platform | `platform` | `kde`, `windows`, `macos` (window frame, Shortcut page, notification wording) |
| Display scale factor | `dpr` | `1`, `1.25`, `1.5`, `2`: the frozen frame has `window size × factor` physical pixels |
| Letterboxed frame | `letterbox` | `1`: a 4:3 frame that does not fill the window (bars are not selectable) |
| Stored config | `config` | `configured`, `empty` (first run). `scenario=notConfigured` also empties it |
| Text size | `scale` | `1`, `2` (200%) |
| Reduce motion | `motion` | `reduce` (the OS setting is honored too) |
| Theme | `theme` | `auto` (follows the OS), `light`, `dark`; also the Theme button |

Example: `index.html?scenario=errorThenSuccess&dpr=1.5&theme=dark#snip`.

`capWindowOff` is the default state: Window capture is visibly unavailable in every scenario. With an
empty stored config the snip overlay does not open, because `grab snip` exits with a notification before
capturing; the Snip page and the Folder upload page show that notification text.

The panel also shows:

- **Controller call log**: every property write and call the UI makes (`snip.confirm(...)`,
  `settings.set serverUrl`, `settings.testConnection()`, ...). For `confirm` it also shows the crop core
  would compute from the arguments. The token is never logged, only its length.
- **Announcements**: the text sent to screen readers (the QML UI uses `Accessible.announce()`).
- **Simulated clipboard**: what grab or a Copy button last put on the clipboard. "Put sample token on
  clipboard" makes the Settings **Paste** button testable without clipboard permissions.

## For automated testers

- Every control has a stable `id` and `data-testid` (`snip-overlay`, `snip-selection`, `handle-nw` ...
  `handle-w`, `mode-region`, `mode-display`, `mode-window`, `snip-upload`, `snip-cancel`, `snip-abort`,
  `snip-retry`, `snip-copy`, `snip-close`, `snip-readout`, `snip-hint`, `server-url`, `token`,
  `token-reveal`, `token-paste`, `retention`, `chip-0|1|7|30|90`, `archive-zip`, `archive-tarzst`,
  `btn-test`, `btn-revert`, `btn-save`, `tab-upload|files|capture|shortcut`, `result-card`,
  `close-guard`, `guard-save|discard|cancel`, `shortcut-command`, `shortcut-copy`, `run-cli`,
  `run-dolphin`, `terminal`, `notifications`, `call-log`, `announce-log`, `sim-clipboard`).
- `#snip[data-state]` is one of `initial`, `dragging`, `selected`, `adjusting`, `display`, `uploading`,
  `error`, `success`, `successCopyFailed`, `closed`. `#snip-readout[data-rect]` is `x,y,w,h` in physical
  pixels.
- `Snip.debug()` and `Settings.debug()` return the current selection / draft for assertions.
- Unavailable controls use `aria-disabled="true"` and stay focusable so that their reason can be read.

## Browser limits

- A real browser keeps `Ctrl+W` and `Ctrl+1..4` for itself. Use `Esc` to close Settings and the sidebar
  (Up/Down) to change pages; scripted key events (Playwright) do reach the page.
- In Settings, `Alt+S/A/R` mnemonics are browser access keys (`Alt+Shift+key` in some browsers).
- The snip overlay fills the prototype stage instead of a real full-screen window, and the "frozen
  desktop" is a drawing.
