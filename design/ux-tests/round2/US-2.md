# US-2 Cancel and retry after failure (round 2)

- Date: 2026-12-05. Prototype commit 7cc8fda. Browser: Playwright Chromium (bundled). Viewport 1280x800. Themes: light and dark. Also one run at 200% text (dark). Reduced motion and Firefox not tested; no real screen reader (live-region text read from the DOM).
- Input was always sent at least 300 ms after the overlay opened. Mouse drags and keyboard (D, Enter, Tab, Esc, arrows) were both used.

## Result: PASS WITH FRICTION

## Steps & observations
| # | Action | Observation |
|---|---|---|
| 1 | `?upload=serverError`, drag a region, Enter | Card "Upload failed / Server returned 500 Internal Server Error." plus the generic hint. Focus on Retry (01). Announced: "Upload failed. Server returned 500..." |
| 2 | Tab x4 from Retry | Retry, Adjust selection, Discard, Retry, Adjust selection: focus loops inside the card; no handles, no prototype chrome |
| 3 | Outcome select to Network error; drag on the selection, press arrow and D | Nothing moves; the selection is locked while the card shows |
| 4 | Enter (Retry) | Re-uploads without reselecting; "Could not reach grab.home.lan:8443: connection refused." |
| 5 | Outcome to Success, Enter | "Link copied. https://grab.home.lan/s/7Hq2mZ.png" toast, clipboard holds URL (02) |
| 6 | Dark: `upload=authError`, drag, Enter | "The server rejected the upload token. Check it in grab settings." Focus on Retry (03) |
| 7 | Click Adjust selection | Card disappears, handles and full toolbar return, focus on the selection, hint "Enter uploads · Arrows move · Tab reaches the handles · Esc discards", announced "Adjust the selection, then press Enter to upload." (04) |
| 8 | ArrowRight x2, Enter | Re-uploads the moved region (x 250 to 252), fails with 401 again, card returns with focus on Retry |
| 9 | Tab, Enter on Adjust selection (keyboard only), then Esc | Adjust works by keyboard. Esc in adjust mode discards the screenshot (overlay closes, "Screenshot discarded") rather than returning to the error card |
| 10 | `upload=slow`, D, Enter, wait 2.5 s | "Uploading... 31%", progress bar, button "Stop upload Esc", hint "Esc stops the upload" |
| 11 | Esc | Back to idle toolbar with Display selection kept; "Upload canceled." announced only (no visible text) (05) |
| 12 | Enter again | Fresh upload (19% at 1.5 s), completes after about 8 s with Link copied |
| 13 | Region drag, Enter, Esc (abort), Esc | First Esc aborts and keeps the 350x250 selection; second Esc closes ("Screenshot discarded") |
| 14 | Dark, `copyFailedAlways`, Enter | Card "Copy failed - copy manually", URL in a selectable field, Close Esc, Copy again Enter; focus on Copy again (06) |
| 15 | Tab x3 | URL field, Close, Copy again, loop (trapped) |
| 16 | Copy again (always fail), then click Close | "Copy failed again. Select the link and press Control C."; Close closes ("Closed") |
| 17 | Light, `copyFailed`, click Copy again | "Link copied" toast, clipboard filled |
| 18 | `authError`, 200% text, dark | Three buttons stack vertically (Discard, Adjust selection, Retry), all >= 64 px tall, nothing clipped (07) |

Console: no errors, no failed or non-local requests.

