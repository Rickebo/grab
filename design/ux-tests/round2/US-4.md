# US-4 Directory archive format and link retrieval (round 2)

- Date: 2026-12-05
- Prototype commit: 7cc8fda
- Browser: Playwright Chromium 147.0.7727.15 (headless); static prototype files; Linux KDE platform setting
- Viewport: 1280x800; themes tested: light (system) and dark; 200% text tested in dark (and light overflow check); reduced motion on in the dark/200% run
- Tester: Claude Sonnet 5.5 (independent, first-time-user approach)

## Result: PASS WITH FRICTION

All story steps work, ZIP and tar.zst both round-trip, and no UI text claims that tar.zst preserves permissions or symlinks (checked on screen and by searching the prototype for "permission", "symlink", "preserv", "Zstandard": no hits in UI text). The remaining friction is that the shortened tar.zst help no longer says what the benefit of tar.zst is, and folder-upload errors other than 401 still carry no next step.

## Steps and observations

| # | Action | Observation |
|---|---|---|
| 1 | Open `#settings`, click "Files & archives" | Heading "Folder archive format"; intro: "A folder is packed into one archive before it is uploaded. TAR.ZST is a compressed archive commonly supported on Linux. ZIP is easier to open across platforms." Two radio cards: ZIP (Default badge) "Easier to open across platforms."; TAR.ZST "A compressed archive commonly supported on Linux." Example box `my-folder uploads as my-folder.zip`. Scope note: "Single files upload as they are. Applies to folders uploaded from the CLI or Dolphin, from the next upload on." No jargon left, no capability claims. I can state the ZIP advantage (opens anywhere) but not why I would pick tar.zst. See F1. |
| 2 | Focus ZIP radio, ArrowDown | TAR.ZST selected, example becomes `my-folder.tar.zst`, tab panel name gains ", unsaved changes", footer "Unsaved changes", Save enabled; dot on the sidebar item. (02) |
| 3 | Click Save | Status "Saved, not verified"; live region announced "Unsaved changes" then "Saved, not verified". |
| 4 | Close window, "Open Settings again", Files & archives | TAR.ZST still checked, example `my-folder.tar.zst`. Upload page capability list reads "Folder upload: As one tar.zst archive". Persisted. |
| 5 | Folder upload page; Run `grab upload ~/my-folder` | Page confirms "Saved archive format: tar.zst" with a link back to Settings. Terminal: STDERR `archiving my-folder (tar.zst)…`, STDERR `uploading my-folder.tar.zst (3.1 MB)…`, STDOUT `https://grab.home.lan/f/k3Tq9x/my-folder.tar.zst` with a Copy button (accessible name "Copy link from terminal"), `$ echo $? -> 0`. Notification "Link copied" with the URL and "Copy link". Simulated clipboard holds the URL. Extension `.tar.zst` in all three. (05) |
| 6 | Run the Dolphin action | Terminal block is hidden (no terminal for a file-manager action); only the notification is shown and announced. Clipboard holds the URL. |
| 7 | Settings -> Files & archives link, choose ZIP, Save, back to Folder upload, Run CLI | `archiving my-folder (zip)…`, `my-folder.zip (4.2 MB)`, link ends `/my-folder.zip`, notification and clipboard match. Dolphin run: notification with `.zip`. |
| 8 | Folder upload "Clear" | Terminal emptied and the notification list emptied (a stale notification does not survive). Terminal stays visible but empty. |
| 9 | Upload outcomes 500 / network / 401 (CLI and Dolphin) | CLI stderr `error: Server returned 500 Internal Server Error.` / `error: Could not reach grab.home.lan:8443: connection refused.` / `error: The server rejected the upload token. Check it in grab settings.`, exit 1; notification "Upload failed" with the same sentence. No link shown, clipboard unchanged. (06) |
| 10 | copyFailed / copyFailedAlways | stderr `warning: could not copy the link to the clipboard; copy it from the line below`; notification "Uploaded — link not copied", URL, "Copy it here or from the terminal." (Dolphin: "Copy it here."), Copy link button. Clear and honest. |
| 11 | errorThenSuccess | First run succeeded in the folder simulation immediately (the "error then" half is only visible in snip). Not a defect for this story. |
| 12 | Slow upload (with progress) | CLI: after the archiving/uploading lines, `uploading my-folder.zip… 25%`, `50%`, `75%` on stderr, then link at about 8 s; notification appears only with the result. Dolphin: notification "Uploading my-folder.zip… grab is still working. This notification is replaced by the result." which is replaced by "Link copied". (07) |
| 13 | Slow upload (no progress) | CLI: repeated `still uploading…` lines; Dolphin: same "Uploading" notification replaced by result. Good. |
| 14 | Stored config "Empty (first run)", run CLI, Dolphin, `grab snip` | `error: No server configured. Open grab settings to configure uploads.`, exit 2; notification "grab is not set up" with the same text. The same text appears when the snip overlay refuses to open. No action button on the notification. (08) See F3. |
| 15 | Snip upload error card (uploadError) | "Upload failed / Server returned 500 Internal Server Error." plus help "If the server address or token changed, run `grab settings` and fix it there. Otherwise choose Retry; your selection is kept." (09) |
| 16 | Settings Test connection with the 401 fixture | "The server rejected the upload token. Check it in grab settings." shown and announced ("Connection test failed. The server rejected the upload token. Check it in grab settings."). |
| 17 | Dark theme + 200% text + reduced motion: Settings and Folder pages | No clipping on Settings: heading, both radio cards and the footer (Test connection, Revert, Save) remain visible and wrap; the sidebar stays usable. The page scrolls inside the window. Folder page: buttons wrap, notification wraps URL, no horizontal overflow. Terminal column becomes narrow: lines wrap mid-word (`my-` / `folder.zip`) and the terminal Copy button stays at 12 px while everything else scales. See F4. (10, 11) Contrast of text looked fine in both themes (visual check, not measured). |
| 18 | Keyboard: Enter on the terminal Copy button | Clipboard gets the URL; button text changes to "Copied"; announced "Copied". |
| 19 | Console and network | No console messages, no failed requests, no non-local requests. |

