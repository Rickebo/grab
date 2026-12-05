# US-5 Honest capabilities and accessibility sweep (round 2)

- Date: 2026-12-05
- Prototype: commit 7cc8fda (round 1 fixes applied)
- Browsers: Chromium (full sweep, Playwright build); Firefox 153.0 (smoke: Settings Tab order and disclosure, snip drag, folder run)
- Viewports: 1280x800 (main), 1200x800 (Settings first viewport), 640x400 at scale 2 and at DPR 2 (small screen plus 200% text)
- Themes: light and dark. Platforms: KDE, Windows, macOS. Text size 100% and 200%. Reduced motion (media emulation and the `motion=reduce` parameter).
- axe-core: not run (no local install found; nothing downloaded). Contrast was computed from computed styles and one pixel sample; no screen reader was used.

## Result: PASS WITH FRICTION

The capability story is honest and now well organised: the disclosure is a real tab stop with `aria-expanded`, its header names the four providers, the matrix lives inside it, and the "never deletes server files" statement is present twice. The remaining problems are cosmetic overlaps in the snip overlay at 200% text size (toolbar over the size readout, hint pill over the bottom handles) and a few polish items.

## Steps & observations

| # | Action | Observation |
|---|---|---|
| 1 | Opened #launcher, took an aria snapshot, pressed Tab 30 times | Landmarks and names are complete (banner, nav "Prototype surfaces", main region, complementary "Prototype controls"). Tab order: logo, 3 nav links, Theme, Prototype controls, 3 cards, 9 story links, then panel controls. Every stop has a 2 px solid #2563D9 outline. No console messages, no failed or non-local requests. Screenshot 01. |
| 2 | Opened #settings (`drawer=0`), aria snapshot | Window is a named group with a tablist "Settings pages", tabpanel "Upload", radiogroup "Retention presets", a single "Home server HTTP(S) grab server / Live" row and a "What this server supports" list. Token field is `type=password`. Screenshot 02. |
| 3 | Tab through Settings > Upload | Server URL, Token, Show, Paste, preset radio group (one stop), Retention spinbutton, "More providers: S3, FTP, FTPS, SFTP (coming later)" (aria-expanded=false), Test connection, Revert and Save (disabled, still focusable), then header. Order matches the visual order. Fewer/More days are not stops (spinbutton handles arrows). |
| 4 | Focused the disclosure and pressed Enter | aria-expanded becomes true, focus stays on the toggle, the controlled region (`more-providers`, hidden and display:none while collapsed) shows S3, FTP, FTPS, SFTP and "Add profile" as `group ... [disabled]` with names such as "S3. Unavailable. S3 isn't available yet. It is planned for a later version.", then a captioned table "What each provider supports" (5 providers x 8 rows, "grab deletes expired files: Never" in every column). The table is inside the controlled region. Space also toggles it in Firefox. The newly revealed content is below the fold; focus does not move and nothing announces that more content appeared (see F2). Screenshot 03. |
| 5 | Read Retention copy | "grab never deletes files on the server; the server removes expired uploads. Changing this affects new uploads only." plus the matrix row. Explained. |
| 6 | Other Settings pages (Files, Capture, Shortcut) | Capture: "grab uploads only when you press Enter or Upload. A single click or releasing the mouse never uploads." and "Available: Region, Display. Window capture: not available yet." The three Preferences rows are `[disabled]` groups named with reason and are now Tab stops. Shortcut has the same for "Record a shortcut in grab". Footer: Test connection is hidden on Shortcut, Revert and Save are disabled with a described reason ("There are no changes to save."). |
| 7 | Platform variants | Windows and macOS: Shortcut page says recording is planned for a later release and still gives the `grab snip` command; Folder page names "Explorer (planned)" / "Finder (planned)" and labels the notification "Windows/macOS notification (planned)". Residual Linux-only text: the Folder page footnote about `wl-copy` is shown on all platforms (F4). |
| 8 | #snip, Tab traversal and aria snapshot | Toolbar "Capture actions": Region (pressed), Display, Window (disabled, focusable, "Unavailable" badge plus visible reason text), Upload (disabled until a selection, "Enter" cap), Discard ("Esc" cap, hidden description "Closes without uploading. The screenshot is discarded."), Keyboard help; then the selection surface "grab screenshot selection"; then back to Region. Focus ring on buttons is 2 px white plus 5 px black shadow (visible over the screenshot). Live region `snip-live` announces "Screenshot captured. Drag or press an arrow key to select ...". Screenshot 04. |
| 9 | Dragged a selection, pressed F1 | Readout "400 x 250 at 300, 214" appears; hint line switches to "Enter uploads, Arrows move, Tab reaches the handles, Esc discards". F1 opens a dialog named "Keys"; focus moves to its Close button. |
| 10 | #folder: Tab, aria snapshot, Run grab upload | Controls named, terminal is a focusable `role=log`, notifications is a polite log. Link goes to stdout, progress to stderr, labelled. |
| 11 | Contrast, light and dark | Scan of all visible non-disabled text nodes on launcher, all four Settings pages (matrix open), Folder (after a run) and snip: no node below 4.5:1 (3:1 for large). Launcher "F6" key hint 6.2:1 light and 7.5:1 dark. Snip hint and readout are white on 80% black (worst case over white imagery about 12:1). The disabled Upload "Enter" cap measures about 4.2:1 (pixel sample). Window "Unavailable" badge text rgb(201,205,211) on near-black. Text over the screenshot overlay is legible in both themes, including over the bright file-manager area. |
| 12 | 200% text (Text size 200%), 1280x800 | Snip toolbar is one row, 8 to 1272 px, no overlapping buttons or clipped labels (R1-03). Settings reflows; Server URL, token, Show and Paste, spinbutton and footer all unclipped (no button has scrollWidth above clientWidth). Screenshot 06. Overlap found in the snip with a selection, see F1. |
| 13 | 640x400 at scale 2 and at DPR 2 | Toolbar collapses to icon-only buttons (accessible names kept: Region, Display, Window, Upload, Discard, Keyboard help) and fits the screen, no horizontal scroll. The toolbar then covers the selection readout (F1). |
| 14 | Help dialog at 200% and dark | Dialog is scrollable (overflow auto, its top at y=52, its bottom at y=784). Opening it focuses the Close button at the bottom, which scrolls the dialog so the heading and first rows are cut off at first sight (F3). Dialog background is 97% opaque; underlying hint text faintly shows through. Screenshot 08. |
| 15 | Reduced motion | With media emulation or `motion=reduce`, no element has a transition or animation; without it the same elements have 0.12 s transitions. |
| 16 | Firefox 153 | Settings Tab order identical; focus outlines 2 px; disclosure toggles with Space and shows the table; snip drag reaches "selected" state; Folder run prints stderr/stdout. First Tab from load lands on the scrollable tablist container (`settings-pages`), a Firefox behaviour for scrollable regions (F5). No console errors. |

