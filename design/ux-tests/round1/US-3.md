# US-3 Set server and retention, configure shortcut

- Date: 2026-12-05
- Browser: Chromium 147.0.7727.15 (Playwright), Linux; 1280x800 (plus 1200x800 for the first-viewport check)
- Themes: light, dark (TLS failure and shortcut page); 200% text size (`scale=2`) in light and dark
- Platforms simulated: kde, windows, macos (Shortcut page)

## Result: PASS WITH FRICTION

The story is completable by keyboard alone, and the messaging is honest. Frictions: the first viewport hides the token field; failure guidance sits below the fold while focus stays on the button and the footer says only "Connection test failed"; the failure advice is generic rather than specific to 401 vs TLS vs network.

## Steps and observations

| # | Action (keys) | Observation |
|---|---|---|
| 1 | Open `?config=empty#settings` | Focus lands in Server URL. Info banner "Set up your server to start uploading. You need its address and an access token." Test connection and Save are aria-disabled; footer status says "Enter a server address and token." |
| 2 | Type `grab.example.com`, Tab | Field gets hint "Added https://" (info icon) on blur. Hint text under the field already says "https:// is added if you leave it out." |
| 3 | Back, select all, type `http://files.example.org:8080`, Tab | Warning "This connection is not encrypted. Your token and files can be read on the network." Shown with warning icon; announced ("1 problem" appears in announcements, which is an odd wording for a warning). Not blocking. Encryption card later shows "Not encrypted (HTTP)". |
| 4 | Tab to token, type | Password-masked. Tab to Show, Enter: input becomes text, button label "Hide", aria-pressed=true. Enter again re-masks. Help text under the field: "To create one, run `openssl rand -hex 32` and set the same value as GRAB_TOKEN on the server." Findable and actionable. |
| 5 | Test connection with 401 (Enter) | Button becomes "Testing…" (aria-disabled), status "Contacting grab.example.com…", then footer "Connection test failed" (announced). Details card ("401 Unauthorized: token rejected." + guidance) is at y=906 in an 800px viewport, below the fold. Focus remains on the button. |
| 6 | Test with TLS failure | Card: "TLS handshake failed: the server's certificate is self-signed or its issuer is not trusted." + the same generic paragraph: install your CA cert in the system trust store; "grab has no option to skip certificate checks". Actionable and honest, but no OS-specific step, and the same paragraph is shown for 401 and for connection refused. |
| 7 | Test with success | "Connection works"; card "Connected to grab.example.com. Default retention 30 days, Longest retention 365 days, Largest upload 512 MB". Retention hint changes to "days · this server allows up to 365". |
| 8 | Retention: type 400, Tab | Clamped to 365 and announced "Server allows at most 365 days." ArrowUp at 365 stays 365 (announced again); ArrowDown steps down. Empty/0 shows the text "Server def" truncated in a narrow spinbutton. Never-deletes note ("grab never deletes files on the server...") visible under retention. |
| 9 | Edit URL after test (add "x") | The card shows "Settings changed since last test" (marked stale); restoring the original value removes the marker. Footer still says "Connection works" while the card is stale (minor inconsistency). |
| 10 | Save (Enter) | Status "Saved", announced. Focus stays on Save. |
| 11 | Edit URL, press Esc | Close guard appears: "Save your changes? You have unsaved changes. Closing without saving discards them." Buttons Cancel / Discard / Save; initial focus on Save; Tab cycles Cancel, Discard, Save and wraps (trapped). Esc in the guard cancels and returns focus to the previous field. Discard closes Settings and moves focus to "Open Settings again". |
| 12 | Revert (Enter) | "Reverted to the saved settings"; the draft is restored and the stale marker removed. No confirmation (acceptable). |
| 13 | Sidebar: Down x3 from Upload | Arrow keys switch pages. Shortcut page (KDE): intro "grab does not run in the background, so the key is set in KDE's System Settings", 3 numbered steps (Keyboard > Shortcuts > Add New > Command or Script; paste; Add custom shortcut, press Print Screen), read-only Command field `grab snip` with a Copy button, warning "Print Screen is used by Spectacle on a fresh install; change that entry first.", note "grab can't detect whether the shortcut is set." and a disabled "Record a shortcut in grab - Coming later". |
| 14 | Tab, Enter on Copy | Simulated clipboard = `grab snip`; button text "Copied"; announced. The Command input is labelled "Command". |
| 15 | Platform windows / macos | The same page layout; the instructions collapse to "grab for Windows (macOS) is planned. Until it can record a shortcut here, bind the command below with your system's shortcut tool." No platform-specific steps, no Spectacle warning. Honest about status, but the user gets no how-to. |
| 16 | Dark theme | Warning, error card, hints and status all readable; focus rings visible. |
| 17 | 200% | No horizontal overflow (scrollWidth 1280). Test/Revert/Save remain in the footer and visible. Show and Paste buttons touch each other ("ShowPaste" with no gap). The visible area is mostly empty of the URL/token context; heavy scrolling in the content area. |

Console: no errors or warnings; no non-local requests.

## Findings

### US-3-F1 (major) First viewport hides the token; the providers list and disabled actions push the form down
- Evidence: `09-first-viewport-1200x800.png`. At 1200x800 (first run), Server URL starts at y=641 and is cut by the footer (bottom of the content ends about y=680); the token is at y=741, completely hidden. Test connection and Save are visible (footer) but disabled. Above the fold: the banner, "Profile / Home server / Add profile (Coming later)", and the 5-row "Where uploads go" list with four "Coming later" providers and a "Compare" link.
- Expected: server address and token visible on first view. Actual: roughly 540 px (about 70% of the viewport) is taken by future-feature UI. Cost: keyboard users are fine because Server URL has initial focus (one Tab to token, the page scrolls automatically); a mouse user must scroll once (about 200 to 250 px) to see the token, and then the Retention section is another scroll away. At 200% it is worse (`16-zoom200-tested.png`: the provider list is still first).
- Fix: collapse the provider list to a single line ("HTTP(S) grab server; more providers coming later" with a disclosure), or move it and the profile row below the credentials; drop "Add profile" until it works.

