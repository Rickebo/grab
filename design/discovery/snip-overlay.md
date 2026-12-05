# Discovery: snip overlay (SnipWindow.qml)

Status: discovery draft, 2026-12-05. Owner: design. Inputs: brief.md, core.md, status.md (questions 1-5).
Scope: the built-in capture/selection overlay that `grab snip` shows after core has acquired a frozen frame.
Out of scope here: settings window, CLI/Dolphin flows, upload protocol details.

Terms: **logical px** = Qt Quick item units; **physical px** = pixels of the frozen image (and of the screen
at its native mode); **dpr** = `Screen.devicePixelRatio` of the window's screen (1, 1.25, 1.5, 2...).
**Frame** = the frozen image core hands to QML.

---

## 1. Capture modes and capabilities

### 1.1 Modes

| Mode | What the user selects | Source of pixels | v1 |
|---|---|---|---|
| Region (default) | Drag a rectangle on the frozen frame; resize via 8 handles; move by dragging inside | Crop of frozen frame | Yes |
| Full display | The whole screen this overlay is on | Crop of frozen frame (= whole per-screen frame) | Yes |
| Active window | The window that had focus when the shortcut fired | Crop of frozen frame at window rect, or native window capture | Capability-gated |
| Pick window | Hover highlights a window, click selects it (selection becomes its rect, still needs confirm) | Crop of frozen frame (visible part) | Capability-gated |
| Pick window, full content (covered) | As above, but uploads the full window contents even where covered by other windows | Native per-window capture by core | Later, capability-gated |

Mode choice: a compact mode switcher in the toolbar (Region / Window / Display), keyboard `R`, `W`, `D`.
The initial mode is a setting (`snip.defaultMode`: `region` | `lastUsed` | `display`, default `region`).
Active window is not a separate mode tab: in Window mode the active window is pre-highlighted, so `W` then
`Enter` uploads the active window. This keeps the switcher at three items.

Important ordering constraint for core: the active window must be recorded **before** the overlay is
shown (the overlay itself takes focus). Window geometry must be snapshotted at the same moment as the
frame, otherwise rects will not match the frozen image.

Covered windows: a frozen desktop frame only contains the visible part of a covered window. Uploading
the full content requires a separate native capture. Rule: in v1 window picking crops the frozen frame
(what you see is what you get). "Full content" is only offered when `capabilities.coveredWindows` is
true, is labelled "Includes hidden parts", and the UI states that the result comes from a separate
capture (it can differ from the frozen picture, e.g. a video frame has advanced). Prefer core
pre-capturing the windows at snapshot time where cheap, so the result matches the frozen moment.

### 1.2 What platforms can provide (to be verified by core; confidence noted)

