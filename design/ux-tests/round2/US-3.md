# US-3 (round 2) Set server and retention, configure shortcut

- Date: 2026-12-05
- Prototype: commit 7cc8fda (round 1 fixes applied)
- Browser: Chromium 147.0.7727.15 (Playwright), Linux; 1200x800 viewport
- Themes: light, dark (TLS failure with http:// URL); text size 200% (`scale=2`) in light
- Platforms: kde, windows, macos (Shortcut page)
- Input: keyboard only (Tab, Shift+Tab, Enter, arrows, Esc, typing) except prototype-panel selects used to choose simulated outcomes

## Result: PASS WITH FRICTION

The whole story can be completed by keyboard. The first viewport now shows Server URL, token and the footer actions. Failures are explained in a card directly above the footer, and the specific reason is announced. Remaining friction: the result card covers the form it refers to, repeated clamp announcements, a few semantic oddities (TLS error for an http:// URL, "server-enforced" shown before any test), and no OS-specific steps for Windows/macOS.

## First viewport, no scrolling (1200x800, first run, light)

Screenshots: `design/ux-tests/round2/US-3/01-first-viewport-1200x800.png` (product only, `dev=0`; the window is 720x640 centred) and `01b-first-viewport-with-proto-chrome.png` (with the prototype bar and panel).

Exactly visible, top to bottom: title bar "grab Settings" with close; sidebar (Upload selected, Files & archives, Capture, Shortcut); heading "Upload"; info banner "Set up your server to start uploading. You need its address and an access token."; "Uploads go to" row "Home server / HTTP(S) grab server / Live"; "Server URL" label with the empty field focused (placeholder `https://grab.example.lan`) and hint "The address of your grab server. https:// is added if you leave it out."; "Access token" label with an empty masked field, the "Show" and "Paste" buttons, and the hint "Stored in grab's config file, readable only by your user account. To create one, run `openssl rand -hex 32` and set the same value as GRAB_TOKEN on the server."; the "Retention" label and the top of the chip row, where the selected "Server default" chip and the 1/7/30/90-day chips are cut by the footer. Footer: "Enter a server address and token." and the disabled "Test connection", "Revert" and "Save". The retention spinbox, the capability cards and the "More providers" disclosure are below the fold.

## Steps and observations

| # | Action | Observation |
|---|---|---|
| 1 | Open `?config=empty#settings` | Focus is in Server URL. Footer "Enter a server address and token."; Test and Save are aria-disabled with a described-by reason ("Enter a valid server address and token first."). |
| 2 | Type `grab.example.lan`, Tab | Value becomes `https://grab.example.lan`; announced "Added https://". Focus moves to the token. |
| 3 | Type `http://files.example.com`, Tab | Warning "This connection is not encrypted. Your token and files can be read on the network." appears and is announced with that exact text. Not blocking. Encryption card later reads "Not encrypted (HTTP)". |
| 4 | Invalid input: `not a url`, `ftp://x.y` | Inline errors "The address can't contain spaces." and "Use an https:// or http:// address."; announced, followed by "1 problem". |
| 5 | Token: type a fake token, Tab to Show, Enter | Field is `type=password` by default. Show toggles to text, label becomes "Hide", aria-pressed=true; Enter again re-masks. Paste with the simulated clipboard fills 43 characters, announced "Pasted, 43 characters". How to create a token is in the always-visible hint under the field (`openssl rand -hex 32`, set as GRAB_TOKEN). |
| 6 | Test connection, 401 (Enter) | Button "Testing…", status "Contacting …", then a red card directly above the footer: "Connection test failed. The server rejected the upload token. Check it in grab settings." plus a generic paragraph. Announced with the specific reason. Focus stays on the button. |
| 7 | Test connection, TLS | Card "TLS handshake failed: the server's certificate is self-signed or its issuer is not trusted." and the generic paragraph about installing a CA and "grab has no option to skip certificate checks". When the URL was `http://`, the same TLS message still appeared (mock simplification, see F4). |
| 8 | Test connection, success | Footer "Connection works"; card with Default retention 30 days, Longest retention 365 days, Largest upload 512 MB. Hint changes to "days · this server allows up to 365"; Max file size card becomes "Up to 512 MB, reported by server". |
| 9 | Retention: chips are a radio group (arrows move between them), then the spinbutton | Spinbutton has accessible name "Retention", is full width and shows "Server default" untruncated. Typing 500 before any test shows "New uploads expire after 500 days (server-enforced)" with no warning (F3). After a test, typing 400 and Tab gives 365 and "Server allows at most 365 days." |
| 10 | ArrowUp x3 at 365 | The clamp message is announced again on each press (4 announcements total, F2). |
| 11 | Edit URL after a successful test | Footer becomes "Unsaved changes · Settings changed since last test" and is announced; the card gets a "Settings changed since last test" badge and the Max file size card reverts to "Not known yet". |
| 12 | Save (Enter) | Footer "Saved, not verified" with a "Test now" link; announced. The old success card stays on screen showing the previous URL (F5). |
| 13 | Esc with unsaved changes | Alertdialog (role=alertdialog, aria-modal=true) "Save your changes?" with Cancel / Discard / Save; focus starts on Save; Tab cycles inside; Esc cancels and returns focus to the previous field. Save with an incomplete draft keeps the window open, focuses the token field and announces "Enter the access token." |
| 14 | Revert (Enter) | Fields cleared to the saved (empty) values; "Reverted to the saved settings" announced; no confirmation. |
| 15 | Sidebar Down x3, Shortcut (KDE) | Intro "grab does not run in the background, so the key is set in KDE's System Settings", 3 numbered steps, read-only Command `grab snip` with Copy (announced "Copied", clipboard equals `grab snip`), Spectacle/Print Screen warning, "grab can't detect whether the shortcut is set", and a focusable disabled "Record a shortcut in grab" row. Test connection is hidden on this page; Revert and Save remain. |
| 16 | Platform windows / macos | "Recording a shortcut inside grab is planned for a later release. Until then, use your system's shortcut tool to run the command below." plus the same Command and Copy. No OS-specific steps (F6). |
| 17 | Dark theme | Warning, error card, hints, chips and focus rings are readable. |
| 18 | 200% text | No horizontal overflow. Show and Paste have a gap (8 px). Retention spinbox is wide enough for "Server default". Footer buttons stay visible. The first viewport shows only the banner, provider row and Server URL; token is below the fold (F7). With a result card open, the card covers most of the scroll area. |

Console: no errors or warnings; no non-local requests.

## Findings

### US-3-F1 (minor) Result card covers the form it refers to
- Evidence: `08-url-edit-after-test.png`, `04-test-tls.png`, `16-scale200-test-result.png`. The card is an overlay above the footer; at 800 px height it hides the token hint and retention controls, and at 200% it covers more than half of the content, clipping the capability cards.
- Expected: reading the result without losing the form. Actual: the user has to dismiss the card (focusable X) or scroll behind it.
- Fix: cap the card height (collapse the generic paragraph) or push content up (reserve space) instead of overlaying.

### US-3-F2 (minor) Clamp message is re-announced on every ArrowUp at the maximum
- Evidence: after typing 400 and Tab, 1 announcement of "Server allows at most 365 days."; three further ArrowUp presses gave 3 more (4 total).
- Expected: a single announcement for a given clamp. Fix: announce only when the value actually changes, or debounce.

### US-3-F3 (minor) Retention above the max is accepted silently before a test, and described as "server-enforced"
- Evidence: typing 500 before any test shows "New uploads expire after 500 days (server-enforced)" and the controller call log shows `retentionDays = 500`. The hint says only "(often 90)".
- Expected: do not claim server enforcement of an unverified value. Fix: "New uploads expire after 500 days; the server may shorten this" until tested.

### US-3-F4 (minor, prototype) TLS failure message for an `http://` URL
- Evidence: with `http://files.example.com` and the TLS scenario, the card says "TLS handshake failed". Real core would not produce that. Fix: choose the scenario text from the URL scheme in the mock.

### US-3-F5 (minor) A stale success card survives Save and contradicts the footer
- Evidence: `08-url-edit-after-test.png` and after Save: footer "Saved, not verified" (green check) while the card still says "Connected to grab.example.lan" for the old URL. The badge says it is stale, but the green check and card heading both read as success.
- Fix: dismiss or gray out the card when settings change, and use a neutral icon for "Saved, not verified".

### US-3-F6 (minor) Windows/macOS Shortcut page has no OS-specific steps
- Evidence: step 16. Honest about the plan; gives the command; gives no hint on which tool to use. Fix: one line per OS, or accept as is for planned platforms.

### US-3-F7 (polish) Token still below the fold at 200% text; Shortcut page intro touches the heading
- Evidence: `16-scale200-test-result.png` (first view at 200% shows Server URL only); `12-shortcut-kde.png` shows the intro paragraph directly under the "Shortcut" heading with no gap.
- Fix: acceptable at 200% (scrolling is expected); add heading margin on the Shortcut page.

### US-3-F8 (polish) Alt-key mnemonics did not move focus in Chromium
- Evidence: Alt+S, Alt+R did not move focus (the README says some browsers need Alt+Shift). Not verified in Firefox. Prototype-only browser limitation.

## Pass-criteria checklist (requirements.md section 7, US-3)

Not read in detail; graded against the story brief.

| Criterion | Result |
|---|---|
| https auto-prefix noticed | Pass |
| http:// public host warned, not blocked, announced with its own text | Pass |
| Token masked by default; reveal and hide; how to create a token findable | Pass |
| 401, TLS and success test outcomes distinct and announced | Pass |
| Retention server default, clamp above server max, understandable | Pass (F2, F3) |
| Stale test result after URL edit | Pass (footer and card) |
| Save announced; close guard; Revert | Pass |
| KDE shortcut: command copied equals `grab snip`; steps; Spectacle warning | Pass |
| Windows/macOS variant honest about status | Pass (F6) |
| Light, dark, 200% | Tested; no overflow |

Not tested: Firefox, reduce-motion, the `network` and `slow` test scenarios, the Save-failure scenario, real pointer-only flow, dark at 200%.

## Round 1 findings re-check

| ID | Round 1 issue | Status | Evidence |
|---|---|---|---|
| R1-01 | First viewport must show URL, token, Test/Save; providers into a collapsed disclosure | FIXED | `01-first-viewport-1200x800.png`: URL, token, Show/Paste, hint and footer visible. "Uploads go to" is a single live row. "More providers: S3, FTP, FTPS, SFTP (coming later)" is a button (tab stop) with aria-expanded=false, aria-controls set; expanding it shows S3/FTP/FTPS/SFTP, "Add profile" and the provider matrix. Capability cards sit below the form. The Retention chips are cut by the footer (acceptable). |
| R1-02 | Test result near the button; core status text announced; footer updates on stale | FIXED | Card sits directly above the footer. Announcement: "Connection test failed. The server rejected the upload token. Check it in grab settings." After a URL edit the footer reads "Unsaved changes · Settings changed since last test" and that is announced. Residual: F1 (card overlay) and F5 (card survives Save). |
| R1-09 | Retention field full width, accessible name, single clamp announcement | NOT FIXED (partly) | Width and name fixed: "Server default" shown untruncated (244 px, 506 px at 200%), aria-label "Retention". Clamp on typing is announced once, but ArrowUp at the maximum re-announces each time (4 total after 3 presses), the same behaviour round 1 flagged. |
| R1-10 | http:// warning announced with its own text | FIXED | Announcement log carries "This connection is not encrypted. Your token and files can be read on the network." (no "1 problem" for this warning). "1 problem" still follows true errors, which is correct. |
| R1-11 | Windows/macOS shortcut page says recording is planned and gives the interim command | FIXED | "Recording a shortcut inside grab is planned for a later release. Until then, use your system's shortcut tool to run the command below." with Command `grab snip` and Copy. (OS-specific steps still absent, F6, not required by the plan.) |
| R1-12 | 200% clipping of Show/Paste and spinbox; footer Test/Save on Shortcut | FIXED | At 200%: Show and Paste separated by 8 px; spinbox shows "Server default" fully; no horizontal overflow (scrollWidth equals clientWidth). On Capture and Shortcut pages Test connection is hidden; Save/Revert remain, and with an empty config Save is aria-disabled with the reason "Enter a valid server address and token first." |
| R1-13 | Disabled "coming later" groups focusable, aria-disabled, name and reason | FIXED | Focusable (tabindex 0, aria-disabled) with name and reason: S3/FTP/FTPS/SFTP ("... isn't available yet. It is planned for a later version."), Add profile, Default mode, Double-click to confirm, Show magnifier, and "Record a shortcut in grab. Unavailable, coming later." The Window mode button in Snip is aria-disabled with a described-by reason, tabindex -1 (not checked in this story). |
| R1-14 | Not-configured and 401 copy match core text | FIXED | Settings test 401: "The server rejected the upload token. Check it in grab settings." Same string in the CLI stderr, the Plasma notification and the snip error card (with the generic follow-up "If the server address or token changed, run grab settings..."). Not-configured notification: "No server configured. Open grab settings to configure uploads." |

Regressions: none found in the areas tested.

## Screenshots (`design/ux-tests/round2/US-3/`)

- 01-first-viewport-1200x800.png: first viewport, product only
- 01b-first-viewport-with-proto-chrome.png: same, with the prototype bar and panel
- 04-test-tls.png: TLS failure card above the footer
- 08-url-edit-after-test.png: "Settings changed since last test" on card and footer
- 10-close-guard.png: close guard
- 12-shortcut-kde.png: Shortcut page, KDE
- 14-dark-tls-http.png: dark theme, http:// URL, TLS failure
- 16-scale200-test-result.png: 200% text with the success card open
