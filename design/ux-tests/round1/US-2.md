# US-2 Cancel and retry after failure

- Date: 2026-12-05. Browser: Playwright Chromium 147.0.7727.15. Viewport 1280x800. Theme: system/light default only (dark, 200% zoom and reduced motion NOT tested). Overlay was open 500 ms before every drag, so the 150 ms input guard never interfered.

## Result: PASS WITH FRICTION

## Steps & observations
| # | Action | Observation |
|---|---|---|
| 1 | `?upload=serverError#snip`; mouse drag (250,250)->(520,420) | Selection 270x170 with handles; Upload enabled; drag alone uploaded nothing (01) |
| 2 | Click Upload | "Uploading... 25%", Cancel upload / Esc shown |
| 3 | Wait | Alert: "Upload failed / Server returned 500 Internal Server Error. / Retry keeps your selection. If this keeps happening, check the server address and token in grab Settings. / Closing discards this screenshot." Focus on Retry (default). Selection unchanged (02). Announced via status |
| 4 | Click Retry (still serverError) | Re-uploads without reselecting, fails the same way |
| 5 | Panel "Upload outcome" -> success, click Retry | Success: "Link copied. https://grab.home.lan/s/7Hq2mZ.png"; simulated clipboard holds URL (03, 04) |
| 6 | networkError: Enter, error, panel->success, focus Retry, Enter | "Could not reach grab.home.lan:8443: connection refused."; keyboard retry succeeds (05) |
| 7 | Tab from Retry in error state | Focus goes to selection then its handles (still operable behind the card) |
| 8 | errorThenSuccess: Enter, Enter | 503 error then success, no panel change needed |
| 9 | authError | "Server rejected the token (401 Unauthorized)." with the same generic Retry hint |
| 10 | slow: Enter, Esc at ~2 s | Back to idle, selection kept (250,250 270x170), "Upload canceled." announced, focus on selection (06, 07). Log: one `snip.cancel() (aborts the upload)` |
| 11 | Enter again, Esc, Esc | Fresh upload (19%), abort, second Esc closes overlay (08); log shows `cancel() (dismisses the overlay)`; confirm args identical both times |
| 12 | Drag, Esc in idle | Overlay closes, no confirm in log |
| 13 | copyFailed | Card "Copy failed - copy manually", explanation, URL in bordered field, Close Esc, Copy again Enter (default focus) (09) |
| 14 | Copy again by Enter and by click | "Link copied. <url>"; clipboard filled (10) |
| 15 | copyFailedAlways: Copy again | "Still couldn't copy the link. Select it below and press Ctrl+C."; Close click and Esc both close |

Console: no errors; no failed or non-local requests.

## Findings
- US-2-F1 (minor): Retry offered identically for 401 token rejection, where retrying cannot help; hint mentions Settings but there is no action to open it. Fix: Open Settings action or de-emphasized Retry for auth errors.
- US-2-F2 (minor): While the error card is open, Tab moves into the selection and its 8 handles, so the selection can be edited behind the dialog. Fix: keep focus within Cancel/Retry.
- US-2-F3 (polish): Esc-close after abort or copy failure is not announced; the live region keeps the stale "Upload canceled." / "Copy failed" text. Fix: announce discard.
- US-2-F4 (polish): The Esc button is labelled "Cancel" but discards the screenshot; the "Closing discards" note sits left of the buttons and is easy to miss. Fix: label "Discard"/"Close".
- US-2-F5 (polish): Generic "If this keeps happening" hint for connection refused; a per-error hint (is the server running?) would help.

## Pass-criteria checklist (requirements.md US-2)
- Error text visible and specific: PASS (500, 503, connection refused, 401).
- Selection unchanged after error and abort: PASS.
- Retry default and keyboard reachable: PASS.
- Call log identical confirm args and one cancel() per abort: PASS.
- Esc in idle closes with no upload: PASS.
- No accidental upload from clicks: PASS.
- Not tested: dark theme, 200% zoom, reduced motion, Firefox, real screen reader.

Screenshots in `design/ux-tests/round1/US-2/`: 01-selected, 02-server-error, 03-after-switch, 04-success, 05-network-error, 06-slow-uploading, 07-canceled, 08-dismissed, 09-copyfailed, 10-copy-ok (10 files).