| Platform / API | Full desktop | Per-screen | Window list + geometry | Active window | Covered window content | Consent |
|---|---|---|---|---|---|---|
| Any Wayland via `org.freedesktop.portal.Screenshot` | Yes (one PNG of whole desktop, non-interactive) | Only by cropping; core must know screen layout | No | No | No | Portal may prompt; KDE/GNOME behavior differs by version (unsure; verify) |
| Wayland via ScreenCast portal (PipeWire) | Monitor streams | Yes | No (user picks a window in the *portal's* dialog, not ours) | No | Yes for window streams on KWin and Mutter (believed; verify) | Portal dialog; restore token (portal v4+) can avoid repeat prompts |
| KDE/KWin `org.kde.KWin.ScreenShot2` D-Bus | CaptureWorkspace | CaptureScreen | Not directly; window info via KWin D-Bus/scripting (verify) | CaptureActiveWindow | CaptureWindow(uuid) renders the window itself, so covered content likely works (verify) | Restricted interface: the app's .desktop file must declare `X-KDE-DBUS-Restricted-Interfaces=org.kde.KWin.ScreenShot2` and KWin checks the executable. No prompt then. |
| GNOME Shell | Portal only (org.gnome.Shell.Screenshot is allowlisted since ~GNOME 41) | Crop | No | No | No (portal window stream picked in shell UI only) | Portal |
| Windows (Win32 + Windows.Graphics.Capture) | Yes (DXGI dup / GDI / WGC monitor) | Yes | EnumWindows + DWMWA_EXTENDED_FRAME_BOUNDS | GetForegroundWindow (before overlay) | Yes via WGC CreateForWindow or PrintWindow(PW_RENDERFULLCONTENT); not minimized windows | None; WGC may draw a yellow border on Win10 |
| macOS 12.3+/14+ ScreenCaptureKit | Yes | Yes (SCDisplay) | SCShareableContent windows with frames | Frontmost app/window via SCShareableContent ordering / NSWorkspace (verify) | Yes, SCContentFilter(desktopIndependentWindow:) | Screen Recording TCC permission; macOS 15 re-confirms periodically |

Consequences:
- KDE Plasma (first target) can likely deliver all modes if core uses KWin ScreenShot2 with the restricted
  interface declaration; if core only uses the portal, only Region and Display are available.
- GNOME and other portal-only compositors: Region and Display only. This is acceptable for v1.

### 1.3 Honest capability UI

- Unavailable modes stay **visible but disabled** in the switcher, with a tooltip/accessible description
  giving the reason from core (`capabilityReasons.windowPick`, e.g. "Your compositor does not let apps
  list windows. Region and full display are available."). Never pretend; never silently fall back.
- If a mode becomes unavailable at confirm time (window closed, capture failed), show the real error in
  the status area (failure state) and keep the selection; do not upload something else.
- `R`/`W`/`D` on a disabled mode: no mode change, the hint line shows the reason (and screen reader
  announces it).
- No hidden "magic" fallback from window to region: if the window list is empty, Window mode shows
  "No windows to pick on this screen".

---

## 2. Interaction states

State machine (QML-owned except `uploading`/`success`/`failure`, which derive from controller):

```
initial --drag start--> dragging --release (>= min)--> selected <--> adjusting
   ^  \--F/D, click window--------------------------->  |  ^          |
   |                                                    v  |          |
   +--right-click/clear-- selected --Enter/Upload--> confirmPending -> uploading -> success -> (close)
                                                                          \-> failure --Retry--> uploading
any non-busy state --Esc--> cancelled (close)
```

| State | Shown | Inputs |
|---|---|---|
| **initial** | Frozen frame dimmed ~40% black; centered hint pill "Drag to select · D full display · W window · Esc cancel" (fades out after first pointer move, re-appears after 3 s idle with no selection); crosshair cursor; magnifier + coordinate readout follows pointer; toolbar collapsed to mode switcher at top center | Press+drag starts selection; click (no drag) in Region mode = no-op; arrows = create default selection (centered, 50% of display) and enter selected; `D`/`Ctrl+A` = select display; `W`/`R` switch mode; `Enter` = no-op + hint "Select an area first"; Esc = cancel; right-click = cancel |
| **dragging** | Rect from anchor to pointer, undimmed inside; live readout `W × H` (physical px) near pointer; magnifier with crosshair at the moving corner | Move updates; Shift held = square; Release: if size >= min -> selected, else back to initial (treated as click); Esc = abort drag -> initial (selection discarded, overlay stays); right-click = abort drag |
| **selected** | Selection border (two-tone), 8 handles, readout `W × H` and `x, y` pill outside the rect, toolbar anchored to rect (Upload, Cancel, mode) | Drag inside = move; drag handle = resize; drag outside = start new selection; double-click inside = confirm (setting, default on); Enter = confirm; arrows = move; Esc = cancel overlay; right-click = clear selection -> initial; Tab cycles focus |
| **adjusting** (move/resize via pointer or keyboard) | As selected, readout updates live; focused handle enlarged with focus ring; magnifier at active edge/corner | Resizing past the opposite edge flips (handles swap); clamp to frame; release/key-up -> selected |
| **confirmPending** | Momentary (<1 frame) guard state: selection frozen, inputs ignored until controller sets busy or rejects | Prevents double submit (double Enter, Enter + double-click) |
| **uploading** (`busy`) | Selection kept, outside dimmed further; inline progress in toolbar ("Uploading 1.2 MB… 40%" or indeterminate spinner); handles hidden; Upload disabled | Esc = cancel upload if `canCancelUpload`, otherwise ignored with hint "Upload in progress"; no selection edits; pointer ignored |
| **success** | Toolbar shows "Link copied" + URL (elided middle), check icon; announced to screen reader | Auto-close after 1.5 s (setting); any key/click closes immediately; `Ctrl+C` re-copies; hovering/focus pauses auto-close |
| **failure** | Selection restored with handles; error banner with kind-specific text from core (auth, network, server 4xx/5xx, capture failure, clipboard failure) and detail; buttons Retry (default, Enter), Copy error, Cancel | Enter = retry same rect; editing selection is allowed and Enter then uploads the edited rect; Esc = cancel and close (the frame is discarded; warn in banner text "Closing discards this screenshot") |
| **cancelled** | Window closes immediately, nothing uploaded, nothing copied | Exit code non-zero per core; no announcement needed |

Clipboard note for core (Wayland): setting the clipboard usually requires a focused surface and the
data dies with the process unless a clipboard manager (Klipper on Plasma) takes it over. This is a reason
to keep the overlay open and focused until core reports success, then close. If copying failed, show
failure kind `clipboard` with the URL visible and selectable so it can still be copied manually.

---

## 3. Input model

### 3.1 Keyboard

| Key | Effect |
|---|---|
| Enter / Return / keypad Enter | Confirm selection (selected/adjusting); Retry (failure); close (success). No-op in initial. |
| Esc | dragging: abort drag. uploading: cancel if supported. Otherwise: cancel overlay. |
| Arrow | Move selection 1 physical px (focused handle: move that edge/corner 1 px) |
| Shift+Arrow | Move/resize by 10 physical px |
| Ctrl+Arrow | Resize from bottom-right (Right/Down grow, Left/Up shrink) by 1 px; Ctrl+Shift by 10 px |
| Tab / Shift+Tab | Cycle focus: selection body → handles (NW, N, NE, E, SE, S, SW, W) → toolbar (mode, Upload, Cancel) → back |
| D or Ctrl+A | Select full display (selected state; still requires Enter) |
| R / W | Switch to Region / Window mode (disabled modes: hint only) |
| Space (Window mode) | Select highlighted window; Up/Down or Tab cycles windows in z-order |
| M | Toggle magnifier |
| Ctrl+C (success) | Copy URL again |
| F1 or ? | Toggle shortcut help overlay |

Alt is avoided as a modifier (KWin uses Alt/Meta+drag for window moves). Keys are rebindable later, not v1.
Keyboard-only users can complete a snip without a pointer: `arrows` (default rect) → adjust → Enter.

### 3.2 Pointer

- Press + drag >= 4 logical px (`dragThreshold`, use `Qt.styleHints.startDragDistance` when larger) starts a
  selection. Below threshold on release = click.
- Single click: Region mode no-op; Window mode selects the window under the cursor (selected state).
  **A single click never uploads.**
- Double-click inside an existing selection confirms (setting `snip.doubleClickConfirms`, default true). A
  double-click on an empty frame does nothing (prevents press-press from initial uploading).
- Right-click: clear selection if any, otherwise cancel.
- Middle click: ignored.
- Wheel over magnifier: change zoom 4×/8×/16× (later).
- Touch/pen: treated as pointer; handles have 24×24 logical minimum hit targets (WCAG 2.5.8) though drawn ~8 px.

### 3.3 Accidental-upload safeguards

1. Uploads only via Enter, Upload button, or double-click inside an existing selection.
2. Minimum selection 4×4 physical px (`minSelection`); smaller releases are discarded as clicks.
3. Optional "Upload on release" (`snip.confirmOnRelease`, ShareX-style) is **off** by default and, when on,
   still requires the min size.
4. Key events whose press happened before the window was shown (e.g. the Print key's release, or an Enter
   auto-repeat) are ignored: accept input only after the first frame is visible plus 150 ms, and ignore
   auto-repeat Enter.
5. `confirmPending` guard swallows repeated confirms until busy flips.

---

## 4. Geometry, DPI and scaling

### 4.1 Model

- One SnipWindow per screen (proposed; answer to status Q4 pending). Each window receives the frame of
  *its* screen only. Cross-screen selections: not in v1. Starting a drag on another screen clears the
  selection on the previous one (core relays via a shared session object or QML ignores; see §7).
- The selection's source of truth is an **integer rect in frame physical pixels** (`selPx`). Logical
  rects for drawing are derived from it. This prevents rounding drift during nudging and makes the
  readout equal to what is uploaded.
- Display mapping: `s = min(W_l / imageWidth, H_l / imageHeight)` (fit, aspect kept), displayed size
  `D = (imageWidth·s, imageHeight·s)`, offset `o = ((W_l − D_w)/2, (H_l − D_h)/2)`. Areas outside the
  image (letterbox) are a neutral dark fill and are not selectable; pointer positions are clamped to the
  image rect.
- Normal case: frame matches the screen, `imageWidth = W_l · dpr`, so `s = 1/dpr` and `o = 0`. Then one
  physical px = `1/dpr` logical px and the image must be rendered 1:1 with device pixels
  (`smooth: false`, `mipmap: false`, `sourceSize` = frame size, position on whole device pixels).

### 4.2 Conversions and rounding

- Pointer → physical: `px = clamp(round((p_l − o) / s), 0, imageWidth)` (same for y). Edges, not
  sizes, are rounded; width = `x1 − x0` so edges never drift by more than 0.5 physical px from the pointer.
- Physical → logical (drawing/contract): `l = o + px · s` (float, not rounded).
- Display mode: `selPx = (0, 0, imageWidth, imageHeight)`.
- Window mode: core supplies window rects in frame physical px; QML intersects with the frame bounds.
- `confirm(x, y, w, h, dispW, dispH)` per core.md receives `(selPx · s)` relative to the image origin
  (offset removed) and `D`. Core converts back with `round(v · imageWidth / dispW)`; given the above
  this yields exactly `selPx`. Proposal (§7): add `confirmPixels(x, y, w, h)` with integers to remove
  any float ambiguity.
- Clamping: `0 <= x0 < x1 <= imageWidth`, same for y; moving a selection clamps the whole rect (keeps its
  size) at the frame edge; resizing clamps the moving edge only.

### 4.3 What is displayed

- Readout shows physical pixels: `1280 × 720` (U+00D7, thin spaces), plus `x, y` of the top-left in
  physical px relative to the screen. When `dpr ≠ 1` a secondary muted line shows logical size
  (`1024 × 576 @ 125%`) — hidden by default, shown in the help overlay/hover (open question).
- Magnifier: 8× zoom of a 15×15 physical px neighborhood, nearest-neighbor, center pixel outlined,
  shows `x, y` and the pixel hex color (hex copy is later).

### 4.4 Acceptance criteria (numeric)

- **DPI-01** Given a 2560×1440 screen at dpr 1.25 (W_l 2048×1152), When the user drags from logical
  (100,100) to (900,500), Then `selPx = (125,125,1000,500)` and the readout shows `1000 × 500`.
- **DPI-02** Given dpr 1.5 (3840×2160, W_l 2560×1440), When the user presses Right 3 times on a selection
  at x=300, Then `selPx.x = 303` and the drawn left edge moves by 2.0 logical px total (±0.01).
- **DPI-03** For any dpr in {1, 1.25, 1.5, 1.75, 2} and any selection, `confirm()` args mapped back by
  core's formula equal `selPx` exactly (property test over 10 000 random rects).
- **DPI-04** Given a frame 1920×1080 in a window 1600×1000 logical (letterbox case), Then `D = 1600×900`,
  `o = (0, 50)`, and a press at y=20 logical clamps to physical y=0.
- **DPI-05** Uploaded image dimensions equal the readout for every mode (end-to-end fixture test).
- **DPI-06** At dpr 1.25 the rendered frame is pixel-identical to the source (screenshot of the overlay
  with dim disabled vs frame: 0 differing pixels) — verify feasibility in CI with offscreen rendering.
- **DPI-07** Two screens, dpr 1.0 and 1.5: each overlay readout reports its own screen's physical pixels;
  a full-display selection on the 1.5 screen uploads exactly its native resolution.
- **DPI-08** Selections never exceed the frame: for 1 000 random drags ending outside the window,
  `0 <= x0 < x1 <= imageWidth` holds.

---

## 5. Accessibility

- **Contrast over any image**: selection border is two-tone (1 logical px white inside 1 px black, or
  dashed white/black); handles white fill + 1 px black outline; text on solid pills (#000 at 80% with
  white text, ≥ 7:1 regardless of background). Outside-selection dim 40–55% black. Never rely on a single
  accent color.
- **Focus feedback**: focused handle grows from 8 to 12 px and gets a 2 px focus ring (accent + black
  outline); toolbar buttons use the shared theme focus ring; the selection body shows a focus ring when
  it holds focus. Focus is always visible after any keyboard input.
- **Screen readers** (Orca, Narrator, VoiceOver): window `Accessible.name` "grab screenshot selection".
  Announce (Qt 6.8+ `Accessible.announce()`; earlier Qt: a live-region status Text with
  `Accessible.role: Accessible.StaticText` updated on changes — verify AT pickup):
  - on open: "Screenshot captured. Drag or press arrow keys to select, D for full display, Escape to cancel."
  - on selection change, debounced 500 ms: "Selection 1000 by 500 pixels at 125, 125."
  - mode changes, disabled-mode reasons, uploading, success ("Link copied"), errors (full text).
- Handles: `Accessible.role: Accessible.Slider`-like or Button with names "Top-left corner handle" etc.;
  toolbar buttons have names and shortcuts in `Accessible.description`.
- **Reduced motion**: no marching ants, no animated dim transitions, no auto-scrolling; hint/toast
  fades become instant when `reduceMotion` is true. Core supplies it (KDE `AnimationDurationFactor` 0,
  Windows `SPI_GETCLIENTAREAANIMATION`, macOS `accessibilityDisplayShouldReduceMotion`).
- **High contrast**: when the platform reports high contrast (Qt 6.10 style hints contrast preference;
  verify availability), dim goes to 65% and borders to 2 px.
- Auto-close on success pauses while the toast has focus or hover, and can be disabled (WCAG 2.2.1).
- Text scales with system font settings; pills reflow; minimum 12 pt equivalent.

---

## 6. User flows and acceptance criteria

### 6.1 Flows

**F1 Region by mouse (primary)**
1. User presses Print (KDE shortcut runs `grab snip`).
2. Core captures (portal/KWin), first time possibly showing a consent prompt.
3. Overlay appears on each screen with the frozen frame, dimmed, hint pill visible.
4. User drags a rectangle; readout shows physical size.
5. User adjusts with handles; magnifier helps at edges.
6. User presses Enter (or clicks Upload / double-clicks inside).
7. Toolbar shows uploading progress; on success shows "Link copied" + URL; overlay closes after 1.5 s.

**F2 Keyboard-only region**
1. Shortcut → overlay. 2. Press Right → default centered 50% rect appears, focused. 3. Shift+Arrows move,
Ctrl+Arrows resize; Tab to a handle and arrow it. 4. Enter → upload → success announcement → close.

**F3 Full display**: Shortcut → `D` → border around whole screen, readout `2560 × 1440` → Enter.

**F4 Active window (capability present)**: Shortcut → `W` → active window pre-highlighted with its title
in the readout → Enter.

**F5 Pick a covered window (capability present, later)**: `W` → hover/Tab through windows (z-order) →
enable "Includes hidden parts" → Space selects → Enter → core captures window natively → upload.

**F6 Capability missing (GNOME/portal-only)**: `W` → nothing switches; hint reads the core reason; Window
button visibly disabled with the reason in its tooltip.

**F7 Failure and retry**: Enter → uploading → error "Server rejected token (401). Check Settings → Token."
→ selection still present → user presses Enter (Retry) → success. Alternative: Esc closes and discards.

**F8 Cancel**: at any non-busy point Esc or right-click (no selection) closes; nothing uploaded or copied.

### 6.2 Acceptance criteria

- **SNIP-01** Given the overlay just opened, When the user single-clicks anywhere in Region mode, Then no
  selection is created and `controller.confirm` is not called.
- **SNIP-02** Given initial state, When the user presses Enter, Then nothing is uploaded and the hint
  "Select an area first" is shown and announced.
- **SNIP-03** Given a drag of 2×2 logical px at dpr 1, When released, Then state returns to initial.
- **SNIP-04** Given a selection, When the user double-clicks inside it (setting default), Then confirm is
  called exactly once; When double-clicking outside, Then confirm is not called.
- **SNIP-05** Given a selection, When Enter is pressed twice within 100 ms, Then confirm is called once.
- **SNIP-06** Given the window is shown while Enter is held from a previous app, Then auto-repeat Enter
  events do not confirm.
- **SNIP-07** Given dragging, When Esc is pressed, Then the drag is discarded and the overlay stays open
  in initial state; Given initial or selected, When Esc is pressed, Then `cancel()` is called once.
- **SNIP-08** Given a selection, When right-click, Then selection clears; When right-click again, Then
  `cancel()` is called.
- **SNIP-09** Given a selection, When Shift+Right is pressed, Then `selPx.x` increases by 10 and width is
  unchanged; at the right frame edge it clamps without shrinking.
- **SNIP-10** Given a selection, When the SE handle is dragged past the NW corner, Then the rect flips and
  width/height remain positive.
- **SNIP-11** Given any state, When Tab is pressed repeatedly, Then focus visits body, 8 handles, toolbar
  items in order, with a visible focus ring each time.
- **SNIP-12** Given `capabilities.windowPick == false`, Then the Window mode control is disabled, `W`
  leaves the mode unchanged, and the reason text is visible and exposed via `Accessible.description`.
- **SNIP-13** Given `D` is pressed, Then the selection equals the full frame and confirm is not called
  until Enter.
- **SNIP-14** Given confirm was called, While `busy` is true, Then handles are hidden, selection edits
  and Enter are ignored, and the progress indicator is visible.
- **SNIP-15** Given an upload failed (`statusKind == "error"`), Then the selection is restored, the
  error text equals `controller.status`, and Enter calls confirm again with the same rect.
- **SNIP-16** Given success, Then "Link copied" and the URL are shown and announced, and the window
  closes after `successCloseMs` unless hovered/focused; any key closes immediately.
- **SNIP-17** Given the overlay over a pure white and a pure black frame, Then selection border, handles
  and readout each meet ≥ 3:1 (graphics) / ≥ 4.5:1 (text) contrast against adjacent pixels.
- **SNIP-18** Given `reduceMotion == true`, Then no property animation with duration > 0 runs.
- **SNIP-19** Given the window opens, Then first paint of the frame happens within 100 ms of `show()` on
  reference hardware (frame decoded by core before show), and no animation delays input.
- **SNIP-20** Given two screens, When a selection is started on screen B while A has one, Then A's
  selection clears and only B can confirm.
- **SNIP-21** Given `snip.confirmOnRelease == true`, When a drag ≥ min size is released, Then confirm is
  called once; with a sub-minimum drag it is not.

---

## 7. Contract gaps vs core.md (proposed QML-facing API)

Keep core.md's existing members; add the following on the snip controller (all NOTIFY-able):

```
// frame
readonly property url    imageUrl          // existing; per-screen frame
readonly property int    imageWidth        // existing; MUST be physical px of the frame
readonly property int    imageHeight
readonly property real   imageDevicePixelRatio  // frame px per logical px of the screen it came from

// status
readonly property bool   busy              // existing
readonly property string status            // existing, human-readable
readonly property string statusKind        // "idle"|"uploading"|"success"|"error"
readonly property string errorKind         // "" | "auth"|"network"|"server"|"capture"|"clipboard"|"cancelled"|"other"
readonly property real   progress          // 0..1, or -1 = indeterminate
readonly property url    resultUrl         // set on success
readonly property bool   clipboardCopied   // false => show URL for manual copy
readonly property bool   canCancelUpload

// capabilities (honest UI)
readonly property var capabilities  // { region:true, fullDisplay:true, activeWindow:bool,
                                    //   windowPick:bool, coveredWindows:bool }
readonly property var capabilityReasons // { windowPick:"...", coveredWindows:"...", activeWindow:"..." }
readonly property var windows       // [{ id:string, title:string, appId:string, x,y,width,height:int
                                    //    (frame physical px), zOrder:int, active:bool, occluded:bool }]

// settings snapshot (read at open)
readonly property var snipSettings  // { defaultMode, lastMode, lastRect:{x,y,w,h}|null,
                                    //   doubleClickConfirms, confirmOnRelease, showMagnifier,
                                    //   successCloseMs }
readonly property bool reduceMotion
readonly property bool highContrast

// session (multi-screen)
readonly property string screenId
signal   selectionClaimed(string screenId)   // another screen started a selection: clear ours

// actions
Q_INVOKABLE void confirm(real x, real y, real w, real h, real dispW, real dispH) // existing
Q_INVOKABLE void confirmPixels(int x, int y, int w, int h)   // preferred: frame physical px
Q_INVOKABLE void confirmWindow(string id, bool fullContent)  // window modes
Q_INVOKABLE void retry()                 // re-run last confirm (same args)
Q_INVOKABLE void cancel()                // existing; also cancels in-flight upload if canCancelUpload
Q_INVOKABLE void claimSelection()        // tell siblings this screen owns the selection
Q_INVOKABLE void copyResult()            // re-copy resultUrl (success state)
Q_INVOKABLE void rememberMode(string mode)
```

Questions this raises for Codex (add to status.md after the orchestrator approves):
1. Window lifetime: does core close the window on success, or emit and let QML close after the toast?
   Proposal: QML calls `controller.cancel()`-equivalent `dismiss()` after the toast; core closes otherwise
   after a timeout as safety.
2. Is the frame per screen (cropped by core) or the whole desktop with per-screen source rects? QML needs
   per-screen to keep §4 simple.
3. Can core snapshot window geometry/active window atomically with the frame (KWin ScreenShot2 route)?
4. Does core read the clipboard-persistence issue on Wayland (no clipboard manager) and report it?
5. Temporary frame storage: private (0600, `$XDG_RUNTIME_DIR`), deleted on exit; prefer an
   `image://grab/frame` provider over a file URL.

---

## 8. Scope

**v1**
- Region (drag, move, 8 handles, flip, clamp, min size), Full display, keyboard model in §3.1, double-click
  confirm (setting), confirm-on-release (setting, off), magnifier with coordinates, physical-px readout.
- One overlay per screen; selection confined to one screen.
- Window/Active window modes **only if** core reports the capability (KDE via KWin ScreenShot2);
  crop-from-frame semantics. Disabled-with-reason otherwise.
- States: initial, dragging, selected, adjusting, uploading, success (toast, auto-close), failure with
  retry, cancel. Error kinds surfaced.
- Accessibility: focus rings, announcements, contrast rules, reduced motion, 24 px hit targets.
- Acceptance criteria SNIP-01..21 (minus 20 if single-screen fallback) and DPI-01..08 as QML tests with a
  fixture controller.

**Later**
- Covered-window full content capture (`confirmWindow(id, true)`), window snapping of region edges.
- Cross-screen selections; remember last region per screen layout.
- Annotations (arrows, blur/redact), save to file without upload, copy image to clipboard, OCR.
- Pixel color copy from magnifier, zoom levels via wheel, rebindable keys, delayed capture (timer).
- Video/GIF recording via ScreenCast portal.

**Open questions**
- Should the logical size/scale secondary readout be visible by default at dpr ≠ 1? (Lean: no.)
- Is double-click-to-confirm too risky for some users? (Default on; needs usability test in phase 3.)
- Esc during failure discards the screenshot: should it offer "Save locally" instead? (Later, unless cheap.)
- Exact behavior of `org.freedesktop.portal.Screenshot` consent on current Plasma/GNOME needs core testing.