## Findings

### US-5-F1 (minor) Snip overlay chrome covers the selection readout and bottom handles at 200% text
- Evidence: design/ux-tests/round2/US-5/07-snip-200-selection.png. At Text size 200% with a tall selection the toolbar is placed above it and sits directly on top of the "384 x 480 at 256, 204" readout, which is mostly hidden. The bottom hint pill (y 697 to 783) also overlaps the selection's bottom edge and the bottom-middle handle (y 720). At 640x400 the toolbar again covers the readout.
- Expected: no chrome over the selection's handles, readout stays readable, as the fix plan states for R1-03.
- Actual: toolbar and readout collide, hint pill overlaps the bottom handle. Toolbar itself does not overlap its own buttons and does not leave the screen.
- Suggested fix: move the readout next to the opposite side (or inside the selection) when the toolbar is above; hide or shrink the hint pill at large text when a selection exists.

### US-5-F2 (polish) Expanding "More providers" gives no cue that content appeared below
- Evidence: design/ux-tests/round2/US-5/03-settings-more.png. After Enter, the toggle shows expanded but its content starts below the sticky footer area in the 1280x800 window; no scroll, no live announcement.
- Expected: revealed content visible or announced.
- Suggested fix: scroll the first revealed row into view (keep focus on the toggle).

### US-5-F3 (polish) Keyboard help dialog opens scrolled to its bottom at 200%
- Evidence: design/ux-tests/round2/US-5/08-snip-help-dark-200.png. Focus goes to the Close button, which scrolls the overflowing dialog so the "Keys" heading is out of view. Scrolling up works.
- Suggested fix: focus the dialog heading or container first, or scrollIntoView with block "start" on open.

### US-5-F4 (polish) Linux-only wording on Windows and macOS
- Evidence: Folder page footnote "grab upload dir | wl-copy" is shown on Windows and macOS variants.
- Suggested fix: make the example platform-aware or label it "on Linux".

### US-5-F5 (polish, Firefox) Scrollable tablist is a Tab stop
- Evidence: in Firefox the first Tab in Settings lands on the `settings-pages` container before the tabs. Visible 2 px outline, but it is an extra stop with no role of its own. Same behaviour was recorded in round 1.
- Suggested fix: `tabindex="-1"` on scrollable containers that do not need keyboard scrolling.