## Findings

**US-4-F1 (minor)** tar.zst help states no reason to choose it.
- Evidence: step 1. Only "A compressed archive commonly supported on Linux." versus ZIP's "Easier to open across platforms."
- Expected: the story pass criterion is that the tester can explain the trade-off. The text says what ZIP is good for and, for tar.zst, only a platform note; a first-time user cannot tell what they gain from tar.zst (size, speed) and so ZIP always looks like the safe pick.
- Suggested fix: keep the factual constraint (no permission/symlink claims) but state a verified benefit, e.g. "TAR.ZST is usually smaller and faster to create, and is commonly supported on Linux" if core confirms that, plus "ZIP is easier to open across platforms". If the benefit cannot be confirmed, say so plainly ("Choose ZIP unless the recipients use Linux").

**US-4-F2 (minor)** Server error and network error on folder uploads give no next step.
- Evidence: step 9. 401 now says "Check it in grab settings." but `Server returned 500 Internal Server Error.` and `Could not reach grab.home.lan:8443: connection refused.` are bare in terminal and notification, with no mention of whether to retry or check the address. The snip card has generic help (step 15), the folder path has none.
- Suggested fix: the notification body, which is the only feedback for the Dolphin path, gets a short second sentence (for example "Check the server address in grab settings, or run the upload again.") for non-401 failures.

**US-4-F3 (polish)** Not-configured notification has no way to open settings.
- Evidence: step 14. Text matches the core wording, but the notification has no "Open grab settings" action and the text does not name the command (the snip error help names `grab settings`).
- Suggested fix: add an action button on the notification, and/or mention the command in the CLI stderr line (the QML shows core status verbatim, so this may need a core change).

