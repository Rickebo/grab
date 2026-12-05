# US-4 Directory archive format and link retrieval

- Date: 2026-12-05
- Browser: Playwright Chromium 147.0.7727.15 (headless), Linux KDE platform setting
- Viewport: 1280x800, light theme (system); dark, 200% zoom and reduced motion not tested
- Tester: Claude Sonnet 5.5 (independent, first-time-user approach)

## Result: PASS WITH FRICTION

All story steps worked and the pass criteria are met. The friction is in failure and not-configured messaging (no next step) and in how the folder-upload simulation behaves.

## Steps and observations

| # | Action | Observation |
|---|---|---|
| 1 | Open `#settings`; scan the sidebar | Upload / Files & archives / Capture / Shortcut. "Files & archives" is a clear place for the archive option. Footer (Test connection, Revert, Save) stays visible. |
| 2 | Click Files & archives | "Folder archive format" with two radio cards. ZIP has a Default badge: "Opens everywhere without extra software. Larger and slower for big folders." tar.zst: "Smaller and faster, and keeps Unix permissions and symlinks. The recipient needs a tool that opens Zstandard archives; Windows and macOS usually need an extra app." Example box shows `my-folder` uploads as `my-folder.zip`. Scope note: "Single files upload as they are. Applies to folders uploaded from the CLI or Dolphin, from the next upload on." The trade-off is understandable. See F2 on jargon. (02) |
| 3 | Focus ZIP radio, press ArrowDown | tar.zst selected, focus moves to it, preview becomes `my-folder.tar.zst`, status "Unsaved changes", Save enabled. (03) |
| 4 | Click Save | Status "Saved, not verified" with a "Test now" link, Save disabled ("There are no changes to save"), live regions "Unsaved changes" then "Saved, not verified". Call log: `settings.set archiveFormat = "tar.zst"`, `settings.save()`. (04) |
| 5 | Close window, click "Open Settings again", Files & archives | tar.zst is still checked. The Upload page summary says "Folder upload: As one tar.zst archive". Persisted. After close, focus goes to the "Open Settings again" button (prototype chrome). Note: the top-bar "Settings" link does not reopen a closed window (same hash, no-op). |
| 6 | Folder upload page; the page shows "Saved archive format: tar.zst. Change it in Settings → Files & archives." | Good confirmation of the saved value. Press Enter on `grab upload ~/my-folder` | Terminal: STDERR `archiving my-folder (tar.zst)…`, STDERR `uploading my-folder.tar.zst (3.1 MB)…`, STDOUT `https://grab.home.lan/f/k3Tq9x/my-folder.tar.zst` with a Copy button, `echo $? -> 0`. Notification "Link copied" + URL + "Copy link". Simulated clipboard holds the URL. (08) |
| 7 | Run the Dolphin action | Notification added (a second one is stacked); the terminal block keeps the previous CLI output with the comment "Started from the file manager: there is no terminal, only the notification." See F4. |
| 8 | Switch back to ZIP, Save, Folder upload, Clear, run CLI | `archiving my-folder (zip)…`, `my-folder.zip (4.2 MB)`, link ends `/my-folder.zip`; the size differs from tar.zst (consistent with "Smaller"). |
| 9 | Failure scenarios (Upload outcome select): serverError, networkError, authError | CLI: `error: Server returned 500 Internal Server Error.` / `Could not reach grab.home.lan:8443: connection refused.` / `Server rejected the token (401 Unauthorized).`, exit 1; notification "Upload failed" + same sentence. No link shown, no stale success. See F3. (10) |
| 10 | copyFailed / copyFailedAlways | stderr `warning: could not copy the link to the clipboard; copy it from the line below`; notification "Uploaded - link not copied" with URL and "Copy it here or from the terminal." (Dolphin: "Copy it here."). Clear and honest. |
| 11 | Slow upload | Result appears at once; no progress or waiting state is simulated for folder uploads. See F5. |
| 12 | Stored config "Empty (first run)", run `grab upload ~/my-folder` and `grab snip` | stderr `error: No server configured. Open grab settings to configure uploads.`, exit 2; notification "grab is not set up" with the same text. (11) See F1. |
| 13 | Console and network | No console messages, no failed or non-local requests. |

