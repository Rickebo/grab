# US-5 Honest capabilities and accessibility sweep

- Date: 2026-12-05
- Browsers: Chromium 147.0.7727.15 (full sweep); Firefox 153.0 (smoke: Tab order, focus outline, Settings matrix, Test connection announcement)
- Viewports: 1280x800 (main), 1200x800 (hierarchy check), 640x400 at DPR 2 (200% browser-zoom emulation), prototype Text size 200%
- Themes: light and dark (focus ring, contrast, snip overlay); platforms: KDE, Windows, macOS
- axe-core: not run (a quick filesystem search found no local axe-core install; nothing was downloaded). Manual checks only.

## Result: PASS WITH FRICTION

Honesty is strong. Every disabled item has a visible "Coming later"/"Unavailable" label plus a spoken reason, and the
provider matrix states "grab deletes expired files: Never". The material defects are the snip toolbar at 200% text size
(overlap and clipping, A11Y-08 fails) and the Settings Upload visual hierarchy.

## Steps & observations

| # | Action | Observation |
|---|---|---|
| 1 | Loaded all four routes, took aria snapshots | Landmarks (banner, nav "Prototype surfaces", main, complementary), tablist/tabs/tabpanel, radiogroups, toolbar, status regions all named. No unnamed control found. Icon-only buttons have names: "Keyboard help", "Fewer days", "More days", "Close window". Tooltips not verified. |
| 2 | Settings > Upload at 1200x800 (01 screenshot) | See SD-F1. Profile row + 5 provider rows + compare link use ~280 px of the ~450 px scroll area. Server URL visible, Access token clipped at the fold. Test/Save/Revert are in a sticky footer and always visible. |
| 3 | Clicked disabled "Add profile" and disabled "S3" radio | Both stay focusable/clickable and announce why: "More than one profile is planned for a later version." / "S3 isn't available yet. It is planned for a later version." Disabled but discoverable. |
| 4 | Opened "Compare what each provider supports" | Toggle (aria-expanded=true) shows a table, 5 providers x 8 rows. FTP: encrypted transport "No". Retention set by grab: only HTTP(S) "Yes". "grab deletes expired files: Never" in all columns. Table is far taller than the window and pushes Server URL/token off screen. |
| 5 | Read Retention copy | "grab never deletes files on the server; the server removes expired uploads. Changing this affects new uploads only." Present on Upload page and in the matrix. |
| 6 | Capture page | Three "Preferences" rows (Default mode, Double-click to confirm, Show magnifier) are role=group, disabled, named "...Unavailable, coming later." with a section note "These options are planned. Today the behavior is fixed as shown." Honest. They are not Tab stops (text only), so only screen-reader browse mode or reading finds them. |
| 7 | Shortcut page KDE / Windows / macOS | "Record a shortcut in grab" disabled with "Coming later". Windows/macOS say "grab for Windows is planned" and "Not available yet on this system", and the Command is still offered. Honest. |
| 8 | Snip overlay | "Window / Unavailable" button disabled with visible badge and the sentence "Window capture isn't available on this system yet. Region and Display work." Upload disabled until a selection exists. |
| 9 | Tab order, all surfaces, light and dark | See Tab order below. Focus ring present on every stop. |
| 10 | Test connection, edit, Save | Live announcements: "Contacting grab.home.lan...", "Connection works", "Saved, not verified". Regions: snip-live, server-url-msg, token-msg, settings-status, notifications all aria-live=polite. |
| 11 | Computed text contrast (light/dark) | All visible, non-disabled text >= 5.0:1 except the launcher "F6" hint 3.43:1 light / 4.60:1 dark (12 px, opacity .75). Disabled labels 3.7 to 3.9:1 (Upload, Save, Revert, Add profile), "Enter" key hint on disabled Upload 2.85:1 (>= 2:1 disabled rule). |
| 12 | Snip overlay over screenshot, light and dark | Toolbar and hint pill are dark translucent chrome with white text, identical in both themes, legible over the bright image areas. Selection readout is white on black. |
| 13 | 200% (a: Text size 200% at 1280x800; b: 640x400 at DPR 2) | Settings reflows and scrolls, footer stays visible (OK). Folder and launcher OK. Snip toolbar overlaps (a) / overflows off-screen (b). See SD-F2. |
| 14 | Reduced motion (emulated media) | Normal: 41 elements with 0.12 s transitions. Reduced: 0 elements with any transition/animation. Passes A11Y-10 for the surfaces tested (slow-upload indeterminate indicator not checked here). |
| 15 | Firefox | Same tab order and 2 px focus outlines; Settings/matrix/Test announcement work. No console errors. In Firefox the first Tab lands on the tablist. |
| 16 | Console/network | No console messages and no non-local requests in Chromium or Firefox. |

