# UX round 2 retest: US-1 keyboard-driven snip

- Story: US-1, keyboard-only snip end to end. Prototype at commit 7cc8fda (round 1 fixes applied).
- Date: 2026-12-05
- Browser: Chromium 147 (Playwright), real key presses only; evaluate used read-only
- Viewport: 1280x800 (plus 1024x600, 800x600, 640x480, 600x500, 480x400, 360x640 for the toolbar check)
- Themes: light and dark. Text size 100% and 200% (`scale=2`). Display scale factor 1 and 1.5 (`dpr=1.5`). Input started >= 300 ms after open.
- Not tested: Firefox; OS-level 200% browser zoom (the prototype's own "200% text" control was used); real upload counting (the mock exposes no request count, so "no double upload" is judged from state and UI: a second/third Enter never restarted progress or showed a second result).

## Result: PASS WITH FRICTION

The whole story works without a mouse. All five round 1 findings checked are fixed, except that R1-03 still fails on very small viewports at 200% text (480x400 and 360x640 and similar), and R1-04 only partly holds while focus is on handles or toolbar buttons.

## Steps and observations

| # | Action (keys) | Observation |
|---|---|---|
| 1 | Open `#snip`, wait 600 ms | Focus is on the overlay (role application, name "grab screenshot selection"). Hint: "Drag to select · D full display · Esc discards · F1 keys". Toolbar shows Region (active), Display, Window + "Unavailable" pill, Upload + Enter cap, Discard + Esc cap, keyboard-help button. Live text: "Screenshot captured. Drag or press an arrow key to select, D for full display, Escape to cancel." Screenshot 01-open.png |
| 2 | Enter with no selection | Nothing uploads, state stays `initial`. Hint and polite status: "Select an area first". |
| 3 | ArrowRight | A 640x400 selection appears centred (320,200), focus moves to the selection ("Selection"), readout "640 x 400 at 320, 200". Hint changes to "Enter uploads · Arrows move · Tab reaches the handles · Esc discards" (the stale "Select an area first" is gone). |
| 4 | Right, Right, Shift+Right | Moves 1+1+10 px: x 332. |
| 5 | Down; Ctrl+Right; Ctrl+Shift+Down | y 201; size 641 x 410. Readout updates each time. 02-selected.png |
| 6 | F1 | Key list dialog opens, focus on Close; Esc closes it and returns focus to the selection. The list is accurate. |
| 7 | Tab x1..14 | Order: 8 handles (TL, T, TR, R, BR, B, BL, L), Region, Display, Window, Upload, Discard, Keyboard help, then back to Selection. Arrow on a focused handle resizes by 1 px. Window is focusable, aria-disabled, with a description of the reason. |
| 8 | `dpr=1.5`: ArrowRight, Shift+Right, Ctrl+Right | CSS 641 x 400 reads "961 x 600" physical pixels; a handle nudge gives 960 x 600. 04-dpr.png |
| 9 | Enter, then Enter, Enter quickly (upload=slow) | One upload starts: state `uploading`, hint "Esc stops the upload", button "Stop upload Esc", progress bar. Extra Enters do nothing. Polite status "Selection 960 by 600 pixels at 491, 300". 05-uploading.png |
| 10 | Wait | Overlay closes, "Link copied" with the URL, announced as "Link copied. https://..." (06-done.png). Prototype shows exactly one result. |
| 11 | `D` | Display mode: selection 1280 x 800, focus on "Whole display selected", hint "Enter uploads the whole display · R region · Esc discards". Enter uploads once, repeated Enter ignored. 07-display.png |
| 12 | `R`, then `W` | R returns to initial/region. W keeps region mode and shows (hint + polite status) "Window capture isn't available on this system yet. Region and Display work." 08-window.png |
| 13 | Enter after W | "Select an area first"; no upload. |
| 14 | Tab to Window | Name "Window", aria-disabled=true, described by the same reason text, so the why is discoverable on both the keyboard path and the screen reader path. |
| 15 | Esc (with and without selection) | Overlay closes, "Screenshot discarded. Nothing was uploaded." announced and shown. |
| 16 | Console and network | No console messages, no non-local requests. |

## Findings

**US-1-R2-F1, major (still open from R1-03): toolbar and hint collide on very small viewports at 200% text.**
- Evidence: 480x400 at 200% text with an arrow-created selection (10-480-s2-dark-arrow.png): the toolbar sits on top of the selection's left/right edge handles, and the hint pill becomes a round blob of 4 wrapped lines that overlaps the toolbar and selection. 360x640 at 200% (12-360-s2.png): toolbar wraps to two rows (good) but covers the left/right handles and the hint again overlaps the toolbar. 800x600 at 200% with a selection at the bottom (10-800-s2-light-low.png): toolbar covers the size/position readout and the hint covers the lower part of the selection. Measured with bounding boxes across 7 viewports x 2 text sizes x 2 themes x 3 selections: toolbar never left the screen and never overlapped itself; at 1280x800, 1024x600, 640x480 and 600x500 at 200% there was no overlap at all.
- Expected: toolbar never covers handles; hint never overlaps the toolbar.
- Suggested fix: when the toolbar cannot fit below or above the selection without touching handles, offset it inside the frame or shrink the selection chrome; cap the hint pill (single line with ellipsis, or hide it above 150% text when it would collide, relying on the live announcement), and keep it a rounded rectangle rather than a circle.

**US-1-R2-F2, minor: hint does not follow focus, so Enter is mis-advertised on toolbar buttons.**
- Evidence: with focus on Region, Display, Window or Keyboard help the hint still says "Enter uploads · ..." (also "Arrows move" while a handle is focused, where arrows resize).
- Expected: the hint matches what the focused control does, or is neutral.
- Suggested fix: derive the hint from focus as well as state, or word it "Enter uploads from the selection".

**US-1-R2-F3, polish: no visible "Select an area first" cue other than the hint.**
- The notice is correct and announced, but it replaces the generic hint, so a sighted user sees only a small pill change. Consider a brief emphasis on the hint. Low priority.

## Round 1 findings re-check

| ID | Verdict | Evidence |
|---|---|---|
| R1-03 toolbar at 200% text and small viewports | PARTIALLY FIXED (NOT FIXED on <= 480 px wide at 200%) | Measured: toolbar always on screen, never self-overlapping, wraps to two rows when needed; at 1280x800, 1024x600, 640x480, 600x500 at 200% it never covers a handle or the hint (10-1280... is clean). At 480x400 and 360x640 at 200% it covers the left/right edge handles and the hint overlaps it (see F1 and screenshots). Bottom handles stayed uncovered in every case tested. |
| R1-04 hint matches state/mode | FIXED for state and mode, with a residual (F2) | Enter then arrow: hint switches to the selected-state text. W then D: hint changes from the Window message to "Enter uploads the whole display · R region · Esc discards". R then initial hint restored. Uploading: "Esc stops the upload". Residual: not focus-aware. |
| R1-05 two-tone selection border | FIXED | Computed box-shadow `rgb(255,255,255) 0 0 0 2px, rgb(0,0,0) 0 0 0 4px` in both themes; 11-border-dark.png shows a white line against the black Terminal window and a dark line against light content. |
| R1-08 Discard / Stop upload labels and announcement | FIXED | Idle toolbar button reads "Discard" + Esc, described "Closes without uploading. The screenshot is discarded."; while uploading it reads "Stop upload" + Esc (05-uploading.png). Esc announces and shows "Screenshot discarded. Nothing was uploaded." with and without a selection. |
| R1-16 hint and key-cap contrast >= 4.5:1 | FIXED | Computed text colour against pixels sampled from the rendered pill, light and dark, dpr 1 and 1.5: hint 18.9 / 19.3; Enter cap 9.9; Esc cap 18.1; "Unavailable" badge 11.4; Window label 9.2; readout 9.2-9.7. All above 4.5. |

## New regressions

None found beyond F1/F2 (F1 is the unresolved part of R1-03, not new). No console errors; no external requests; focus returns sensibly on F1 close and after the result card ("Run grab snip again" is focused).

## Pass-criteria checklist (US-1, requirements section 7)

Not graded line by line against requirements.md in this retest; the behaviours it asks for were exercised above: keyboard select/move/resize (pass), physical-pixel readout at scale 1.5 (pass), single confirm with "Link copied" (pass), Enter with no selection and repeated Enter safe (pass), Display mode by keyboard (pass), Window unavailable with reason (pass), light/dark (pass), 200% text (pass except F1 on tiny viewports), display scale 1.5 (pass).

## Screenshots (`design/ux-tests/round2/US-1/`)

- 01-open.png: overlay just opened
- 02-selected.png: arrow-created selection moved and resized
- 04-dpr.png: display scale factor 1.5, physical-pixel readout
- 05-uploading.png: slow upload in progress
- 06-done.png: "Link copied" result
- 07-display.png: Display mode
- 08-window.png: Window unavailable message
- 10-1280-s2-dark-arrow.png: 1280x800 at 200% text, clean
- 10-480-s2-dark-arrow.png: 480x400 at 200% text, toolbar and hint collide
- 10-800-s2-light-low.png: 800x600 at 200% text, selection at the bottom
- 11-border-dark.png: two-tone selection border
- 12-360-s2.png: 360x640 at 200% text
