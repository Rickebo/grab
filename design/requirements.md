# grab desktop UI: requirements (v0.1)

Status: consolidated 2026-12-05 from design/discovery/{snip-overlay,settings-profiles,platform-a11y-feedback}.md,
core.md and Codex's answers (core-replies.md, core-update.md and core-replies-round2.md, which are
AUTHORITATIVE; a later file wins where they differ), plus orchestrator decisions. Revised 2026-12-05 for
the round-2 answers (section 8).
This file overrides the discovery docs wherever they differ. Audience: the designer (HTML prototype under
`design/`, shipping QML under `client/qml/`) and phase-3 UX testers.

Verification tags: **[P]** prototype in a browser, **[Q]** Qt Quick Test with a fixture controller,
**[M]** manual on a real KDE Plasma Wayland session, **[C]** CLI/unit test (mostly Codex-owned).

Terms: *logical px* = Qt Quick item units. *Physical px* = pixels of the frozen frame (`imageWidth` x
`imageHeight`). `s` = displayed-image scale (logical per physical). `selPx` = the selection as an integer
rect in physical px (source of truth).

---

## 1. Scope

### 1.1 In v0.1 (live)
- **Snip overlay** (`grab snip`): frozen frame of one monitor in one window; Region mode (drag, move,
  8 resize handles, flip, clamp, 4x4 physical px minimum) and Display mode (whole frame via `confirmFull()`);
  full keyboard operation; physical-px size readout; optional magnifier; in-overlay upload progress,
  abort, error with Retry, success with URL and copy state.
- **Settings** for one self-hosted HTTP(S) profile: server URL, token (masked, reveal), retention days
  (0 = server default, bounded by server max when known), directory archive format (zip | tar.zst),
  connection test with server info, save, unsaved-changes guard, shortcut setup instructions with the
  copyable `shortcutCommand` (`grab snip`).
- Theme: Qt Quick Controls **Basic** style (imported explicitly) with our own themed components; colors
  derived from the system palette, light and dark.
- Accessibility baseline (section 5.3), reduced motion, 200% text scale.
- CLI and Dolphin uploads (Codex-owned, no QML window): URL on stdout, clipboard best-effort, and an OS
  notification (`notify-send` on Plasma); directories archived in the configured format.
- Qt 6.8 minimum. HTTPS uses Qt's normal CA rules; self-signed homelab servers work by adding their CA to
  the OS trust store (no bypass checkbox).

### 1.2 Visibly unavailable in v0.1 (shown, disabled, honest reason; never a fake form)
- Snip **Window** mode (active window, window pick, covered windows): button visible, disabled, reason
  text. Driven by `capabilities` (currently all three false).
- Providers **S3, FTP, FTPS, SFTP**: listed with a "Coming later" badge and their capability column.
- Multiple profiles ("Add profile" disabled).
- Capture preferences (default mode, double-click to confirm, magnifier default): shown as disabled
  "Coming later" rows on the Capture page; v0.1 behavior is stated as fixed text.
- In-app shortcut recorder (Windows/macOS later): disabled row with reason "On KDE, shortcuts are set in
  System Settings".

### 1.3 Out of v0.1 (not shown)
**UploadWindow** (a QML result/progress window for CLI/Dolphin uploads; core-update: OS notification
instead); TLS "trust this certificate" / self-signed bypass; machine-readable error codes in QML;
upload history / recent links; annotations, blur, OCR, save-to-file, copy image; multi-monitor or
cross-screen selection; window list and `confirmWindow`; video/GIF; theme/language override; autostart;
notification thumbnails; archive compression level/excludes; save-locally-on-failure; rebindable snip keys;
upload-on-release by default; Windows/macOS ports (layouts must not preclude them).

---

## 2. Surfaces and entry points

| ID | Surface | Purpose | Entry points | Status |
|---|---|---|---|---|
| S1 | `SnipWindow.qml` (frameless, full-screen on the screen C++ sets) | Select region/display on a frozen frame, confirm explicitly, show upload progress, error + Retry, success URL | KDE custom shortcut running `grab snip` (e.g. Print); terminal `grab snip`. Core shows it only after acquiring a frame. | Agreed |
| S1a | Snip help overlay (inside S1) | Key reference | `F1` or `?` in S1 | QML-only |
| S2 | `SettingsWindow.qml` (normal decorated window, ~640x560, min 560x480) | Configure server, token, retention, archive format; test; save; shortcut instructions | App launcher entry / `grab settings` (command name to confirm, Q-6) | Agreed |
| S2a | Unsaved-changes dialog (inside S2) | Save / Discard / Cancel on close while dirty | Close, Esc, Ctrl+W while dirty | QML-only |
| S4 | CLI stdout/stderr + exit code | Authoritative scripting output; URL on stdout | `grab upload <file\|dir>...`; Dolphin "Upload with grab" | Codex-owned |
| S5 | OS notification (`notify-send` on Plasma) | Result feedback for CLI/Dolphin uploads (URL, copied or failure text) | same as S4 | Codex-owned; not a QML surface. Prototype only simulates it. |

There is no S3: the UploadWindow is out of v0.1 (core-update.md).
Window chrome: only S1 is frameless. S2 uses the platform frame; no custom title bars, no menu bars.

---

## 3. Controller contract

### 3.1 Agreed (core.md + core-replies.md)

Both windows: QML root has `required property var controller`, supplied by C++ before QML creates the
window. QML module `Grab` under `client/qml/`. Qt 6.8 minimum (so `Accessible.announce()` and
`Qt.styleHints.colorScheme` are available). C++ sets the Qt Quick Controls Basic style; QML still imports
`QtQuick.Controls.Basic` explicitly. Design owns QML documents and QML-only components; Codex owns C++,
CMake, entry point. Failures reach QML only as free text in `status`; there is no error code, and the UI
must never classify or parse errors.

**SnipWindow.qml** (root `Window` with `visible: false`; C++ selects the output, sets `screen` and calls
`showFullScreen()`)

| Member | Kind | Semantics |
|---|---|---|
| `imageUrl` | readonly url | Frozen frame of this monitor. |
| `imageWidth`, `imageHeight` | readonly int | Frame size in **physical** px. |
| `busy` | readonly bool | Upload in flight. |
| `status` | readonly string | Human-readable status/error text; display verbatim. |
| `statusKind` | readonly string | `idle` \| `uploading` \| `success` \| `error`. |
| `progress` | readonly real | 0..1, or `-1` = indeterminate. |
| `resultUrl` | readonly string | Share URL, set on success. |
| `copied` | readonly bool | The platform clipboard helper (wl-copy, xclip, clip.exe, pbcopy) succeeded. On Wayland the content survives grab exiting, so "Link copied" is accurate. |
| `capabilities` | readonly QVariantMap | `{region:true, fullDisplay:true, activeWindow:false, windowPick:false, coveredWindows:false}`. |
| `confirm(x, y, w, h, dispW, dispH)` | invokable | Selection in logical coords relative to the rendered image origin (letterbox offset removed) plus displayed image size. Only on explicit action. |
| `confirmFull()` | invokable | Upload the whole frame of this snip session. |
| `cancel()` | invokable | Idle (incl. error and copy-failed success): dismiss overlay. Busy: abort the HTTP request, keep the window and selection; core then reports `statusKind == "idle"` with `status == "Upload canceled."`. |
| `retryCopy()` | invokable | Copy-failed success state only: try the clipboard copy again; `copied` becomes true on success. QML still feature-detects it. |