### US-3-F2 (major) Test connection failure details are below the fold and not announced; focus stays on the button
- Evidence: `05b-test-401-detail.png`, `06b-test-tls-detail.png`; result card top y=906 at 800px. Footer and live region only say "Connection test failed".
- Expected: after a failure, the reason is visible or announced ("TLS handshake failed...") and the user knows where to look. Actual: a screen-reader user hears only "Connection test failed"; a sighted user sees a red footer and must scroll to find the reason.
- Fix: put the specific reason in the footer status/announcement (or scroll the card into view and link to it with aria-describedby), and keep focus where it is.

### US-3-F3 (minor) Failure guidance is generic, one paragraph for every failure
- Evidence: the 401, TLS and refused-connection cards all end with the same text: "Check that the address is right and the server is running, that the token is current, and for HTTPS with your own certificate authority...". The 401 card does not say where to get a token (the hint is far up the page).
- Expected: guidance specific to the cause. TLS: how to install a CA (per OS) is the only real fix, and it correctly states there is no skip option. 401: "Check the token matches GRAB_TOKEN on the server". Network: check address/port.
- Fix: per-error advice (one or two lines), and link to the token help for 401.

### US-3-F4 (minor) Retention spinbutton shows truncated "Server def" and the default is value 0
- Evidence: `03-http-public.png`. The spinbutton field is too narrow for its text and ArrowUp/Down from the "default" state is ambiguous; no accessible name (name empty in the DOM; the visible label is "Retention"). The 365 clamp message is clear, but ArrowUp at max re-announces the same message each time.
- Fix: widen the field or show "Default"; give it aria-label "Retention in days"; debounce the repeated announcement.

### US-3-F5 (minor) Stale marking is only on the card, the footer still says "Connection works"
- Evidence: `10-after-url-edit.png`. After editing the URL, the card shows "Settings changed since last test" (good) but the footer status still reads "Connection works", and Save remains enabled (acceptable).
- Fix: clear or change the footer to "Not tested since you changed the settings".

### US-3-F6 (minor) "1 problem" announcement for the HTTP warning
- Evidence: announcements log shows "1 problem" after the http:// warning, repeated on re-entry; the warning text itself is in a non-live element.
- Fix: announce the warning text itself and distinguish warning from error.

### US-3-F7 (minor) Windows/macOS Shortcut pages give no steps
- Evidence: both only say "bind the command below with your system's shortcut tool". The user would need to know how. The KDE page's Print Screen guidance does not carry over.
- Fix: a short 2-line tip per OS (Windows: AutoHotkey or a shortcut on a .lnk; macOS: Shortcuts app / System Settings > Keyboard), or say these platforms are not yet supported.

### US-3-F8 (polish) 200% zoom: Show and Paste buttons touch; footer shows Test/Save on the Shortcut page
- Evidence: `16-zoom200-tested.png`: "ShowPaste" with no gap. On the Shortcut page the footer still shows Test connection / Revert / Save which are unrelated to that page.
- Fix: add a flex gap or wrap the buttons; hide the footer actions on the Shortcut page or label them as applying to the Upload page.

### US-3-F9 (polish) Close guard: initial focus on Save and tab order Cancel, Discard, Save
- Evidence: step 11. Safe default (Save), but the Tab order starts at Cancel when pressing Tab from Save (wraps). No role/aria-modal was found on the container via DOM inspection (not verified in the accessibility tree), so the dialog may not be announced as a dialog; the announcement log does carry the text.
- Fix: confirm role="alertdialog" and aria-modal.

## Pass-criteria checklist (requirements.md section 7, US-3)

| Criterion | Result |
|---|---|
| https auto-prefix noticed | Pass ("Added https://" on blur; hint text above) |
| Token masked by default; reveal and hide | Pass |
| Test success card shows reported limits | Pass (default 30, max 365, 512 MB) |
| Clamp message understandable | Pass ("Server allows at most 365 days.") |
| Never-deletes note seen | Pass |
| "Saved" announced | Pass |
| Call log: property writes only on Test/Save, then one `testConnection()`/`save()` | Pass on Test: writes then one `testConnection()` (not exhaustively checked after Save) |
| Copied text equals `grab snip` | Pass |
| Tester can state how to bind Print without guessing (KDE) | Pass, with the Spectacle warning |
| S3/FTP/SFTP understood as "coming later" | Pass (but see F1: they take over the first screen) |
| Light, dark and 200% | Tested; no horizontal overflow, small crowding (F8) |

Not tested: a real pointer-only flow, Firefox, reduce-motion, the `network` and `slow` test scenarios in dark/200%, Save failure scenario.

## Screenshots (`design/ux-tests/round1/US-3/`)

- 03-http-public.png: http:// warning, empty token, retention "Server default"
- 05b-test-401-detail.png: Test connection 401 result card (below the fold)
- 06b-test-tls-detail.png: Test connection TLS failure card
- 09-first-viewport-1200x800.png: first viewport at 1200x800 (token hidden)
- 10-after-url-edit.png: "Settings changed since last test" marker
- 11-close-guard.png: "Save your changes?" close guard
- 12-shortcut-kde.png: Shortcut page, KDE
- 14-dark-tls.png: dark theme, TLS failure
- 16-zoom200-tested.png: text size 200%, Show/Paste touching