## Findings

**US-4-F1 (minor)** Not-configured message does not say how to fix it.
- Evidence: step 12. Text is "No server configured. Open grab settings to configure uploads."
- Expected: a concrete way to open settings (the command, e.g. `grab settings`, or the launcher entry) and what to enter (server URL and token); on the notification, an "Open Settings" action button.
- Suggested fix: `error: No server configured. Run "grab settings" and enter your server URL and token.` plus an action button on the notification. (The command name is still open as Q-6 in requirements.)

**US-4-F2 (minor)** tar.zst help text uses unexplained jargon.
- Evidence: step 2. "Zstandard", "symlinks" and "Unix permissions" are not explained, and there is no suggestion of who should choose it.
- Suggested fix: one short recommendation, e.g. "Choose ZIP if you share with Windows or macOS users", plus a note on which extractors open it (7-Zip 24+, `tar --zstd`).

**US-4-F3 (minor)** Failure messages describe the problem but not the next step.
- Evidence: step 9. 401 does not mention the token in Settings; network error does not suggest checking the server address; none say whether the archive was kept or removed, or that retrying is safe. Notifications have no Retry or Open Settings action. The Dolphin path has no terminal, so the notification is the only feedback.
- Suggested fix: add a hint per error, e.g. "Check the token in grab Settings", and an "Open Settings" action on the notification.

**US-4-F4 (polish)** Dolphin simulation is confusing.
- Evidence: step 7. The Dolphin run reuses the terminal block and shows the earlier CLI output with a comment instead of clearing it, and notifications accumulate (two identical entries). Clear does not empty the notifications list (a stale "Link copied" notification survived after the not-configured CLI run).
- Suggested fix: Dolphin run clears or hides the terminal and shows only the notification; Clear resets both areas.

**US-4-F5 (polish)** Folder upload does not simulate the slow outcome.
- Evidence: step 11. With "Slow upload" the result is immediate; there is no progress line or "uploading..." waiting state for a large archive, which is when a user would wonder if anything is happening (no window is shown).
- Suggested fix: print progress on stderr (and a "Uploading..." notification for the Dolphin path) for the slow scenarios.

**US-4-F6 (polish)** "Test connection" button sits in the footer of the Files & archives page, where it has no obvious relation to the archive option; the top-bar "Settings" link is a no-op after Settings is closed (prototype chrome only).

## Pass-criteria checklist (requirements section 7, US-4, and SET-10, FLOW-08/09)

- [x] Tester can explain the trade-off (ZIP: opens everywhere, larger/slower; tar.zst: smaller/faster, keeps permissions/symlinks, recipient needs a Zstandard tool).
- [x] Preview name matches the choice (`my-folder.zip` / `my-folder.tar.zst`).
- [x] Simulated output shows `archiving my-folder (tar.zst)…` and `my-folder.tar.zst`.
- [x] URL obtainable by copy in well under 10 s (Copy button on the stdout line, Copy link on the notification, already on clipboard).
- [x] With copyFailed, notification and terminal say the link was not copied and where to copy it from.
- [x] ZIP is the default; choosing tar.zst marks the draft dirty; value written is exactly "zip" / "tar.zst" (call log); persisted across closing and reopening.
- [ ] Not tested: real Dolphin service menu, keyboard-only walkthrough of the Folder page beyond Enter on the Run button, dark theme, 200% zoom, reduced motion, screen reader output (only the prototype's live-region text was read).

## Screenshots
Under `design/ux-tests/round1/US-4/`: 01-settings, 02-files-archives, 03-tarzst-selected, 04-saved, 07-folder, 08-folder-tarzst, 10-servererror, 11-unconfigured-cli.
