# UX round 1: fix plan (orchestrator decisions)

Source reports: US-1..US-5.md in this directory. Every fix applies to BOTH the HTML prototype and the QML, which must match. IDs refer to report findings.

## Major
- R1-01 Settings Upload hierarchy (US-3-F1, US-5-F1; first flagged by the Codex visual smoke). The first viewport at 1200x800 must show the server URL, token and Test/Save. Keep a single live "HTTP(S) server" row. Move S3/FTP/FTPS/SFTP and "Add profile" into a collapsed disclosure "More providers: S3, FTP, FTPS, SFTP (coming later)". It is a tab stop with aria-expanded / Accessible expanded state. Move the capability matrix inside that disclosure or below the form.
- R1-02 Test result placement and announcement (US-3-F2, US-3-F5). Show the test result directly under the Test button / in the always-visible footer area. Announce core's actual status text, not just "Connection test failed". When the draft changes after a test, update the footer status too ("Settings changed since last test").
- R1-03 Snip toolbar at 200% text and small screens (US-1-F2, US-5-F2). The toolbar must never overlap itself or leave the screen. Collapse key-cap hints and labels progressively (icon + accessible name, tooltip), and wrap to two rows if needed. Place it outside the selection: below, else above, else inside with an offset. It must never cover the selection's bottom handles.

## Minor
- R1-04 Hint line derives from the current state and mode, with no stale messages (US-1-F1).
- R1-05 Selection border is two-tone (light inner + dark outer, or vice versa) so it stays visible on any content in both themes (US-1-F3).
- R1-06 While an error/result card is shown, Tab stays within the card and toolbar; handles are inert until the card is dismissed or the user chooses "Adjust selection" (US-2-F2).
- R1-07 Free-text errors stay unclassified. The generic help under any upload error reads: if the server address or token changed, run `grab settings`; otherwise Retry. Make the help specific in wording but not dependent on the error kind (US-2-F1, US-2-F5, US-4-F3).
- R1-08 Esc/close labelling: in the idle selection state the toolbar button reads "Discard" (Esc); while uploading it reads "Stop upload" (Esc). Closing is announced ("Screenshot discarded") (US-2-F3, US-2-F4, US-1-F4).
- R1-09 Retention field: full width for "Server default", an accessible name "Retention", and a single clamp announcement (US-3-F4, US-5-F3).
- R1-10 The http:// warning is announced with its own text (US-3-F6).
- R1-11 The Windows/macOS shortcut page says plainly that in-app shortcut recording is planned for a later release, and gives the concrete interim command to bind with the OS tool (US-3-F7).
- R1-12 Fix 200% clipping of Show/Paste and the retention spinbox (US-3-F8, US-5-F3). Footer Test/Save hidden or disabled with a reason on pages with nothing to test (Shortcut).
- R1-13 Disabled "coming later" groups are consistently focusable with aria-disabled and name + reason, like Add profile (US-5-F4).
- R1-14 Not-configured and 401 copy must match the real core text (Codex, 2026-12-05). Not-configured: core's reason followed by "Open grab settings to configure uploads." 401 status (snip, CLI, notification and settings test fixtures): "The server rejected the upload token. Check it in grab settings." QML shows core status verbatim; the mocks use these strings (US-4-F1, US-2-F1).
- R1-15 tar.zst help, factual per Codex (grab skips symlinks in both formats and writes standard entry permissions; never claim it preserves permissions or symlinks). Copy: "TAR.ZST is a compressed archive commonly supported on Linux. ZIP is easier to open across platforms." Remove unexplained jargon (US-4-F2).
- R1-16 Hint and key-cap text contrast >= 4.5:1 in both themes (US-5-F5).

## Polish (prototype simulation only)
- R1-17 Folder simulation: slow/progress state, Clear also clears notifications, one notification per run (US-4-F4, US-4-F5).
- R1-18 Plainer capability-matrix wording (US-5-F6).

## Not changing
- US-1-F7 (dpr param vs devicePixelRatio): prototype-only by design; the QML uses the real screen scale.
- US-1-F6: the readout is not a live region; announcements are debounced separately. Fine.