Lifecycle agreed: overlay stays open during upload. On success QML shows the success state; core
auto-closes (~1.5 s) **only when `copied == true`**; when `copied == false` the window stays open with the
URL (selectable for manual copy), a **Copy again** button (`retryCopy()`) and **Close** until the user
dismisses it (`cancel()`). `grab snip` without a configured server never shows the overlay: the CLI
shows a notification ending in "Open grab settings to configure uploads." and exits before capturing. On failure the window stays open with the
selection preserved for Retry. Esc/Cancel during upload aborts and leaves the selection; a second Esc
dismisses.
One window, one monitor in v0.1. Crop math (logical to source) is platform-independent.

Selection behaviors are **QML properties of SnipWindow** (core.md: "configurable independently of native
code"), not controller members: `minSelectionPx: 4`, `doubleClickConfirms: false`,
`confirmOnRelease: false`, `showMagnifier: true`, `inputGuardMs: 150`.

**SettingsWindow.qml** (root `Window`/`ApplicationWindow`)

| Member | Kind | Semantics |
|---|---|---|
| `serverUrl` | writable string | Base URL; `https://` expected (Qt's normal CA rules, no bypass), `http://` allowed (local/trusted). |
| `token` | writable string | Stored in the owner-only local config file; UI masks it. No `tokenStored`. |
| `archiveFormat` | writable string | `"zip"` (default) \| `"tar.zst"`. |
| `retentionDays` | writable int | `0` = server default. |
| `status` | readonly string | Actionable text for the last test/save; display verbatim. |
| `statusKind` | readonly string | `idle` \| `testing` \| `success` \| `error`. |
| `busy` | readonly bool | Connection test in progress. Only `testConnection()` is asynchronous; `save()` never sets it. |
| `serverInfo` | readonly QVariantMap | After a successful test: `maxRetentionDays`, `defaultRetentionDays`, `maxUploadBytes` (each may be missing). No server version. Cleared when a test starts and empty after a failed test. It is not cleared when the inputs change: QML remembers which draft values were tested and treats it as stale otherwise. |
| `shortcutCommand` | readonly string | `"grab snip"`. |
| `testConnection()` | invokable | Tests the values currently in the properties (unsaved values allowed). |
| `save()` | invokable | Synchronous. Validates and persists; sets `statusKind` to `success` or `error` with `status` text before returning. |

Agreed division: dirty/form feedback lives in QML; controller validates on test and save. Property
writes are staged and persist only on `save()`; on open the properties hold the persisted values
(without env overrides), which is QML's baseline. Settings opens with `grab settings` or the KDE
launcher entry; every command runs on demand and there is no single-instance daemon.
`GRAB_TOKEN`/`GRAB_SERVER_URL` env overrides are CLI/CI only and never saved. No upload history.

**Draft rule (orchestrator decision):** QML keeps a draft object, initialized from the controller on open
(the *baseline*). Keystrokes never write controller properties. On Test or Save, QML writes all four
draft values into the writable properties, then calls `testConnection()` / `save()`. After a successful
save the baseline becomes the draft. Revert = draft := baseline.

### 3.2 Proposed, not in v0.1 (QML must work without every one of these)

Round 2: none of these proposals ships in v0.1. Controls that would need them stay hidden. For reduced
motion and high contrast QML uses platform hints where Qt exposes them and otherwise skips them.

Feature-detect everything outside 3.1, and also guard agreed members added later:
`function has(k) { return controller && controller[k] !== undefined }`;
for invokables `typeof controller.foo === "function"`. The fixture controllers implement both
"agreed only" and "agreed + proposed" variants; tests run against both.

| # | Window | Proposed member | Fallback when absent |
|---|---|---|---|
| P1 | Snip | `capabilityReasons: map` (per disabled mode reason text) | QML default text: "Window capture isn't available on this system yet. Region and Display work." |
| P4 | Both / shared env | `reducedMotion`, `highContrast`, `accessibilityActive`: bool | `false`; prototype uses `prefers-reduced-motion`. |
| P5 | Snip | Persisted snip preferences (`snipSettings`: defaultMode, doubleClickConfirms, showMagnifier) | QML property defaults from 3.1. |
| P7 | Settings | `canOpenShortcutSettings: bool`, `openShortcutSettings(): bool` (`kcmshell6 kcm_keys`) | Button hidden; written steps only. |
| P8 | Settings | `cancelTest()` | No cancel; after 15 s show "Still waiting. The server may be slow or unreachable." |
| P9 | Settings | `providers: list` with capability objects | Capability matrix hardcoded in QML (section 4.6). |
| P10 | Settings | `configured: bool`, `configPath: string`, `envOverrideActive: bool` | Derive "first run" from empty `serverUrl` and `token`; omit path line. |
| P11 | Settings | Signals `saved()`, `testFinished(bool ok)` | QML tracks `lastAction` (test\|save) and watches `busy`/`statusKind`. |
| (deferred by Codex) | Snip | `windows` list, `confirmWindow(id, fullContent)` | Window mode stays disabled. Not requested for v0.1. |

Withdrawn or rejected by Codex (do not propose again for v0.1): `confirmPixels`, `retry()`,
`tokenStored`, controller-side `dirty`/`revert()`, server `version`, per-screen `selectionClaimed`,
`copyResult()` (superseded by the agreed `retryCopy()`), any `errorKind`/`errorCode` for Snip or Settings
(free-text `status` only), UploadWindow/`UploadController` (out of v0.1).

Generic contextual help (shown under the verbatim `status`, never chosen by classifying the error):
- Snip error: "Retry keeps your selection. If this keeps happening, check the server address and token
  in grab Settings."
- Settings test/save error: "Check that the address is right and the server is running, that the token
  is current, and for HTTPS with your own certificate authority, that its CA certificate is installed in
  your system's trust store (grab has no option to skip certificate checks)."

---

## 4. User flows and interaction states

### 4.1 Flows

**F1 Region snip by mouse**
1. User presses the bound key; KDE runs `grab snip`. Core captures (first time: portal consent, system UI).
2. S1 appears on that monitor: frame dimmed, hint pill "Drag to select · D full display · Esc discards · F1 keys".
3. User drags; live readout `1280 × 720` in physical px; magnifier at the moving corner.
4. User adjusts with handles or drags inside to move.
5. User presses Enter or clicks **Upload**. QML calls `confirm(...)` once (snapped args, 4.3).
6. Toolbar shows progress ("Uploading… 40%" or indeterminate); handles hidden.
7. Success: "Link copied" + URL (middle-elided); core closes the window ~1.5 s later (only because
   `copied == true`; see F7 otherwise).

**F2 Keyboard-only snip**
1. Shortcut opens S1; focus is on the overlay item.
2. Press an arrow key: a centered rect of 50% of the frame appears, selected and focused.
3. Shift+Arrows move by 10 px, Arrows by 1 px; Ctrl(+Shift)+Arrows resize from the bottom-right;
   Tab to a handle and arrow it to move that edge/corner.
4. Readout and debounced announcement "Selection 1000 by 500 pixels at 125, 125".
5. Enter: upload, progress announced, success announced ("Link copied"), window closes.

**F3 Display snip**: shortcut, `D` (or Ctrl+A, or click **Display**), whole frame outlined, readout =
`imageWidth × imageHeight`, Enter calls `confirmFull()`.

**F4 Window mode unavailable**: user presses `W` or focuses **Window**: mode does not change, hint line
and the button's description show the reason (P1 or default text); screen reader announces it.

**F5 Failure and retry**
1. Enter, uploading, then `statusKind == "error"`.
2. Error card: icon + generic headline "Upload failed" + `status` verbatim (e.g. "The server rejected
   the upload token. Check it in grab settings.") + generic help that does not depend on the kind of
   error ("If the server address or token changed, run `grab settings` and fix it there. Otherwise
   choose Retry; your selection is kept."). The selection stays visible but is locked and its handles
   are hidden; Tab stays inside the card. Buttons **Retry** (default), **Adjust selection**,
   **Discard** (R1-06, R1-07).
3. Enter/Retry calls `confirm()` with the identical args (or `confirmFull()` if the last action was full).
4. Alternatively **Adjust selection** puts the error aside: the handles return, the user edits, and
   Enter uploads the edited rect.
5. Esc / Discard calls `cancel()`: "Screenshot discarded" is announced and the overlay closes.

**F6 Cancel and abort**
- Idle (initial/selected/error): Esc, right-click without selection, or **Discard** calls `cancel()`;
  nothing uploaded or copied; "Screenshot discarded" is announced (R1-08). While dragging, Esc only
  aborts the drag.
- Busy: Esc or **Stop upload** calls `cancel()` once, which aborts the HTTP request; QML returns to the
  selected state with the same selection; Enter re-uploads; a second Esc (now idle) dismisses.

**F7 Success with copy failure**: `statusKind == "success"`, `copied == false`: show URL (selectable,
monospace), text "Copy failed — copy manually", **Copy again** button (`retryCopy()`; when it succeeds
`copied` becomes true and the normal "Link copied" state follows), Ctrl+C copies the URL from QML. Core
does not auto-close; the window stays until the user presses Esc or **Close** (both call `cancel()`).

**F8 First-time setup**
1. User opens Settings (empty `serverUrl` and `token`). Upload page, focus in Server URL, banner
   "Set up your server to start uploading. You need its address and an access token."
2. Types `grab.home.lan:8443`; on blur it becomes `https://grab.home.lan:8443` with note "Added https://".
3. Tabs to Token, pastes (masked; "Pasted, 43 characters").
4. **Test connection** (Ctrl+Enter): QML writes draft, calls `testConnection()`; "Testing…"; success card
   "Connected to grab.home.lan" + default/max retention, max upload size (each only if reported).
5. **Save** (Ctrl+S): "Saved". One-time hint "Next: set a shortcut" linking to the Shortcut page.

**F9 Retention**: Upload page, Retention: choose chip (Server default, 1, 7, 30, 90 days; chips above the
server max are disabled) or type in the spin box (0 or any positive whole number). Sentence updates: "New uploads expire after 7 days
(server-enforced)." / "New uploads follow the server default (30 days)." Values above
`serverInfo.maxRetentionDays` (known only after a successful test of the current URL and token) clamp
with "Server allows at most N days."; before that the form hints that servers often allow up to 90 days
and only enforces the hard limit of 106751 days. Fixed note: "grab never deletes
files on the server; the server removes expired uploads. Changing this affects new uploads only." Save.

**F10 Archive format**: Files & archives page, radio ZIP (default) / tar.zst, each with a one-line
trade-off; preview `my-folder.zip` / `my-folder.tar.zst`; note "Single files upload as they are. Applies
to folders uploaded from the CLI or Dolphin, from the next upload on." Save.

**F11 Shortcut (KDE)**: Shortcut page: three numbered steps (System Settings > Keyboard > Shortcuts >
Add Command; paste command; assign key), read-only `grab snip` field + **Copy** ("Copied"), **Open System
Settings** only if P7 present, note "Print Screen is used by Spectacle on a fresh install; change that
entry first." Status line "grab can't detect whether the shortcut is set."

**F12 Directory upload and link retrieval (CLI/Dolphin)**
1. `grab upload ~/my-folder` (or Dolphin "Upload with grab").
2. Core archives with `archiveFormat` (stderr: `archiving my-folder (zip)…`), uploads.
3. stdout: the URL only; clipboard best-effort; OS notification (`notify-send` on Plasma) with the URL
   and whether it was copied, or the failure text. Exit 0 on success.
4. Link retrieval: paste from clipboard, copy from the terminal, or from the notification (Plasma keeps
   it in notification history). No grab window is shown. The prototype simulates the terminal
   transcript and the notification only.

**F13 Bad token**: Test gives `statusKind == "error"`; the error card shows "Connection test failed",
the `status` text verbatim (e.g. "The server rejected the upload token. Check it in grab settings.") and the generic help. User
pastes a new token; any stale result card is marked "Settings changed since last test"; Test again; Save.

**F14 Self-signed HTTPS**: Test fails with core's certificate message in `status`; the generic help
points to installing the CA certificate in the OS trust store. There is no "trust anyway" control.

### 4.2 Snip state table (S1)

QML-owned states plus states derived from `statusKind`. Busy states ignore pointer input on the frame.

| State | Enter condition | Visible | Inputs |
|---|---|---|---|
| guard | C++ calls `showFullScreen()` (root starts `visible: false`) | frame, no hint yet | all input ignored for `inputGuardMs` (150 ms) after first frame; auto-repeat Enter always ignored |
| initial | no selection, `statusKind` idle | dim scrim, hint pill, crosshair, magnifier + coords, mode switcher (Region/Display/Window-disabled) | drag ≥ start-drag distance: dragging; click: no-op; Arrow: default 50% rect; D/Ctrl+A: display; Enter: hint "Select an area first"; Esc/right-click: `cancel()` |
| dragging | press+move | rect undimmed inside, readout near pointer, Shift = square | release ≥ 4x4 phys: selected (never confirms unless `confirmOnRelease`); smaller: initial; Esc/right-click: abort drag to initial |
| selected | release, arrows, Retry state edit | two-tone border, 8 handles, readout `W × H` + `x, y`, toolbar at rect (modes, Upload, Discard, help); 16 px clear of the handles: below, else above, else inside; with large text or a small screen it drops key caps, then labels, then wraps (R1-03) | drag inside: move; handle: resize (flip past opposite edge); drag outside: new selection; Enter/Upload: confirmPending; double-click inside: confirm only if `doubleClickConfirms`; right-click: clear; Esc: `cancel()` |
| adjusting | move/resize in progress | as selected, focused handle 12 px + ring | release/key-up: selected; clamp to frame |
| display | D/Ctrl+A/Display button | whole frame outlined, readout `imageWidth × imageHeight`, no handles | Enter: `confirmFull()`; drag/arrows/handles: switch to Region with the full rect; R: region; Esc: `cancel()` |
| confirmPending | confirm/confirmFull called | selection frozen | swallow further confirms until `busy` or `statusKind` changes; release after 2 s if nothing changes |
| uploading | `busy` / `statusKind == "uploading"` | selection kept, handles hidden, outside dimmed more, progress bar (`progress >= 0`) or indeterminate (static "Uploading…" with reduced motion), **Stop upload**, hint "Esc stops the upload" | Esc/Stop upload: `cancel()` once (abort, selection kept; returns to selected when not busy); everything else ignored |
| error | `statusKind == "error"` | selection shown but locked, handles hidden, error card: icon, "Upload failed", `status` verbatim, generic help, Retry (default), Adjust selection, Discard | Enter/Retry: same confirm call; Tab stays in the card; Adjust selection: back to selected (error put aside until the next request); Esc/Discard: `cancel()` |
| success | `statusKind == "success"`, `copied` | check icon, "Link copied", URL | Ctrl+C: copy URL again; core auto-closes ~1.5 s |
| successCopyFailed | success, `!copied` | warning icon, URL selectable, "Copy failed — copy manually", **Copy again** focused, **Close** | Enter/Copy again: `retryCopy()`; Ctrl+C: QML copies the URL; Esc/Close: `cancel()`; stays open until dismissed |
| help | F1 / ? | key reference sheet over the frame | F1/?/Esc: close help |

### 4.3 Geometry and DPI rules (S1)
- Fit with aspect kept: `s = min(W_l / imageWidth, H_l / imageHeight)`, displayed `D = (imageWidth·s,
  imageHeight·s)`, offset `o = ((W_l − D_w)/2, (H_l − D_h)/2)`. Letterbox is neutral dark and not
  selectable; pointer positions clamp to the image rect.
- Normal case `s = 1/dpr`, `o = 0`: render 1:1 (`smooth: false`, `mipmap: false`, `sourceSize` = frame,
  whole-device-pixel position).
- Source of truth `selPx` (integers). Pointer to physical: `round((p − o)/s)` per edge, clamped to
  `[0, imageWidth]`; width = `x1 − x0` (edges rounded, not sizes).
- **Snap before confirm**: `confirm(selPx.x·s, selPx.y·s, selPx.w·s, selPx.h·s, D_w, D_h)`. Core's
  `round(v · imageWidth / D_w)` then returns `selPx` exactly.
- Moving clamps the whole rect (size kept); resizing clamps only the moving edge. Minimum 4x4 physical.
- Readout always in physical px (`1000 × 500`, U+00D7, tabular figures, own opaque pill). No logical
  size by default.
- Conversion logic lives in a pure `SelectionMath.js` shared by QML and unit tests.

### 4.4 Settings state table (S2)

Two independent axes: QML draft state and controller request state (`lastAction` = test | save).

| State | Condition | Visible | Actions |
|---|---|---|---|
| firstRun | baseline `serverUrl` and `token` empty | setup banner, focus in Server URL, footer "Enter a server address and token." | Test/Save disabled until both valid |
| clean | draft == baseline | Save disabled, Revert disabled | Test enabled if valid |
| dirty | draft != baseline | footer "Unsaved changes", dot on affected sidebar item, Save emphasized | Save, Revert, Test |
| invalid | any field error | inline error under field (icon + text), footer "N problems", Save/Test disabled with reason | errors shown after blur or 300 ms pause, never on first keystroke |
| testing | `lastAction==test` and `busy`/`statusKind=="testing"` | Test → "Testing…" + busy indicator, footer "Contacting host…", Save disabled; fields stay editable | after 15 s: "Still waiting…" (or Cancel if P8) |
| testOk | `lastAction==test`, `statusKind=="success"` | result card: check, "Connected to host", serverInfo rows present only | editing URL/token marks card "Settings changed since last test" |
| testFailed | `lastAction==test`, `statusKind=="error"` | error card (alert role): icon, "Connection test failed", `status` verbatim, generic help incl. OS trust store hint; no field highlighted (no error classification) | Retry test; no focus steal |
| saved | `save()` returned with `statusKind=="success"` (synchronous) | footer "Saved" (3 s, announced); if no passing test for these values: "Saved, not verified" + "Test now" | baseline := draft |
| saveFailed | `save()` returned with `statusKind=="error"` | card "Couldn't save settings" + `status` verbatim + generic help; draft preserved | Save stays enabled |
| closeGuard | close while dirty | modal: **Save** (default) / **Discard** / **Cancel**; if invalid, Save becomes **Fix problems** | Esc = Cancel, focus restored |

### 4.5 Settings layout
Sidebar (one tab stop, Up/Down inside, Ctrl+1..4): **Upload**, **Files & archives**, **Capture**,
**Shortcut**. Shared footer on all pages: left status line (live region), right **Test connection**,
**Revert**, **Save**.

- **Upload** (R1-01): one row "Uploads go to: Home server, HTTP(S) grab server, Live"; Server URL;
  Access token (masked, Show/Hide, Paste); Retention (chips + spin box, sentence, never-deletes note);
  "What this server supports" strip; then a collapsed disclosure "More providers: S3, FTP, FTPS, SFTP
  (coming later)" holding S3/FTP/FTPS/SFTP and "Add profile" as focusable, unavailable rows (name +
  reason, open no form) and the capability matrix. At 1200x800 the first view shows the URL, the
  token and Test/Save.
- **Result card** (R1-02): between the pages and the footer, visible on every page, dismissable. A
  finished test announces core's status text. Editing the URL or token afterwards marks the card and
  the footer "Settings changed since last test".
- **Footer**: Test connection is hidden on the Capture and Shortcut pages (R1-12).
- **Files & archives**: archive format radios, trade-off text, filename preview, scope note.
- **Capture**: fixed statements: "grab uploads only when you press Enter or Upload. A single click or
  releasing the mouse never uploads." "Available: Region, Display. Window capture: not available yet."
  Disabled Coming-later rows: default mode, double-click to confirm, show magnifier.
- **Shortcut**: F11 content.

Field rules:
- Server URL: trim; missing scheme gets `https://` on blur (note); host required; reject userinfo
  ("Put the token in the token field, not the URL"), query/fragment ("Remove everything after the address
  (? or #)"); strip trailing `/`, keep path prefix. `http://` to a host that is not loopback, RFC1918,
  `*.local`, `*.lan`, or `*.home.arpa`: persistent warning "This connection is not encrypted. Your token and
  files can be read on the network." (allowed).
- Token: password echo, Show/Hide (session only, re-masks on window close), Paste trims whitespace and
  reports only length; help "Stored in grab's config file, readable only by your user account. To create
  one, run `openssl rand -hex 32` and set the same value as `GRAB_TOKEN` on the server."; never in
  any accessible name/description (announce "Token set, hidden"); required non-empty, no inner
  whitespace, ≤ 512 chars.
- Retention: integer spin box `0..max`, `max = serverInfo.maxRetentionDays` when a test of the current
  URL and token reported it, else 106751 (the server's duration limit; no invented lower cutoff) with the
  hint that servers often allow up to 90 days; 0 shown as "Server default" (plus "(N days)" when
  `defaultRetentionDays` known). The server rejects values above its maximum.
- Archive: values exactly `"zip"` / `"tar.zst"`.

### 4.6 Provider capability matrix (hardcoded until P9)

| Capability | HTTP(S) grab server | S3 | FTP | FTPS | SFTP |
|---|---|---|---|---|---|
| v0.1 status | Live | Coming later | Coming later | Coming later | Coming later |
| Auth | Bearer token | Access key + secret | User + password | User + password | Password or key |
| Encrypted transport | Yes (https) / No (http) | Yes | No | Yes | Yes |
| Share link | From server | Presigned or public prefix | Needs public URL prefix | Needs public URL prefix | Needs public URL prefix |
| Server-side retention set by grab | Yes | No (bucket lifecycle) | No | No | No |
| grab deletes expired files | Never | Never | Never | Never | Never |
| Max upload size | Reported by server after Test | 5 GiB single PUT | Server-dependent | Server-dependent | Server-dependent |
| Folders | Archive (zip/tar.zst) | Archive | Archive | Archive | Archive |

The UI shows the same facts in plainer words (R1-18): "Access token", "Encrypted connection: Yes with
https, no with http", "Share link: Made by the server / Needs a public address", "Expiry set in grab",
"Largest upload: Shown after Test connection / 5 GB per file / Set by the server", "Folders: One archive
(ZIP or tar.zst)".

Strip on the Upload page (HTTP): Share link, Server-side retention, Max file size ("Not known yet — run
Test connection" / "Up to 512 MB, reported by server"), Folder upload, Encryption. Icon + word, never color
alone.

---

## 5. Keyboard, accessibility, visual system

### 5.1 Snip keyboard map (S1)

| Key | Effect |
|---|---|
| Enter / Return / keypad Enter | selected: confirm; display: `confirmFull()`; error: Retry; successCopyFailed: Copy; initial: hint "Select an area first" |
| Esc | dragging: abort drag; uploading: abort (`cancel()`); help: close help; otherwise `cancel()` (close) |
| Arrow | initial: create centered 50% rect. selected: move 1 physical px (focused handle: move that edge/corner) |
| Shift+Arrow | move/resize by 10 physical px |
| Ctrl+Arrow / Ctrl+Shift+Arrow | resize from bottom-right by 1 / 10 px (Right/Down grow, Left/Up shrink) |
| Tab / Shift+Tab | selection body → handles NW, N, NE, E, SE, S, SW, W → toolbar (Region, Display, Window(disabled, focusable), Upload, Discard, Keyboard help) → body. In the error state: Retry → Adjust selection → Discard only |
| D or Ctrl+A | Display mode (still needs Enter) |
| R | Region mode |
| W | Window mode: disabled, show and announce reason |
| M | toggle magnifier |
| Ctrl+C | success states: copy `resultUrl` |
| F1 or ? | toggle help overlay |
| Right-click | clear selection; with none: `cancel()` |
| Space | activate focused toolbar button only (never confirms from the frame) |

Alt is not used (KWin window move). Keys are not rebindable in v0.1.

### 5.2 Settings keyboard map (S2)

| Key | Effect |
|---|---|
| Tab / Shift+Tab | sidebar (single stop) → page content top-to-bottom → footer Test, Revert, Save |
| Up/Down (sidebar) | change page |
| Ctrl+1..4 | Upload, Files & archives, Capture, Shortcut |
| Ctrl+S | Save (if valid and dirty) |
| Ctrl+Enter or F5 | Test connection |
| Enter in a text field | nothing submitted (never saves or tests silently) |
| Enter / Space on a button | activate |
| Arrows | radio groups, chips, spin box (PageUp/PageDown ±10 days) |
| Esc, Ctrl+W | close (with unsaved-changes guard); in dialogs = Cancel |
| Alt+mnemonic | field labels (`&Server URL`, `&Access token`, `&Retention`) |

### 5.3 Accessibility baseline
1. Every flow completes with keyboard only; no traps; modal dialogs trap and restore focus.
2. Every focusable control has a non-empty `Accessible.name` equal to its visible label; helper text and
   current error in `Accessible.description`; icon-only buttons also get a tooltip.
3. Status changes (testing, success, error, uploading, link copied, copy failed, disabled-mode reasons)
   are announced without stealing focus: `Accessible.announce()` (Qt 6.8), plus a visible
   status text element with StaticText/AlertMessage role.
4. Snip: window name "grab screenshot selection"; on open "Screenshot captured. Drag or press an arrow key
   to select, D for full display, Escape to cancel."; selection changes debounced ≥ 500 ms (max 1/s).
5. Handles: focusable, named ("Top-left corner handle"), hit area ≥ 24x24 logical (drawn ~10 px).
   Settings hit targets ≥ 32x32.
6. Contrast: text ≥ 4.5:1, non-text UI ≥ 3:1, disabled legible (≥ 2:1) with a text reason. Snip chrome is
   two-tone (white + black) so it holds over any image; text on opaque pills.
7. Never color alone: states use icon + word.
8. 200% system font: no clipping; pages scroll; footer always visible.
9. Reduced motion (P4 or `prefers-reduced-motion` in the prototype): all durations 0, no indeterminate
   animation (static "Working…").
10. Initial focus: S1 overlay item; S2 Server URL when empty, else the first page control.
11. All strings via `qsTr()`; no text in images; URLs and numbers not locale-reformatted.

### 5.4 Visual tokens
Style: `import QtQuick.Controls.Basic` explicitly in every file; components `GButton`, `GTextField`,
`GSpinBox`, `GRadio`, `GChip`, `GCard`, `GBanner`, `GSidebar`, `GFocusRing` read from a `Theme.qml`
singleton. Theme derives roles from `palette`/`SystemPalette`; the hex values below are the **fallbacks**
used by the prototype and fixtures, and the light/dark scheme follows `Qt.styleHints.colorScheme`
(prototype: `prefers-color-scheme`) at runtime.

Typography (base `b` = system font pixel size, 13-14 px; never hardcode a family; mono = system fixed font):

| Token | Size | Weight | Line height | Use |
|---|---|---|---|---|
| caption | b×0.86 (min 11) | 400 | 1.35 | helper text, hints |
| body | b | 400 | 1.4 | default |
| bodyStrong | b | 600 | 1.4 | labels, buttons |
| title | b×1.25 | 600 | 1.3 | page/section headings |
| heading | b×1.5 | 600 | 1.25 | window headline |
| mono | b×0.93 | 400 | 1.35 | URL, token, readout, command (tabular figures) |

Spacing (4 px grid): `s1 4, s2 8, s3 12, s4 16, s5 24, s6 32`. Window padding 24, form rows 12, label to
field 4, sections 24. Radius: controls 6, cards/windows 10, snip handles 2, round icon buttons 50%.

Color roles:

| Role | Source | Light fallback | Dark fallback |
|---|---|---|---|
| bg | palette.window | #F6F7F9 | #1B1D21 |
| surface | palette.base | #FFFFFF | #24272C |
| surfaceAlt | mix(bg, text, 4-6%) | #EDEFF2 | #2C3036 |
| text | palette.windowText | #1A1C1F | #E8EAED |
| textMuted | derived, ≥ 4.5:1 | #5A6068 | #A3A9B1 |
| border (decorative) | derived | #D5D9DE | #3A3F46 |
| borderStrong (inputs, ≥ 3:1) | derived | #8A9099 | #737A85 |
| accent | palette.highlight | #2563D9 | #6EA1FF |
| onAccent | palette.highlightedText | #FFFFFF | #0B1A33 |
| success | fixed | #1E7B3A | #5BC47B |
| danger | fixed | #B3261E | #FF8A80 |
| warning | fixed | #8A5A00 | #FFC857 |
| scrim (snip outside selection) | fixed | rgba(0,0,0,.45) | rgba(0,0,0,.55) |
| snipPill | fixed | rgba(0,0,0,.80) + #FFFFFF text | same |

Focus ring: 2 px, `accent` (or `text` if accent < 3:1 against neighbor), 2 px gap, radius = control radius
+ 2; shown on keyboard focus (`visualFocus`), not on mouse press; text inputs always show it when focused.
Snip variant: double stroke (white inner, black outer). High contrast: 3 px, no translucency.

Motion: 120 ms hover/press, 180 ms state/opacity, 240 ms content swap; easing OutCubic; only opacity and
4-8 px translate. The selection never animates. Reduced motion: all 0 ms.

Icons: own SVG/Shape set in `client/qml/icons/` (check, warning, error, copy, open, settings, close, retry,
folder, archive, eye, eye-off, info, region, monitor, window); no theme icon names for meaning; no
external CDNs or proprietary assets.

---

## 6. Acceptance criteria

### SNIP
- **SNIP-01** [P][Q] In initial state a single click (no drag) creates no selection and calls neither `confirm` nor `confirmFull`.
- **SNIP-02** [P][Q] Enter in initial state calls nothing and shows + announces "Select an area first".
- **SNIP-03** [Q] A drag smaller than 4x4 physical px returns to initial on release.
- **SNIP-04** [Q] With default properties, releasing a drag and double-clicking inside a selection never call `confirm`. With `doubleClickConfirms: true` a double-click inside calls it exactly once, outside never; with `confirmOnRelease: true` a release ≥ minimum calls it once.
- **SNIP-05** [Q] Enter pressed twice within 100 ms, or Enter plus Upload click, results in exactly one confirm call.
- **SNIP-06** [Q] Key events in the first 150 ms after the first frame and auto-repeat Enter events never confirm.
- **SNIP-07** [P][Q] Esc while dragging discards the drag and keeps the window open; Esc in initial or selected calls `cancel()` exactly once.
- **SNIP-08** [Q] Right-click with a selection clears it; right-click without one calls `cancel()`.
- **SNIP-09** [Q] Arrow moves `selPx` by 1, Shift+Arrow by 10, size unchanged; at the frame edge the rect clamps without shrinking.
- **SNIP-10** [Q] Ctrl+Arrow resizes by 1 px from bottom-right; dragging the SE handle past the NW corner flips the rect with positive width/height.
- **SNIP-11** [P][Q] Tab cycles body, 8 handles, toolbar in the documented order with a visible focus ring each step.
- **SNIP-12** [P][Q] Region, Display and Window controls are all visible. With `capabilities.activeWindow`, `windowPick` and `coveredWindows` false, Window is disabled, `W` leaves the mode unchanged, and the reason is visible text and in `Accessible.description`. If `capabilities` is absent, only Region is enabled; Display is enabled only when `capabilities.fullDisplay` is true and `confirmFull` exists.
- **SNIP-13** [Q] `D` selects the full frame without calling anything; the following Enter calls `confirmFull()` exactly once and `confirm` zero times.
- **SNIP-14** [P][Q] While `busy`: handles hidden, selection edits and Enter ignored, progress shown (determinate when `progress >= 0`, indeterminate at -1), Upload disabled, Stop upload visible.
- **SNIP-15** [Q] Esc while `busy` calls `cancel()` exactly once and never closes the window from QML; when the fixture returns to idle the selection is unchanged and Enter calls `confirm` with identical arguments; a second Esc (idle) calls `cancel()` again to dismiss.
- **SNIP-16** [P][Q] On `statusKind == "error"`: handles restored, `controller.status` shown verbatim with icon, the generic headline "Upload failed" and generic help (no error classification), Retry focused; Enter/Retry repeats the previous call (`confirm` with identical args or `confirmFull`).
- **SNIP-17** [Q] After an error the user may edit the selection; Enter then confirms the edited rect.
- **SNIP-18** [P][Q] On success with `copied == true`: "Link copied" and `resultUrl` shown and announced. With `copied == false`: "Copy failed — copy manually", selectable URL, a Copy again button that calls `retryCopy()` once (when present), and Ctrl+C puts exactly `resultUrl` on the clipboard.
- **SNIP-19** [Q] QML never closes S1 by itself on success; with `copied == true` closing is left to core; with `copied == false` the window stays until the user presses Esc/Close, which calls `cancel()` once.
- **SNIP-20** [Q][P] Over pure white and pure black frames, border/handles reach ≥ 3:1 and readout/pill text ≥ 4.5:1 against adjacent pixels.
- **SNIP-21** [Q] Letterbox areas are not selectable; presses there clamp to the image edge.
- **SNIP-22** [M] First frame painted within 100 ms of `show()` on reference hardware; no animation delays input.
- **SNIP-23** [P][Q] F1/? toggles a help overlay listing the keys in 5.1; Esc closes it without cancelling the snip.

### DPI
- **DPI-01** [Q] Frame 2560x1440 at dpr 1.25 (window 2048x1152): drag logical (100,100)→(900,500) gives `selPx = (125,125,1000,500)` and readout `1000 × 500`.
- **DPI-02** [Q] Frame 3840x2160 at dpr 1.5: three Right presses on a selection at x=300 give `selPx.x = 303`; the drawn left edge moves 2.0 logical px (±0.01).
- **DPI-03** [Q][C] For dpr in {1, 1.25, 1.5, 1.75, 2, 3}, 10 000 random rects: applying core's `round(v · imageWidth / dispW)` to the `confirm` args returns `selPx` exactly (SelectionMath.js property test).
- **DPI-04** [Q] Frame 1920x1080 in a 1600x1000 window: `D = 1600x900`, `o = (0,50)`; a press at logical y=20 maps to physical y=0.
- **DPI-05** [Q] For 1 000 random drags ending outside the window, `0 ≤ x0 < x1 ≤ imageWidth` and `0 ≤ y0 < y1 ≤ imageHeight`.
- **DPI-06** [Q] The readout always shows physical px; `confirmFull` readout equals `imageWidth × imageHeight`.
- **DPI-07** [M] At dpr 1.25 the frame renders 1:1 (pixel compare with scrim disabled: 0 differing pixels) and an uploaded selection has exactly the readout dimensions.
- **DPI-08** [M] On a 100% + 150% two-monitor setup, a snip on each monitor (one at a time) uploads images whose size equals the readout, and a Display snip uploads exactly the captured per-display frame (`imageWidth` x `imageHeight`). This is NOT guaranteed to be the panel's native resolution: the portal may deliver a composite or resampled frame at its own scale on mixed-DPI setups, and grab preserves the frame's pixels as delivered. The overlay opens on the active output (KWin `activeOutputName` when available, since a new Wayland client sees the cursor at (0,0)).

### SET
- **SET-01** [P][Q] With empty `serverUrl` and `token` on open: Upload page, focus in Server URL, setup banner, Test and Save disabled.
- **SET-02** [P][Q] Sidebar shows Upload, Files & archives, Capture, Shortcut; Up/Down and Ctrl+1..4 switch pages; footer stays visible on all pages.
- **SET-03** [P][Q] `host.lan` without scheme becomes `https://host.lan` on blur with a visible "Added https://" note.
- **SET-04** [P][Q] URLs with userinfo, query or fragment show an inline error (icon + text, in `Accessible.description`) and disable Test and Save.
- **SET-05** [P][Q] `http://` to a non-local host shows a persistent warning and still allows Test and Save; `http://192.168.1.5` and `http://localhost` show no warning.
- **SET-06** [P][Q] Token is masked by default; Show/Hide toggles it; it re-masks when the window closes; its value never appears in any `Accessible.name`/`description` or QML-generated text; Paste trims whitespace and reports only the length.
- **SET-07** [P][Q] Typing in fields does not write controller properties; Test writes all four draft values then calls `testConnection()` once; Save writes them then calls `save()` once.
- **SET-08** [P][Q] Retention 0 displays "Server default"; the sentence matches the value; with `serverInfo.maxRetentionDays` known, larger values clamp with "Server allows at most N days" and chips above it are disabled; without it the max is 106751 and a hint mentions the usual 90-day server limit.
- **SET-09** [P][Q] Visible text states that grab never deletes files on the server.
- **SET-10** [P][Q] ZIP is selected by default; choosing tar.zst marks the draft dirty, shows the trade-off note and preview `my-folder.tar.zst`; the value written is exactly `"zip"` or `"tar.zst"`.
- **SET-11** [P][Q] While `busy` (connection test): Test shows "Testing…", Save and Test disabled, fields editable. Save is synchronous and has no busy state.
- **SET-12** [P][Q] Test success shows a result card with only the serverInfo keys present; changing URL or token afterwards marks it "Settings changed since last test" and the server limits stop applying until the next test.
- **SET-13** [P][Q] `statusKind == "error"` shows an alert card with icon, headline ("Connection test failed" or "Couldn't save settings") and `status` verbatim; the draft is preserved; focus is not moved. The generic help (3.2) is shown, including the OS trust store hint; no field is highlighted and no text depends on classifying the error.
- **SET-14** [P][Q] Dirty state shows "Unsaved changes" and a sidebar dot; Revert is enabled only when dirty and restores the baseline.
- **SET-15** [P][Q] Closing while dirty (X, Esc, Ctrl+W) shows Save/Discard/Cancel; Cancel restores focus; Discard closes without writing properties; Save behaves like the footer Save and closes only on success.
- **SET-16** [P][Q] Save is allowed without a passing test and then reports "Saved, not verified" with a Test now action.
- **SET-17** [P][Q] HTTP capability strip shows Share link, Server-side retention, Max file size, Folder upload, Encryption; max size reads "Not known yet — run Test connection" before a test and "reported by server" after.
- **SET-18** [P][Q] S3, FTP, FTPS, SFTP are visible, disabled, labelled "Coming later", focusable, announced as unavailable, open no form; the capability matrix is reachable.
- **SET-19** [P][Q] Shortcut page shows `shortcutCommand` read-only; Copy puts exactly that string on the clipboard and announces "Copied".
- **SET-20** [Q] "Open System Settings" is not shown in v0.1 (P7 not shipped); QML shows it only if `controller.canOpenShortcutSettings === true`, and the written steps always remain.
- **SET-21** [P] No text claims the shortcut is set, active or detected.
- **SET-22** [P][Q] Capture page states the explicit-confirm rule and available modes; its preference rows are disabled with "Coming later".
- **SET-23** [P] No upload history or recent-links UI exists anywhere.
- **SET-24** [P][Q] Ctrl+S saves (valid and dirty), Ctrl+Enter/F5 tests, Enter in a text field submits nothing.

### FLOW
- **FLOW-01** [P][Q] Keyboard-only snip (F2) from open to success state needs no pointer; focus ring visible at every step.
- **FLOW-02** [Q] Across a scripted session, `confirm`/`confirmFull` are called exactly once per Enter or Upload activation and zero times for Esc, clicks, releases and double-clicks with defaults.
- **FLOW-03** [P][Q] Cancel before confirm calls `cancel()` once and never confirm.
- **FLOW-04** [P][Q] Error then Retry then success (fixture) ends in success with both confirm calls having identical arguments.
- **FLOW-05** [P][Q] Upload, abort with Esc, then Enter: two confirm calls with identical arguments, one `cancel()`, window never closed by QML.
- **FLOW-06** [P][Q] Settings: first-time setup F8 completes keyboard-only; reopening with the fixture's saved values shows them as the clean baseline.
- **FLOW-07** [C] `grab upload` prints only URLs on stdout on success, errors/progress on stderr, never the token.
- **FLOW-08** [C] A directory uploads as `<name>.zip` by default and `<name>.tar.zst` when `archiveFormat` is tar.zst.
- **FLOW-09** [M] After changing the archive format in Settings and saving, the next Dolphin directory upload uses it and the URL is on stdout/clipboard.
- **FLOW-10** [M] On KDE Plasma Wayland, after `grab snip` exits, pasting yields the URL (Klipper); if not, `copied` is false and the UI says so.
- **FLOW-11** [M] A Dolphin/CLI upload shows an OS notification with the URL (or failure text) and no grab window.
- **FLOW-12** [M] A self-signed HTTPS server fails Test with core's certificate text; after its CA is added to the OS trust store, Test succeeds. No bypass control exists.

### A11Y
- **A11Y-01** [P][Q] All stories in section 7 complete with Tab/Shift+Tab/Arrows/Enter/Space/Esc only; no traps.
- **A11Y-02** [P][Q] Every control with a focus policy has a non-empty `Accessible.name` (tree walk); icon-only buttons have tooltips.
- **A11Y-03** [Q] Tab order equals visual order in S2 and S1 toolbar (asserted by repeated Tab).
- **A11Y-04** [P][Q] Focus ring visible on keyboard focus for every focusable control, ≥ 3:1 in light and dark, not on mouse press.
- **A11Y-05** [Q][M] Uploading, success, copy failed, errors, test results and disabled-mode reasons are announced; Orca reads error text when it appears.
- **A11Y-06** [Q] Snip selection changes update the accessible text "Selection W by H pixels at X, Y" at most once per second.
- **A11Y-07** [C][Q] All token pairs in 5.4 pass contrast (≥ 4.5:1 text, ≥ 3:1 UI) in both schemes.
- **A11Y-08** [P][Q] At 200% text size no clipped or overlapping text; Settings scrolls; footer visible.
- **A11Y-09** [P] No state is conveyed by color alone.
- **A11Y-10** [P][Q] Reduced motion: no animation with duration > 0, no moving indeterminate indicators.
- **A11Y-11** [Q] Server URL, token, retention and archive format expose helper text in `Accessible.description`.
- **A11Y-12** [Q] Snip handles have ≥ 24x24 logical hit areas; Settings controls ≥ 32x32.
- **A11Y-13** [M] Orca on KDE Wayland reads Settings fields in order with role and value.

### PLAT
- **PLAT-01** [M] First `grab snip` on KDE Wayland shows the portal consent once; if denied, a real error is reported and nothing is retried silently.
- **PLAT-02** [M] Whether consent persists across runs is recorded in the test report.
- **PLAT-03** [M] A KDE custom shortcut running `grab snip` opens S1.
- **PLAT-04** [M] Dolphin service menu appears for files and directories and handles names with spaces, quotes and non-ASCII.
- **PLAT-05** [M][C] Switching light/dark at runtime updates S1/S2 without restart.
- **PLAT-06** [C] No QtWidgets or KF6 libraries linked (`ldd`); startup/RSS budgets as set by Codex.
- **PLAT-07** [Q][C] QML tests pass under `QT_QPA_PLATFORM=offscreen` on Linux, Windows and macOS CI.
- **PLAT-08** [Q] Every QML file imports `QtQuick.Controls.Basic`; `QT_QUICK_CONTROLS_STYLE=Material` does not change rendering.
- **PLAT-09** [P] The prototype makes no network requests outside localhost/file and logs no console errors.
- **PLAT-10** [M] Only S1 is frameless; S2 renders correctly with server-side (KWin) decorations.

---

## 7. Phase-3 UX test stories

Prototype requirements for testers: open `design/prototype/index.html` locally (no server needed, or
`python3 -m http.server`); a visible debug panel and `?scenario=` switch the mock controller
(`success`, `slow`, `uploadError`, `errorThenSuccess`, `authError`, `copyFailed`, `notConfigured`,
`capWindowOff`, `tlsError`; with `notConfigured` the snip overlay does not open and the notification text is shown instead); simulated OS notifications appear in a corner panel for CLI/Dolphin runs; a call log panel shows every controller call with arguments. Record per story: steps,
observations, screenshots, success/friction/a11y/discoverability findings, severity, suggested fix.
Run each in light and dark; US-1 and US-3 also at 200% zoom.

**US-1 Keyboard-driven snip** — Goal: upload a region without touching the mouse.
Steps: open Snip (scenario `success`); press an arrow key; move with Shift+Arrows; Tab to the SE handle and
enlarge with Arrows; read the readout; press Enter; wait for success.
Pass: no pointer used; focus ring visible at each step; readout updates in physical px; exactly one
`confirm` in the call log with snapped args; progress then "Link copied" + URL; announcements present in
the accessibility tree; Window mode visibly disabled with reason if tested with `W`.

**US-2 Cancel and retry after failure** — Goal: recover from a failed upload without reselecting.
Steps: scenario `errorThenSuccess`; drag a region; press Enter; observe error; press Enter (Retry);
observe success. Then scenario `slow`: select, Enter, press Esc during upload; confirm selection is kept;
press Enter; finally press Esc in idle to close.
Pass: error text visible and specific; selection unchanged after error and after abort; Retry is default
and keyboard reachable; call log shows identical confirm args on both attempts and one `cancel()` for the
abort; Esc in idle closes with no upload; no accidental upload from clicks.

**US-3 Set server and retention, configure shortcut** — Goal: from empty settings to a saved, tested profile
with a 7-day retention and the shortcut command copied.
Steps: open Settings (first run); enter `grab.home.lan:8443`, paste a token, reveal and hide it; Test
connection; set retention 7 (try 400 to see the clamp when the mock reports max 365); Save; go to
Shortcut; copy the command; follow the steps text.
Pass: https auto-prefix noticed; token masked by default; test success card shows reported limits;
clamp message understandable; never-deletes note seen; "Saved" announced; call log shows property writes
only on Test/Save followed by one `testConnection()`/`save()`; copied text equals `grab snip`; tester can
state how to bind Print without guessing; S3/FTP/SFTP understood as "coming later".

**US-4 Directory archive format and link retrieval** — Goal: choose tar.zst, upload a folder, get the link.
Steps: Settings → Files & archives; read ZIP vs tar.zst text; choose tar.zst; Save; open the prototype's
"Folder upload" panel (simulated terminal for `grab upload ~/my-folder` and a simulated OS
notification); run it; retrieve the link (stdout line or notification, Copy). Repeat with ZIP.
Pass: tester can explain the trade-off; preview name matches the choice; simulated output shows
`archiving my-folder (tar.zst)` and `my-folder.tar.zst`; URL obtainable by copy in under 10 s; with
`copyFailed` the notification/terminal make clear the link was not copied and where to copy it from.

**US-5 (supporting) Honest capabilities and accessibility sweep** — Goal: find misleading or unreachable UI.
Steps: Tab through every Settings page and S1 toolbar; inspect names in the accessibility tree; enable
reduced motion; check Window mode, disabled providers and Capture page rows.
Pass: every disabled item states why; nothing pretends to work; A11Y-02/04/10 hold.

---

## 8. Questions for Codex: answered (core-replies-round2.md, 2026-12-05)

- **Q-1** `save()` is synchronous and reports `statusKind` success/error with `status` text. `busy` only
  tracks the asynchronous connection test, so there is no saving spinner.
- **Q-2** Yes. Writes are staged until `save()`; the constructor reads persisted values (no env overrides).
- **Q-3** `serverInfo` is cleared when a test starts and stays empty on failure. It can become stale as
  the draft changes; QML keeps the draft-test association.
- **Q-4** Cancel during upload yields `statusKind == "idle"` with `status == "Upload canceled."`. The
  server's responses contain no token and core redacts the configured token in HTTP errors.
- **Q-5** Unconfigured `grab snip` prints the reason, shows a system notification ending in "Open grab
  settings to configure uploads." and exits before the portal capture. The overlay never shows.
- **Q-6** `grab settings` and a KDE launcher entry. Each command runs on demand; no single-instance daemon.
- **Q-7** The agreed contract stays, plus `retryCopy()`. The other proposals are not in v0.1; their
  controls stay hidden. Reduced motion and high contrast come from QML/platform hints where available.
- **Q-8** `copied == true` means the platform helper (wl-copy, xclip, clip.exe, pbcopy) succeeded; the
  Wayland helper keeps the content after grab exits.
- **Q-9** The server rejects values above its configured maximum (operator default: 90 days). The UI
  allows the server default or any positive integer, with no invented cutoff below 106751 days until a
  test reports the maximum, which is then authoritative.
- **Q-10** Generate a token with `openssl rand -hex 32`; set the same value as `GRAB_TOKEN` on the server
  and as the upload token in Settings.
