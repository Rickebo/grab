# US-1 Keyboard-driven snip

- Date: 2026-12-05
- Browser: Playwright Chromium 147.0.7727.15 (headless)
- Viewport: 1280x800 (prototype frame 980x764 beside the panel); 200% zoom emulated as 640x400 at deviceScaleFactor 2 with `drawer=0`; also `scale=2` (text size 200%) at `dpr=1.5`
- Themes: light, dark (`?theme=`)
- Scenarios: `scenario=success`; simulated display scale factors 1 and 1.5 (`dpr=`)
- Method: all in-overlay input was real keyboard (`keyboard.press/down`). Navigation to `#snip` was by URL or by clicking the launcher link. `evaluate` was used only to read focus, data attributes, hint and log text. Console: no messages, no errors, no non-local requests in any run.

## Result: PASS WITH FRICTION

The keyboard-only path works and uploads exactly once. The friction is a stale hint line, the lack of any visible feedback that Window is a no-op key, a very weak selection border over dark content, and a broken toolbar at 200% zoom or text size.

## Steps and observations

| # | Action (keys) | Observation |
|---|---|---|
| 1 | Open `?scenario=success#snip` (no input for 800 ms) | Focus is on the overlay (`#snip`, role application "grab screenshot selection"). Hint: "Drag to select · D full display · Esc cancel · F1 keys". Announcement: "Screenshot captured. Drag or press an arrow key to select, D for full display, Escape to cancel." Upload is disabled. Window shows an "Unavailable" pill and the reason text. |
| 2 | Enter with no selection | Nothing happens. Hint becomes "Select an area first" and it is announced. Call log is empty. No upload. |
| 3 | Arrow Right | A centred 50% rect is created, 490 x 382 at 245, 191 (the first press creates and does not move it). Focus moves to the selection (`snip-sel`). Hint changes to "Enter uploads · Arrows move · Tab reaches the handles · Esc cancel" (but see F1 for a case where it stays stale). |
| 4 | Right x2, Shift+Down | Position 247,191 then 247,201. Readout updates live. Moves are 1 px and 10 px. |
| 5 | Ctrl+Right, Ctrl+Shift+Down, Ctrl+Left, Ctrl+Up | Size 491x382, 491x392, 490x391 (resize from the bottom-right corner, 1 and 10 px). |
| 6 | After 1.5 s idle | Announcement "Selection 490 by 382 pixels at 246, 191" (debounced). The same announcement appears after handle resizes. |
| 7 | Tab x5 from the selection | Focus goes to the "Bottom-right corner handle". Right x2, Shift+Down gives 492 x 392. The focus ring is visible. |
| 8 | Tab traversal | The selection, then the 8 handles (NW, N, NE, E, SE, S, SW, W), then Region, Display, Window, Upload, Cancel, Help. This matches the spec. |
| 9 | Held Enter (down x9, autorepeat), then 3 more Enter presses | The call log shows exactly one `snip.confirm(247, 201, 490, 391, 980, 764) -> core crops 490x391 at 247,201 px`. The state is "uploading" with the hint "Esc cancels the upload". Further Enter presses are ignored. Enter on a focused handle also gives one confirm. |
| 10 | After ~2 s | The overlay closes. The prototype card shows "Link copied" and `https://grab.home.lan/s/7Hq2mZ.png`. The simulated clipboard holds the URL. The announcement is "Link copied. https://grab.home.lan/s/7Hq2mZ.png". Focus lands on "Run grab snip again". |
| 11 | `dpr=1.5`: Shift+Right, Right x2, Shift+Down, Ctrl+Right, Ctrl+Shift+Down, Ctrl+Left, Ctrl+Up | Readout in physical px: 735 x 573 at 368, 287 (equals 490 x 382 x 1.5). Each key step is 1 physical px (368 to 370, width 735 to 736). Final readout 735 x 582. Call log: `snip.confirm(246.667, 198, 490, 388, 980, 764) -> core crops 735x582 at 370,297 px`. Exactly one confirm, snapped. |
| 12 | `dpr=1.5`: D | Readout 1470 x 1146 at 0, 0 (980x764 x 1.5). Announcement "Whole display selected, 1470 by 1146 pixels. Press Enter to upload." Mode is Display, still needs Enter. |
| 13 | D, R, Esc; R, arrow, Esc | R announces "Region mode. No selection." In region mode with a selection, a single Esc closes the whole overlay (`snip.cancel()`). A second Esc does nothing. |
| 14 | Tab to the Display button, Enter | Display mode selected, focus moves to the selection. Tab to Upload, then held Enter, Space and Enter: one `snip.confirmFull()`. "Link copied". |
| 15 | W key, and Tab to the Window button then Enter | The hint and an announcement say "Window capture isn't available on this system yet. Region and Display work." The button is aria-disabled, focusable, and has `aria-describedby="mode-window-reason"` and a title. Nothing is selected and nothing is uploaded. |
| 16 | Guard (coordinator's note): navigate to `#snip` and immediately press d, Enter, ArrowRight, Enter (<~50 ms) | All dropped. State stays "initial", call log empty, no upload. After 1.5 s, `d` works normally. A real user is very unlikely to notice a ~150 ms guard. |
| 17 | 200% zoom (640x400 at dsf 2), light and dark | The flow works, one confirm (330 x 180 at 160,100) and "Link copied". Layout problems: see F2. |
| 18 | `scale=2` (text size 200%) at `dpr=1.5` | Same toolbar overlap as step 17. |

## Findings

**US-1-F1, minor: stale hint line after a notice.**
- Evidence: after pressing Enter with nothing selected, the hint "Select an area first" persisted after an arrow key created a selection (first run). After W, the Window message persisted in the hint into Display mode and the Upload-focused state: "Window capture isn't available..." appeared instead of "Enter uploads the whole display...".
- Expected: the hint tracks the current state (section 4.2 / 5.1).
- Fix: clear transient hints on any state change, or time them out. Keep the permanent hint tied to state.

**US-1-F2, major: toolbar and hint are clipped and overlapping at 200% zoom and 200% text size.**
- Evidence: `08-light-zoom200.png` and `10-light-textscale200-dpr1.5.png`. "Upload" and the Enter badge overlap "Cancel" and the "Esc" key cap. The help icon is overlapped (and cut off in the text-size shot). The Window "Unavailable" pill is crowded. The toolbar covers the bottom of the selection and the taskbar.
- Expected: 200% system font gives no clipping (5.3 #8).
- Fix: allow the toolbar to wrap onto two rows or shrink the key caps. Let the buttons flex. Keep the toolbar within the frame and out of the selection.

**US-1-F3, minor: selection border contrast in dark content.**
- Evidence: in `02-dark-dpr1.5-selected.png` the thick black border disappears against the black Terminal window, and the white inner line is thin. The handles stay visible. In light mode the border reads well.
- Expected: two-tone chrome that holds over any image (5.3 #6).
- Fix: draw a white outer or inner line of at least 1-2 px next to the black one.

**US-1-F4, minor: a single Esc discards the selection and closes the overlay.**
- Evidence: step 13. A user who nudges and presses Esc loses the selection with no confirmation.
- Expected: this matches the 5.1 map (Esc closes), so it is only a design note. A "first Esc clears the selection" model would be gentler, but the spec says Esc closes.
- Fix: optional.

**US-1-F5, polish: the Window reason is not visible while the keyboard is on the canvas.**
- Evidence: pressing W only changes the one-line hint (and announces it). The long reason text sits inside the toolbar, whose accessible name is "Window Unavailable". The reason is reachable through aria-describedby and the title.
- Fix: also show the reason as a toast near the Window button when W is pressed. This is minor, since the hint and the announcement already cover it.

**US-1-F6, polish: the readout is not a live region.**
- Evidence: the readout gets no announcement itself. Selection changes are announced separately with a debounce, so this is fine. Only the final "Selection N by M pixels" announcement is a gap: the Enter-confirm path announces it again after "Uploading".
- Fix: none required.

**US-1-F7, observation: the prototype's readout uses its own `dpr` parameter, not `window.devicePixelRatio`.**
- Evidence: at browser zoom 200% (deviceScaleFactor 2) with the default `dpr=1`, the readout is in CSS px (330 x 180 in a 640 x 360 frame). Physical-pixel behaviour is only demonstrated with the scenario panel's scale factor, where it is correct.
- Not a defect. Noted because of the request to verify physical pixels at zoom.

## Pass-criteria checklist (requirements 7, US-1)

- [x] No pointer used for the snip itself (the launcher link click or a URL was used only for navigation).
- [x] Focus ring visible: handle focus (`10-...` and `09-...`), the toolbar and the selection. Screenshots were taken only at the selection and handle steps; ring visibility on every toolbar button was not captured in a screenshot kept in the folder.
- [x] Readout updates live in physical px (checked at dpr 1 and 1.5).
- [x] Exactly one `confirm` in the call log with snapped args, including with a held Enter (and `confirmFull` once for Display).
- [x] Progress ("Uploading", hint "Esc cancels the upload") then "Link copied" plus URL.
- [x] Announcements present: open, Enter with nothing, mode changes, selection (debounced), Uploading, Link copied.
- [x] Enter with no selection: hint only, no upload.
- [x] W: disabled, reason shown and announced. Window is focusable by Tab.
- [x] Early input within the guard period is dropped and does not upload.
- [ ] 200% zoom: functional, but the toolbar clips (F2). Fails the "no clipping" criterion.

Not tested: real screen reader output (only the prototype's announcement log), Firefox, reduced motion, the Ctrl+C copy on the result card beyond confirming the clipboard was already filled, the magnifier (M), and the `copyFailed` paths (covered by other stories).

## Screenshots (`design/ux-tests/round1/US-1/`)

- 01-light-selected.png: selection with readout, light theme
- 01-light-result.png: "Link copied" card
- 02-dark-dpr1.5-selected.png: dark, dpr 1.5 (735 x 582 readout)
- 04-dark-dpr1.5-display.png: Display mode (1470 x 1146)
- 06-dark-display-result.png: Display upload result
- 08-light-zoom200.png: 200% zoom, toolbar overlap
- 09-light-se-handle.png: SE handle resized by keyboard
- 10-light-textscale200-dpr1.5.png: text size 200%