## Findings
- US-2-F6 (minor): Card button order is inconsistent between visual and focus order. Visually Discard, Adjust selection, Retry (Retry wraps alone onto a second row at 100% text, right-aligned); Tab order from the initially focused Retry is Adjust selection, then Discard. Expected a single row in one order. Fix: lay the three actions in one row (or a consistent stack) and keep DOM order equal to visual order.
- US-2-F7 (minor): Retry stays the default, emphasized action for a 401. R1-07 deliberately keeps errors unclassified, and the help text now names `grab settings`, but there is still no way to open settings from the card, and the "Otherwise choose Retry" sentence sits under a message that says the token was rejected. Judgement: acceptable for the unclassified design, but a 401 user will likely press Retry once and fail again. Fix (optional): an "Open grab settings" action when core marks the failure as auth.
- US-2-F8 (minor): The lock/unlock model is learnable but weakly signposted. Evidence: while the card shows, dragging and arrows silently do nothing, the cursor stays default over the selection, and the only cue is the third button "Adjust selection" with a one-line description in the accessible tree; no visible text explains that the selection is locked. The hint "your selection is kept" helps. Verdict: sensible and discoverable enough (a button in the card, in the Tab order, with a clear name, and after clicking the overlay says what to do). Suggest a visible dimmed/locked look of the handles or a tooltip.
- US-2-F9 (minor): Esc while adjusting after an error discards the whole screenshot; there is no way back to the error card except re-uploading. Acceptable and consistent with "Esc discards", but a user could lose the screenshot mid-adjust. Fix: none required; consider an extra hint.
- US-2-F10 (polish): "Upload canceled." exists only in the live region. On screen the overlay just returns to the idle toolbar with the selection, so sighted users get no confirmation (the selection plus enabled Upload imply it). Fix: show it briefly in the hint line.
- US-2-F11 (polish): Closing after copy failure announces "Closed" while idle/error Esc announces "Screenshot discarded"; the copy-failed case did not discard an unsent screenshot, so the difference is correct but worth confirming in copy review.
- US-2-F12 (polish): The generic hint "If the server address or token changed, run grab settings" also appears under a 500 and "connection refused", where it is only loosely relevant. Intended by R1-07; noted for copy review.

## Round 1 findings re-check
| Id | Round 1 finding | Status | Evidence |
|---|---|---|---|
| R1-06 | Tab stays in the card, handles inert until dismissed or Adjust selection (US-2-F2) | FIXED | Tab loops Retry, Adjust selection, Discard, Retry with no handle or chrome stops; drag, arrows and D did nothing while the card showed; Adjust selection unlocks handles and moves focus to the selection (steps 2, 3, 7, 8) |
| R1-07 | Generic, unclassified help under any upload error (US-2-F1, F5) | FIXED | 500, connection refused and 401 all show "If the server address or token changed, run grab settings and fix it there. Otherwise choose Retry; your selection is kept." (01, 03). Residual: no open-settings action (F7) |
| R1-08 | Idle button "Discard", uploading "Stop upload", closing announced (US-2-F3, F4) | FIXED | Idle toolbar "Discard Esc"; uploading "Stop upload Esc" (step 10); Esc after error and after abort announces "Screenshot discarded"; copy-failed Close announces "Closed" (see F11) |
| R1-14 | 401 copy matches core text | FIXED | Card and announcement read exactly "The server rejected the upload token. Check it in grab settings." (03) |

Regressions: none found. Only new items are the card layout/order issue (F6) and the signposting notes (F8, F9).

## Pass-criteria checklist (requirements.md US-2, graded from the observed behaviour)
- Specific error text visible and announced: PASS.
- Selection unchanged after error and after abort: PASS.
- Retry without reselecting, to final link: PASS (500, then network error, then success).
- 401 text exact; offered actions sensible: PASS WITH FRICTION (F7).
- Slow upload: Esc aborts with "Upload canceled.", selection kept, re-upload works, second Esc dismisses: PASS (visible confirmation missing, F10).
- Copy failed: URL visible and selectable, Copy again works, Close works, always-fail message shown: PASS.
- Keyboard and mouse, light and dark: PASS. 200% text on the error card: PASS.
- No accidental upload from drag, locked-selection input or Adjust selection: PASS.
- Not tested: reduced motion, Firefox, real screen reader.

Screenshots in `design/ux-tests/round2/US-2/`: 01-server-error, 02-retry-success, 03-401-dark, 04-adjust-selection-dark, 05-upload-canceled, 06-copy-failed-dark, 07-401-200pct-dark.