**US-4-F4 (polish)** At 200% text the terminal pane is cramped.
- Evidence: step 17 (11). The two-column Terminal/Notifications layout leaves a narrow terminal that breaks words and URLs, and the Copy button does not scale.
- Suggested fix: stack Terminal above Notifications when text is scaled, and scale the Copy button.

**US-4-F5 (polish)** Notifications stack across runs.
- Evidence: step 7. After tar.zst CLI, tar.zst Dolphin and zip CLI, the list showed three notifications until Clear. This is plausible Plasma behaviour and is cleared by Clear, so only a note.

## Pass-criteria checklist (requirements.md section 7, US-4)

- [~] Tester can explain the trade-off: partially (ZIP advantage clear, tar.zst advantage not stated). See F1.
- [x] Preview name matches the choice (`my-folder.zip` / `my-folder.tar.zst`).
- [x] Simulated output shows `archiving my-folder (tar.zst)…` and `my-folder.tar.zst`.
- [x] URL obtainable by copy in well under 10 s (terminal Copy, notification Copy link, already on clipboard).
- [x] With copyFailed, notification and terminal say the link was not copied and where to copy it from.
- [x] ZIP default; choosing tar.zst marks the draft dirty; value persisted across close and reopen.
- [x] Factual constraint: no UI text claims tar.zst preserves permissions or symlinks.
- [ ] Not tested: real Dolphin service menu, screen reader speech (only the live-region log was read), measured contrast ratios, real Plasma notification behaviour.

## Round 1 findings re-check

Round 1 report: design/ux-tests/round1/US-4.md; decisions: design/ux-tests/round1/fix-plan.md.

| ID | Round 1 issue | Status | Evidence |
|---|---|---|---|
| R1-07 | Generic help under any upload error: if address or token changed run `grab settings`, otherwise Retry; do not classify free text (US-4-F3) | FIXED for the snip error card; NOT FIXED for the folder path (the US-4 surface) | Snip card (09): "If the server address or token changed, run `grab settings` and fix it there. Otherwise choose Retry; your selection is kept." Folder CLI and notification for 500 and network errors (06 and step 9) show only the bare core sentence, with no next step, so US-4-F3 persists for those. 401 gained "Check it in grab settings." via R1-14. See F2 here. |
| R1-14 | Not-configured and 401 copy match core text | FIXED | Not-configured: `error: No server configured. Open grab settings to configure uploads.` in CLI (exit 2), Dolphin notification and snip refusal, ending with the required sentence (08). 401: `The server rejected the upload token. Check it in grab settings.` in CLI, notification, and Settings Test connection (also announced). |
| R1-15 | Factual tar.zst help, no permission/symlink claims, no jargon | FIXED (with a new friction) | Copy is exactly "TAR.ZST is a compressed archive commonly supported on Linux. ZIP is easier to open across platforms." No "Zstandard", "symlinks" or "Unix permissions" anywhere; search of the prototype finds none. New friction F1: no benefit of tar.zst is stated. |
| R1-17 | Folder simulation: slow/progress state, Clear clears notifications, one notification per run | FIXED | Slow with progress prints 25/50/75% on stderr; slow without progress prints "still uploading…"; Dolphin shows an "Uploading my-folder.zip…" notification replaced by the result. Clear empties terminal and notifications. Dolphin run no longer replays CLI output (terminal hidden). One notification is created per run (stacking across runs until Clear is noted in F5). |

Regressions found: none in the re-checked items or elsewhere in the US-4 flow. Round 1 F1 (not-configured wording), F2 (jargon), F4 (Dolphin simulation) and F5 (slow simulation) are resolved; F3 (failure next steps) is partly resolved (401 and snip only); F6 (Test connection button on the Files & archives footer) is unchanged and still minor.

## Screenshots
Under `design/ux-tests/round2/US-4/`: 02-tarzst-selected, 05-cli-tarzst, 06-cli-401, 07-slow-progress, 08-unconfigured, 09-snip-error, 10-dark-200-settings, 11-dark-200-folder.