### Tab order (Chromium, same in light and dark)

- Launcher: logo link, Snip overlay, Settings, Folder upload, Theme, Prototype controls, 3 cards, 9 story links, then the panel controls.
- Snip: Region, Display, Window (disabled, still focusable), Upload (disabled, still focusable), Cancel, Keyboard help, selection area ("grab screenshot selection"), then back to Region. Matches visual order.
- Settings > Upload: (tab selected on load) Add profile, HTTP(S) radio, Compare link, Server URL, Access token, Show, Paste, retention preset radio, retention spinbutton, Test connection, Revert, Save (disabled ones focusable), then panel, then header links. Matches visual order. Header links come last because focus starts inside the window.
- Folder: logo, 3 nav links, Theme, Prototype controls, Settings > Files & archives link, Run grab upload, Run Dolphin, Run grab snip, Clear, terminal (role=log, focusable), panel.
- Focus rings: 2 px solid #2563D9 (light) and #6EA1FF (dark), both >= 3:1 on their backgrounds. Snip uses a white 2 px ring with a 5 px black shadow (double stroke), visible over the screenshot. The snip selection area shows a 3 px white frame while focused.

## Findings

### US-5-F1 (minor) Settings Upload: unavailable options dominate the first viewport
- Evidence: 01-settings-1200x800.png, 02-matrix.png, 08-settings-200pct.png. At 1200x800, rows "Profile / Add profile / Coming later" plus the provider list (1 live + 4 "Coming later") occupy about 280 of 450 px of content. Server URL is visible; Access token is cut by the sticky footer; Test/Save are visible (sticky). Expanding the matrix pushes Server URL and token entirely below the fold. At 200% the first screen shows only profile and providers.
- Expected: required fields (address, token) and Test/Save first; future items secondary.
- Actual: Partially confirmed. Test/Save stay visible, the address is visible at 100%, but the token is at the fold and at 200% or with the matrix open both fields are below it.
- Suggested fix: keep one live "HTTP(S) grab server" row, move S3/FTP/FTPS/SFTP and "Add profile" into a collapsed "More providers (coming later)" disclosure (collapsed by default, same honest copy, matrix link inside). That keeps the honesty: a single visible line "S3, FTP, FTPS and SFTP are planned" plus the disclosure remains discoverable by keyboard and screen reader. Place the matrix as a dialog/side sheet or collapsed section below the form rather than inline between providers and fields. Verdict: collapsing preserves honesty as long as the collapsed header names the providers and says "coming later", and the disclosure control has a tab stop and aria-expanded.

### US-5-F2 (major) Snip toolbar overlaps and clips at 200% text size (A11Y-08 fail)
- Evidence: 07-snip-200pct.png (Text size 200%): "Unavailable" badge overlaps "Upload", the "Enter" key hint overlaps "Cancel" and "Esc" collides with the help icon. In 640x400 at DPR 2 the toolbar runs off the right edge (Upload/Cancel/Help not visible) and the hint pill wraps behind the clipped edge; overflow checks: snip-upload scrollWidth 111 > 93, snip-cancel 79 > 71.
- Expected: no clipped or overlapping text; toolbar wraps or collapses.
- Actual: overlapping text and controls off-screen, including the primary Upload and Cancel.
- Suggested fix: allow the toolbar to wrap onto two rows or hide key hints and the "Unavailable" badge text into a tooltip at large text; cap toolbar to the viewport.