### US-5-F6 (polish) Disabled-group activation is silent
- Evidence: pressing Enter or Space on a focused disabled group (Capture Preferences) produces no announcement; the reason is in the accessible name only. Acceptable because the name carries "Unavailable, coming later", but the Add-profile style "reason on activation" is not mirrored.

## Round 1 findings re-check

| ID | Topic | Status | Evidence |
|---|---|---|---|
| R1-01 | Settings Upload hierarchy, disclosure | FIXED | At 1200x800 with no interaction: Server URL y 317-349, token y 417-450, Test/Save y 693-725 (viewport 800 high), all in the first viewport; only one "Home server / Live" row is shown. "More providers: S3, FTP, FTPS, SFTP (coming later)" is a tab stop (button), `aria-expanded` false then true, `aria-controls` points to a hidden-while-collapsed region that contains the provider rows and the matrix table. Screenshot 05 and 03. |
| R1-03 | Snip toolbar at 200% and small screens | FIXED with a side effect (F1) | 200% at 1280x800: toolbar 8 to 1272 px, buttons contiguous, no overlap, no clipping; placed above the selection when below does not fit. 640x400: icon-only toolbar with names, 430 px wide, no horizontal scroll. Side effect: covers the readout and the hint pill overlaps bottom handles (F1). |
| R1-12 | 200% clipping of Show/Paste and spinbutton; footer on Shortcut | FIXED | At 200%: Show 139/139, Paste 101/101, retention 504/504 (scrollWidth/clientWidth), no overflowing button on the page; token row wraps buttons under the field. On Shortcut, Test connection is hidden and Revert/Save are disabled with "There are no changes to save." Screenshot 06. |
| R1-13 | Disabled groups focusable with aria-disabled | FIXED | Capture: Tab reaches "Default mode: Region. Unavailable, coming later.", "Double-click to confirm ...", "Show magnifier ..." (aria-disabled=true) before Revert/Save. Shortcut: "Record a shortcut in grab. Unavailable, coming later. ..." is a stop. Activation announces nothing (F6, polish). |
| R1-16 | Hint and key-cap contrast >= 4.5:1 | FIXED (disabled cap 4.2:1) | Launcher F6 hint 6.2:1 light, 7.5:1 dark (was 3.43:1 light). Snip hint/readout white on 80% black. Enabled key-caps white on near-black. Disabled Upload "Enter" cap about 4.2:1 (was 2.85:1); disabled text is exempt, so not a failure. |
| R1-18 | Plainer matrix wording | FIXED | Cells now read "Needs a public address", "5 GB per file", "Set by the server", "Made by the server", "One archive", "Never". Jargon ("single PUT", "public URL prefix") gone. |

Regressions: none against these six. New observations are F1 (overlap introduced by the new toolbar placement) and F3 (help dialog scroll), both minor or polish.

## Pass-criteria checklist (requirements.md section 7 US-5 and section 5)

- Every disabled item states why: PASS (Window mode, Upload without selection, Revert/Save, providers, Add profile, Capture preferences, Record shortcut).
- Nothing pretends to work: PASS.
- "grab never deletes server files" explained: PASS (Retention note on Upload page and the matrix row).
- "More providers (coming later)" disclosure: PASS (tab stop, aria-expanded, header names providers, matrix inside).
- Names and roles (A11Y-02): PASS (no unnamed controls in snapshots; icon-only toolbar keeps names).
- Tab order equals visual order (A11Y-03): PASS on all four surfaces.
- Focus visible, light and dark (A11Y-04): PASS (2 px blue on app surfaces, white plus black shadow on the snip overlay).
- Live-region announcements (A11Y-05): PASS for snip-live, settings-status, notifications; disabled-group activation silent (F6).
- Contrast, light and dark, text over overlay (A11Y-07): PASS (computed; no axe).
- 200% text (A11Y-08): PASS WITH FRICTION (no clipped or overlapping controls; readout and handle overlap F1).
- Not colour alone (A11Y-09): PASS.
- Reduced motion (A11Y-10): PASS.
- Windows/macOS variants: PASS with F4.
- Not tested: real screen reader, axe-core, high-contrast mode, WebKit, transition in the slow-upload indicator.

## Screenshots (design/ux-tests/round2/US-5/)

- 01-launcher.png, 02-settings.png, 03-settings-more.png (disclosure expanded), 04-snip-initial.png, 05-settings-1200x800.png, 06-settings-200.png, 07-snip-200-selection.png, 08-snip-help-dark-200.png