### US-5-F3 (minor) Settings Upload at 200%: Access token field and buttons clip
- Evidence: scale=2 at 1280x800: token input scrollWidth 696 > 343 (expected for a long string), but "Show"/"Paste" buttons clip (105 > 96, 75 > 72) and the retention spinbutton clips (243 > 237).
- Suggested fix: let the token row wrap (buttons under the field) and widen the spinbutton.

### US-5-F4 (minor) Capture "Preferences" rows and other disabled groups are not keyboard-focusable
- Evidence: Tab order on Capture and Shortcut pages skips the disabled groups; unlike Add profile and the Window mode button, they are visible only to browse-mode readers. They do carry "Unavailable, coming later" in their accessible name.
- Suggested fix: acceptable as is since the section intro says they are planned; optionally add tabindex=0 for consistency with the other disabled items.

### US-5-F5 (polish) Low-contrast secondary text
- Launcher "F6" hint 3.43:1 in light (12 px text). Disabled Upload "Enter" hint 2.85:1. Disabled labels 3.7 to 3.9:1 (above the 2:1 disabled floor but below 4.5:1; the reason text next to them is fine).
- Suggested fix: raise the F6 hint to full opacity (textMuted).

### US-5-F6 (polish) Matrix is a long inline table and the provider radios stay selectable-looking
- The disabled S3/FTP radios still render as normal radio circles with grey text; the "Coming later" badge makes this unambiguous, so no honesty problem. The matrix cell "5 GiB single PUT" and "Needs public URL prefix" are jargon for the intended audience; minor.

## Pass-criteria checklist (requirements.md section 7 US-5 and A11Y)

- Every disabled item states why: PASS (Add profile, S3/FTP/FTPS/SFTP, Window mode, Upload w/o selection, Revert/Save "There are no changes to save", Capture prefs, Record shortcut).
- Nothing pretends to work: PASS (no control found that looks active but does nothing; disabled controls announce reasons on click).
- grab never deletes server files explained: PASS (Upload page and matrix row "grab deletes expired files: Never").
- A11Y-02 names: PASS (no unnamed controls; tooltips on icon buttons not verified).
- A11Y-03 tab order equals visual order: PASS (Settings Upload, snip toolbar).
- A11Y-04 focus ring visible and >= 3:1 in light and dark: PASS for all stops on 4 surfaces; mouse-press suppression not tested.
- A11Y-05 announcements: PASS for test connection, save and disabled-reason clicks; upload/copy failure announcements are covered by other stories.
- A11Y-07 contrast: PASS with polish items (F5). Overlay text over screenshot is legible.
- A11Y-08 200% text: FAIL for snip toolbar (F2); Settings scrolls and footer visible; minor clipping F3.
- A11Y-09 not colour alone: PASS (Live/Coming later have text labels).
- A11Y-10 reduced motion: PASS (0 transitions/animations); slow-upload indicator not inspected.
- Not tested: real screen reader, axe-core, high-contrast mode, Safari/WebKit.

## Screenshots (`design/ux-tests/round1/US-5/`)

- 01-settings-1200x800.png: Settings > Upload first viewport at 1200x800
- 02-matrix.png: provider capability matrix expanded
- 04-snip-light.png, 04-snip-dark.png: snip overlay, light and dark
- 05-windows-shortcut.png: Shortcut page, Windows (planned)
- 06-snip-focus-app.png: snip overlay with focus ring on the app frame
- 07-snip-200pct.png: snip toolbar at text size 200% (overlap)
- 08-settings-200pct.png: Settings > Upload at text size 200%
