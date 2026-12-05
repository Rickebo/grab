# Settings window and upload profiles: discovery

Scope: `SettingsWindow.qml` (module Grab). Sources: brief.md, core.md, status.md (contract questions 6-9 still unanswered by Codex; this doc marks assumptions as **[ASSUMED]**).

Legend: **LIVE** = functional in v1. **SOON** = visible, disabled, labelled "Coming later". **OMIT** = not shown.

---
## 1. Information architecture

### 1.1 Navigation decision
Single window, ~640x560 default, min 560x480, **left sidebar with 4 pages** (not one long scroll). Reasons: the live field count is small (about 10), but SOON providers and a profile list need room; a sidebar maps cleanly to Windows/macOS later; each page fits without scrolling at default size. Pages swap in a `StackLayout`; the **Save/Test footer bar is shared and always visible** (not per page) because Save applies to the whole draft.

Sidebar (keyboard: Up/Down moves between items, Ctrl+1..4 jump):
1. **Upload** (default page on first run; contains profile + test)
2. **Files and archives**
3. **Capture**
4. **Shortcut**

Rejected: tabs (poor with 4+ and future growth), single scroll (hides the Test button relationship and makes the dirty bar ambiguous), wizard (too heavy for a "quick workflow" tool; but the first-run state on page 1 acts as a mini guided setup, see 4.1).

### 1.2 Page contents and availability

| Page | Item | Status v1 | Notes |
|---|---|---|---|
| Upload | Profile selector (single profile "Home server") | LIVE (one profile) | Multi-profile list = SOON; show a disabled "Add profile" button with tooltip "Multiple profiles coming later". Contract has exactly one profile. |
| Upload | Provider type picker (HTTP(S) / S3 / FTP / FTPS / SFTP) | HTTP LIVE; others SOON | Segmented list; SOON entries are disabled and carry a "Soon" badge, selectable for **read-only preview of their fields** is OMIT (avoid fake forms); instead show a one-line description and capability row. |
| Upload | Server URL, Token | LIVE | |
| Upload | Retention (days) | LIVE | Shown only when provider capability `serverRetention` = true. |
| Upload | Capabilities strip for the selected provider | LIVE | See section 3. |
| Upload | Test connection + result panel | LIVE | |
| Files and archives | Directory archive format (ZIP / tar.zst) | LIVE | |
| Files and archives | Archive compression level, exclude patterns, follow symlinks | OMIT | Not in contract; revisit. |
| Capture | Default capture mode (Region / Full display / Active window) | LIVE if core exposes it **[GAP G9]**; otherwise SOON | Window pick incl. covered windows: SOON/capability dependent. |
| Capture | After selecting a region: "Upload immediately on Enter/confirm" vs "Show preview, then confirm" | SOON | Brief demands explicit action to avoid accidental uploads; v1 behavior is fixed: upload only on explicit confirm. Show it as read-only text, not a toggle. |
| Capture | Copy URL to clipboard after upload | LIVE if exposed **[GAP G9]**; v1 default ON | If not exposed: show as fixed statement "The link is always copied." |
| Capture | Remember last region, show dimensions, magnifier | SOON | Not in contract. |
| Capture | Image format (PNG default) | OMIT | |
| Shortcut | Command to copy (`grab snip`), instructions, "Open KDE shortcut settings" | LIVE (KDE) | |
| Shortcut | In-app recorder | SOON (Windows/macOS) | On Linux show recorder row disabled with reason "Global shortcuts are managed by KDE System Settings". |
| General | History, notifications, autostart, theme, language | OMIT | No resident process; follow system theme. |

Footer (all pages): left = status line (`Accessible.role: StaticText`, live region); right = **Test connection**, **Revert**, **Save** (Save is the default button; Esc closes window with unsaved-changes guard).

### 1.3 "Visibly unavailable" rules
- Disabled control + reason text that is always visible (not only in a tooltip, tooltips are not keyboard-reachable). Pattern: `Coming later` pill next to the label; description line below states what it will do.
- Disabled items remain in tab order only if they carry information via Accessible.description; otherwise `activeFocusOnTab: false`. Decision: SOON provider entries **are focusable** (screen reader announces "S3, unavailable, coming later") but not activatable.
- Never show a fake working form for SOON providers.

---
## 2. Field specs

### 2.1 HTTP(S) profile (LIVE)

| Field | Label | Control | Maps to | Default | Help text (always visible, 1-2 lines) | Validation |
|---|---|---|---|---|---|---|
| Profile name | Name | TextField | (SOON, fixed "Home server") | "Home server" | "Shown in notifications and the CLI (`--profile`)." | OMIT in v1 (single profile); show as static text. |
| Server URL | Server URL | TextField, `inputMethodHints: ImhUrlCharactersOnly\|ImhNoPredictiveText`, placeholder `https://grab.example.com` | `serverUrl` | empty | "Base address of your grab server. Uploads go to this server and the share link is built from it." | See 2.1.1 |
| Token | Access token | TextField `echoMode: Password` + trailing "Show" toggle button (`Accessible.name: "Show token"`/"Hide token") + "Paste" button | `token` | empty | "Secret that authorises uploads. Create it on the server (`grab-server token create`) **[ASSUMED command name; confirm with Codex]**. Stored in your system keyring, never written to logs." | See 2.1.2 |
| Retention | Keep uploads for | SpinBox 0..N + unit "days"; 0 shown as the text "Server default" (custom `textFromValue`) | `retentionDays` | 0 | "How long the server keeps new uploads before it deletes them. 0 means the server decides (currently {serverInfo.defaultRetentionDays} days when known). **grab on this computer never deletes files on the server**; expired files are removed by the server only." | integer 0..max; max = `serverInfo.maxRetentionDays` if known else 3650. Out of range -> clamp + inline message "Server allows at most N days." |
| Archive format | Directory archive | RadioButtons (see page 2) | `archiveFormat` | `zip` | see 2.4 | enum |

Retention extras: presets row of quick chips (Server default, 1 day, 7 days, 30 days, 90 days) bound to the same SpinBox; chips are `RadioButton`-like, keyboard reachable. The retention block also prints a **derived sentence** updated live: "New uploads will expire after 7 days (server-enforced)." or "New uploads follow the server default." This sentence is the Accessible.description of the SpinBox.

#### 2.1.1 URL validation (client-side, local, instant, debounced 300 ms; blur validates immediately)
- Trim whitespace. Scheme required: `https://` or `http://`. If the user types `host.example.com` without scheme: accept and auto-prefix `https://` on blur with a note "Added https://".
- Must have non-empty host. Reject userinfo (`user:pass@`) with "Put the token in the token field, not the URL."
- Strip trailing `/`. Keep path prefix (reverse proxy under `/grab`).
- `http://` to a non-loopback, non-RFC1918 host: **warning (not error)**: "This connection is not encrypted. Your token and files can be read on the network." Allowed because homelab; stays visible.
- Query/fragment: error "Remove everything after the address (? or #)."
- Errors appear below the field, `color: error`, plus icon (not color-only), and set `Accessible.description` to the message. Invalid field gets `border` + `aria-invalid` analogue (QML: include "invalid:" in Accessible.description).

#### 2.1.2 Token handling
- Control masked by default; reveal toggle is a per-session UI state, auto re-masks after 30 s and on window blur-close. Reveal never persists.
- Never logged, never in status text, never in error messages, not in Accessible.name/description (announce "token set, hidden" only).
- Clipboard "Paste" button trims whitespace/newlines (common copy artefact) and shows "Pasted, N characters" (never the value).
- Validation: non-empty required for Test/Save of an HTTP profile; no format enforcement beyond: no whitespace inside, <= 512 chars. If core answers G6 with `tokenStored`: when true and field untouched, show placeholder "Saved token (hidden)" and "Replace" button, and send token only if replaced; "Remove token" is a secondary destructive action with confirm.
- Autocomplete off. `Qt.inputMethodHints: ImhSensitiveData | ImhHiddenText | ImhNoPredictiveText`.

### 2.2 Sketch: S3 (SOON)
Fields: Endpoint URL (custom, for MinIO/Garage), Region, Bucket, Key prefix, Access key ID, Secret access key (masked), Path-style addressing (toggle, default on for custom endpoint), Public base URL (for share links) or "Presigned URL, valid for [1h..7d]". Retention: **no server-side retention from the client**; honest copy: "Expiry is managed by a bucket lifecycle rule on your side. grab cannot set it." Max size: 5 GiB single PUT, larger needs multipart (core decision). Directory upload: via archive only.
Validation: bucket DNS-label rules; endpoint like HTTP URL rules; region non-empty when endpoint is AWS.

### 2.3 Sketch: FTP / FTPS / SFTP (SOON)
Common: Host, Port (21 / 21 / 22), Username, Remote directory, Public URL prefix (required: FTP has no share URL, so link = prefix + filename; help: "Where the files are reachable on the web, e.g. https://files.example.com/shots/").
- FTP: Password (masked). Warning banner: "Plain FTP sends the password unencrypted. Use FTPS or SFTP if possible."
- FTPS: Password, Mode (Explicit TLS default / Implicit), Verify certificate (default on; turning off needs confirm and a persistent warning chip).
- SFTP: Auth (Password | Private key file), Key file picker, Key passphrase (masked), Host key policy: first use "Trust and remember fingerprint" with fingerprint shown in a confirm dialog (accessible text, SHA256), later mismatch = hard error.
No retention (no server support). Directory upload: archive; native directory tree upload = no in v1.

### 2.4 Directory archive format (page "Files and archives", LIVE)
Radio group, label "Archive format for directories":
- **ZIP** (default): "Opens everywhere, including Windows and macOS without extra software. Larger than tar.zst for many small files."
- **tar.zst**: "Smaller and faster to create. Needs zstd support to open on Windows/macOS (7-Zip, recent Finder via tools). Best for Linux-to-Linux sharing."
Preview line shows resulting name: `my-folder.zip` / `my-folder.tar.zst`. Context note: "Single files are uploaded as they are. This setting applies when you upload a folder (CLI or Dolphin menu)." Changing the format applies to future uploads only; says so.
Interplay: if the server has `serverInfo.allowedExtensions` and tar.zst is not allowed -> inline warning **[GAP G7]**.

---
## 3. Provider capability matrix

Capabilities are facts per provider type, shown honestly. "Y" = supported, "N" = not, "P" = partial/depends, "?" = unknown until tested.

| Capability | Self-hosted HTTP(S) (Go backend) | S3 | FTP | FTPS | SFTP |
|---|---|---|---|---|---|
| Status in v1 | LIVE | SOON | SOON | SOON | SOON |
| Authentication | Bearer token | Access key + secret | User + password | User + password | Password or key |
| Transport encryption | Y (https) / N (http) | Y (https) | N | Y | Y |
| Share URL generated by backend | Y (server returns URL) | P (presigned or public prefix) | N (needs public URL prefix) | N (same) | N (same) |
| Server-side retention (client sets) | Y (`retentionDays`) | N (bucket lifecycle only) | N | N | N |
| Desktop deletes expired files | **Never** | Never | Never | Never | Never |
| Max upload size | Reported by server `maxUploadBytes` (? until tested) | 5 GiB single PUT | Server limit unknown | Server limit unknown | Server limit unknown |
| Directory upload | Y via archive (zip, tar.zst) | Y via archive | Y via archive | Y via archive | Y via archive |
| Resumable upload | N v1 | P (multipart) | P | P | P |
| Test connection | Y | Y | Y | Y | Y |

UI representation (Upload page, under the provider picker): a **"What this server supports" strip** of 4-5 capability rows rendered as a two-column list (label, state). State uses icon + text word ("Supported", "Not supported", "Unknown, run Test"), never color alone. Rows shown: Share link, Server-side retention, Max file size, Folder upload, Encryption. Each row has a short explanation as `Accessible.description`. A row with N for retention hides the retention control for that provider and replaces it with the explanatory sentence. Max size shows "Up to 512 MB (reported by server)" after a test, "Not known yet, run Test connection" before. Any value that came from the server is labelled "reported by server" and cached with timestamp ("checked 2 min ago").
The matrix is data-driven (`providers` model with `capabilities` object) so Windows/macOS and new providers need no layout changes. **[GAP G2]**

---
## 4. States

Global state model (QML-side enum `ui.state`): `empty | clean | dirty | invalid | testing | saving | savedFlash | saveFailed`. Test result is an independent sub-state: `none | ok | fail(kind)`. Result is **invalidated** (reset to none, with "Settings changed since last test" note) when serverUrl or token change.

### 4.1 First run / empty
- Opens on Upload page, Server URL focused. Header banner (not modal): "Set up your server to start uploading. You need your server address and an access token."
- Save disabled; Test disabled; footer status: "Enter a server address and token."
- Shortcut page shows a small badge "Not set up" only if core can tell, otherwise none **[GAP G4]**.
- No placeholder profile with fake values; placeholders are greyed example text only.
- After first successful Save, banner is replaced by next-step hint "Next: set a shortcut" linking to page 4 (one-time).

### 4.2 Editing / dirty
Dirty = any draft field differs from the controller's last saved value. Indicators: footer text "Unsaved changes", dot on affected sidebar item, window title `Settings *`? **Decision:** title unchanged (platform inconsistent); dot + footer text + Save highlighted. Revert enabled only when dirty. Draft is held in QML (not written into controller properties until Save) **or** controller applies writes live but persists on save() **[GAP G5: needs decision; recommend controller `dirty` + `revert()`]**.

### 4.3 Invalid input
Per-field inline message as in 2.1.1, summary count in footer ("2 problems"), Save and Test disabled while invalid with reason in footer. First invalid field receives focus when the user presses Enter on the disabled-reason link "Show first problem". Errors never appear until blur/typing pause (no red on first keystroke).

### 4.4 Testing (busy)
Test button turns into "Testing..." (disabled, `BusyIndicator`), all editable fields disabled? **Decision:** fields stay editable but editing cancels the display of the result; Save disabled while `busy`. Footer: "Contacting grab.example.com..." Live region. Escape while testing: cancel not available in contract **[GAP G3 cancelTest()]**; until then a 15 s UI-side timeout message appears "Still waiting. The server may be slow or unreachable." (informational, test continues).

### 4.5 Test success
Result card (above footer, inline in Upload page, `role: Alert`, polite live): green check icon + "Connected to grab.example.com" + details when `serverInfo` exists: Server version, Default retention (days), Max retention, Max upload size, Round-trip time (ms), Authenticated as/ token name (if reported). Missing fields are simply omitted (no "unknown" noise except Max size). Side effect: retention max updates SpinBox limit; archive-format warning evaluated. Without serverInfo: "Connection works and the token was accepted." Card persists until fields change.

### 4.6 Test failure variants
Core must provide a machine-readable `statusKind` and `errorCode` **[GAP G1]**. UI copy is owned by QML, keyed on error code, with the raw detail available under "Technical details" (collapsible, copyable, token redacted).

| Variant | errorCode | Headline | Explanation and next step | Field highlighted | Action |
|---|---|---|---|---|---|
| DNS / unreachable | `dns`, `unreachable`, `refused` | "Can't reach the server" | "Check the address, your network or VPN, and that the server is running." (refused: "The server refused the connection on port N.") | Server URL | Retry |
| TLS error | `tls_untrusted`, `tls_expired`, `tls_hostname` | "The server's certificate isn't trusted" (variants: expired / does not match hostname) | "grab won't send your token over an unverified connection. Fix the certificate or import your CA into the system store." Show certificate subject/issuer/expiry if given. v1: no "ignore" option; **[Open Q]** per-profile CA pinning later | Server URL | Retry, Copy details |
| Unauthorized | `auth_401` | "The token was rejected" | "The server doesn't recognise this token. It may be mistyped, revoked or expired." | Token (focus moves here, reveal toggle offered) | Retry |
| Forbidden | `auth_403` | "This token isn't allowed to upload" | "The token is valid but lacks permission. Ask the server admin for an upload token." | Token | Retry |
| Unexpected response | `not_grab` (200 but wrong body, HTML page, 404 on API path, 5xx) | "This doesn't look like a grab server" (5xx: "The server had an error (HTTP 502)") | "Check the address path. If you use a reverse proxy, include the sub-path." Show status code + content-type in details | Server URL | Retry |
| Version mismatch | `incompatible` | "Server version not supported" | Shows server vs client version. | none | Copy details |
| Timeout | `timeout` | "The server didn't answer in time" | "It took longer than 15 s. The server or network may be overloaded." | Server URL | Retry |
| Other | `error` | "Connection test failed" | raw message | none | Retry |

All failure cards: `role: Alert`, assertive, error icon plus text, focus **not stolen** except 401/403 which moves focus to Token on user pressing "Fix token" (explicit button).

### 4.7 Saving
Save -> "Saving..." (busy), controls disabled, <=2 s typical (keyring write). If test has never passed for current values: Save is **still allowed** (offline editing is legitimate) but footer says "Saved, not verified" with a "Test now" link.

### 4.8 Saved
Footer 3 s flash "Saved" (also announced), dirty markers cleared, Save disabled until next change. Window stays open (no auto close) so the user can Test; Esc/Close now closes silently.

### 4.9 Save failure
Inline error card above footer: "Couldn't save settings" + cause class: keyring unavailable ("Your system keyring is locked or unavailable. Unlock it and try again."), file not writable (path shown), unknown. Draft is **preserved**; Save remains enabled; token never lost. If keyring unavailable, offer (SOON, requires core) "Store token in config file (less secure)" **[Open Q, probably OMIT in v1]**.

### 4.10 Unsaved changes on close
Close (window X, Esc, Alt+F4, Ctrl+W) while dirty (and not busy) -> modal dialog "Save changes before closing?" buttons: **Save** (default), **Discard**, **Cancel** (focus returns to the previous element). Esc in the dialog = Cancel. If invalid: Save in dialog is replaced by "Fix problems" (= Cancel and focus first invalid). Close while `busy` (testing): allowed after discard prompt if dirty; otherwise closes and test result is dropped. Close while saving: blocked until done.

### 4.11 Other states
- Controller `status` free text arrives with no kind: show in footer as neutral text; never parse for errors **[GAP G1]**.
- Window reopened with config changed externally (CLI edited): re-read on show; if dirty draft conflicts, ask.
- HiDPI/narrow window: sidebar collapses to icons at < 520 px width? **Decision:** min width 560 prevents; no responsive mode in v1.

---
## 5. Shortcut configuration

### 5.1 KDE Plasma Wayland (v1 LIVE)
Constraints: no global key grabbing from app; no resident process. User binds a **custom shortcut in System Settings -> Keyboard -> Shortcuts** running a command.
Page layout:
1. Title "Capture shortcut".
2. Explanation (3 short steps, numbered, readable by screen reader as ordered list):
   1. Open System Settings -> Keyboard -> Shortcuts.
   2. Add Command or Script -> paste the command below.
   3. Click "None" under Shortcut and press your keys, for example Print Screen.
3. **Command block**: read-only monospace field showing `shortcutCommand` (`grab snip`), selectable, with **Copy** button (feedback "Copied", announced) and `Accessible.name: "Shortcut command"`.
4. Button **Open System Settings** -> invokable `openShortcutSettings()` **[GAP G4]**; implementation hint for Codex: `kcmshell6 kcm_keys` (fallback `systemsettings kcm_keys`); if the launch fails or the desktop is not KDE, hide the button and show text only. Honest label: "Opens the Shortcuts page. grab can't read or set the key for you."
5. Note: "Print Screen is taken by Spectacle on a fresh KDE install. Remove or change that entry first." (Conflict is not detectable; do not claim to detect.)
6. Optional info row: "Tip: add a second shortcut with `grab snip --full` for the whole screen" only if CLI flag exists **[Open Q to Codex]**.
Status badge: "Not verified" always; grab cannot know whether a shortcut exists. Do not show a checkmark. (A "Test shortcut" cannot be done; instead a **"Run capture now"** button invoking `grab snip` equivalent is OMIT in v1 since window would cover Settings; maybe later.)

### 5.2 Windows / macOS (later, SOON placeholder)
In-app recorder: a `Button`-like control "Press shortcut" that, when focused/activated, enters record mode (visual + announced "Recording, press the keys, Esc to cancel, Backspace to clear"), captures modifiers+key, validates (requires at least one modifier except for F-keys/Print), shows conflicts reported by the OS (`RegisterHotKey` failure / macOS system shortcuts), Save writes it. Requires a resident helper or autostart agent: this conflicts with "no resident process", so the page must say what is started at login (explicit opt-in toggle "Start grab at login to listen for the shortcut"). macOS needs Accessibility/Input Monitoring + Screen Recording permission guidance. Until built: show the page identically to Linux minus KDE-specific steps, with a disabled recorder and "Coming later". The command text remains available for users of third-party hotkey tools.

---
## 6. Keyboard navigation and accessibility

### 6.1 Tab order (Upload page)
Sidebar (single tab stop, arrows inside) -> Provider list (arrows; SOON entries focusable) -> Server URL -> Token -> Show/Hide token -> Paste -> Retention chips -> Retention SpinBox -> Test connection -> (result card "Technical details" toggle, Fix button when present) -> footer Revert -> Save. Page-specific order always: content top-to-bottom, then footer. Shift+Tab reverse. `KeyNavigation` explicit; no focus traps; modal dialogs trap and restore focus.
Shortcuts: Ctrl+S save, Ctrl+T? **no**, use **F5 / Ctrl+Enter = Test connection** (Ctrl+Enter inside a field), Esc = close (with guard), Ctrl+1..4 pages, Alt+mnemonics on labels (`&Server URL`). Enter in a field = Test if valid and dirty? **Decision:** Enter in URL/Token moves to the next field; Enter on the footer buttons activates; Ctrl+Enter runs Test; Enter never saves silently.

### 6.2 Labels and semantics
- Every field has a visible `Label` with `Label.buddy`-equivalent: set `Accessible.name` = label text, `Accessible.description` = help text + current error. Qt Quick Controls `TextField` has no buddy, so **set Accessible.name explicitly**; do not rely on placeholder.
- Help text is also in the accessibility tree (not tooltip-only).
- Status/result areas: `Accessible.role: Accessible.AlertMessage` for failures, `StaticText` + `Accessible.liveRegion` (not available in all Qt 6 versions; fallback: briefly set `Accessible.name` and call `Accessible.announce` where supported) **[Open Q for Codex/Qt version: Qt >= 6.8 for `Accessible.announce`? verify]**.
- Capability rows read as "Server-side retention: supported".
- Icons always have text equivalents; no color-only meaning (success/error icon + word).
- Sidebar: `Accessible.role: PageTab/List`, selected state exposed.

### 6.3 Focus and visuals
- Visible focus ring on **every** focusable item, 2 px, >= 3:1 contrast against adjacent colors, offset 2 px; same ring on keyboard focus only (`focusReason` != Mouse) for buttons, always for text inputs.
- Text contrast >= 4.5:1 (help text too); disabled/SOON text still readable >= 3:1 and carries a text badge.
- Hit targets >= 32 px (44 on touch later). Layout survives system font scale 200% (use `implicitHeight`, no fixed pixel heights for text rows; test window grows or scrolls the page).
- Respects reduced motion (`Qt.styleHints` where available; animations only 120 ms fades).
- Light/dark follows system palette; high-contrast mode must show borders.
- Full operation without a mouse: including Reveal token, Copy command, Open System Settings, dialogs.

---
## 7. User flows and acceptance criteria

### Flow A: First-time setup to a working upload
1. Open Settings (first run). Banner and focus on Server URL.
2. Type `grab.home.lan:8443`; on blur app normalises to `https://grab.home.lan:8443` with note.
3. Tab to Token, paste token (masked; "Pasted, 43 characters").
4. Test connection (Ctrl+Enter). Busy, then success card with server version, default retention 30 days, max size.
5. Leave retention at "Server default". Press Save; footer "Saved".
6. Go to Shortcut page, copy `grab snip`, open System Settings, bind Print.
7. Close Settings; press shortcut; snip and upload (outside this doc's scope).

### Flow B: Change retention
1. Settings -> Upload -> Retention. 2. Click chip "7 days" (or type 7). 3. Sentence updates "New uploads will expire after 7 days (server-enforced)". 4. If server max is 3 and the user types 30: clamp with message "Server allows at most 3 days." 5. Save. 6. Footnote persists: grab never deletes server files; existing uploads keep their old expiry.

### Flow C: Switch archive format to tar.zst
1. Sidebar -> Files and archives. 2. Choose tar.zst; compatibility note and preview filename `my-folder.tar.zst`. 3. Dirty indicator; Save. 4. Next directory upload via CLI/Dolphin produces `.tar.zst`.

### Flow D: Configure shortcut (KDE)
1. Sidebar -> Shortcut. 2. Read three steps. 3. Click Copy ("Copied"). 4. Click Open System Settings (or navigate manually if button hidden). 5. Add command, assign key. 6. Return; there is no verification, UI says so.

### Flow E: Recover from bad token
1. Test shows "The token was rejected" (401); Token field outlined with error; "Fix token" button. 2. Activate it: focus moves to Token with reveal enabled prompt (not auto-revealed). 3. Paste new token. 4. Result card clears ("Settings changed since last test"). 5. Test again -> success. 6. Save.

### Acceptance criteria (testable)

| ID | Criterion |
|---|---|
| SET-01 | On first run (empty serverUrl and token) Settings opens on Upload page with focus in Server URL, Save and Test disabled, and the setup banner visible. |
| SET-02 | Entering `host.lan` without scheme and blurring produces `https://host.lan` and a visible "Added https://" note. |
| SET-03 | URLs containing userinfo, query, or fragment show an inline error and disable Save and Test; message is exposed via Accessible.description. |
| SET-04 | `http://` to a non-private host shows a persistent warning but allows Save. |
| SET-05 | Token is masked by default; Show toggles it; it re-masks after 30 s; token value never appears in status, logs, Accessible name/description, or Technical details. |
| SET-06 | Pasting into Token trims whitespace/newlines and reports only the character count. |
| SET-07 | Retention 0 displays "Server default"; the derived sentence matches the value; values above server max (when known) are clamped with an explanation. |
| SET-08 | The retention help states in visible text that grab never deletes server files. |
| SET-09 | Archive format shows ZIP selected by default; selecting tar.zst enables Save and shows the compatibility note and filename preview; the value bound is exactly `"zip"` or `"tar.zst"`. |
| SET-10 | Test connection is disabled while fields are invalid, shows busy state while `busy`, and Save is disabled while busy. |
| SET-11 | Test success shows a result card; fields that serverInfo lacks are omitted; changing URL or token afterwards clears the card with an "outdated" note. |
| SET-12 | Each failure variant in 4.6 (dns/unreachable, tls, 401, 403, unexpected response, timeout) renders its headline, explanation, highlighted field and Retry; none uses color alone. |
| SET-13 | A 401 result offers "Fix token" that moves keyboard focus to the Token field. |
| SET-14 | Save failure keeps all draft values, shows a cause message, and leaves Save enabled. |
| SET-15 | Closing with unsaved changes (X, Esc, Ctrl+W) shows Save/Discard/Cancel; Cancel returns focus to the previous control; Discard reverts to saved values. |
| SET-16 | Dirty state is indicated by footer text and a sidebar dot; Revert is enabled only when dirty. |
| SET-17 | Capability strip shows Share link, Server retention, Max size, Folder upload, Encryption for HTTP; unknown values read "Not known yet, run Test connection", server-sourced values say "reported by server". |
| SET-18 | S3, FTP, FTPS, SFTP entries are visible, disabled, labelled "Coming later", focusable by keyboard, and open no editable form. |
| SET-19 | Shortcut page shows `shortcutCommand` read-only; Copy places exactly that string on the clipboard and announces "Copied". |
| SET-20 | "Open System Settings" appears only when the controller says it is available; otherwise the written steps remain sufficient. |
| SET-21 | The UI never claims the shortcut is active or detected. |
| SET-22 | All controls reachable by Tab/Shift+Tab in the documented order; no trap outside modal dialogs; Ctrl+S saves, Ctrl+Enter tests, Ctrl+1..4 switch pages. |
| SET-23 | Every focusable control has a visible focus indicator with >= 3:1 contrast; every input has Accessible.name equal to its visible label. |
| SET-24 | At 200% font scale and at minimum window size no text is clipped and the footer buttons remain visible (page scrolls). |
| SET-25 | Result and error cards are announced to assistive tech without stealing focus. |
| SET-26 | With a fixture controller exposing busy=true for 3 s then success, UI transitions idle -> testing -> success without layout shift larger than the result card height. |

---
## 8. Contract gaps vs core.md

core.md today: writable `serverUrl`, `token`, `archiveFormat`, `retentionDays`; readonly `status`, `busy`; invokables `save()`, `testConnection()`; readonly `shortcutCommand`. Proposed additions (all optional for first build; QML degrades gracefully when absent, using `controller.hasOwnProperty` / `typeof controller.x !== "undefined"` checks, and the fixture implements everything):

| # | Addition | Type | Why / fallback |
|---|---|---|---|
| G1 | `readonly string statusKind` ("idle", "testing", "ok", "error", "saving", "saved") and `readonly string errorCode` (dns, unreachable, refused, tls_untrusted, tls_expired, tls_hostname, auth_401, auth_403, not_grab, http_5xx, incompatible, timeout, keyring, file, error) and `readonly string errorDetail` (redacted) | props | Needed for distinct failure UI. Fallback: neutral footer text only. |
| G2 | `readonly var providers` = [{ id, label, available: bool, capabilities: { shareUrl: bool, retention: bool, maxSizeBytes: int (-1 unknown), directoryUpload: bool, encrypted: bool|"depends" } }] and `string providerId` | props | Data-driven matrix/picker; fallback: hardcoded HTTP LIVE + SOON list in QML. |
| G3 | `Q_INVOKABLE void cancelTest()` | method | Allow Escape during slow test; fallback: no cancel. |
| G4 | `readonly bool canOpenShortcutSettings`, `Q_INVOKABLE bool openShortcutSettings()`, `readonly string platform` ("kde", "gnome", "windows", "macos", "other"), optional `readonly bool shortcutConfigured` (usually unknowable, so default undefined) | props/method | KDE button; hide when false. |
| G5 | `readonly bool dirty`, `Q_INVOKABLE void revert()`, `readonly bool valid` + `readonly string urlError`, `readonly string tokenError` (optional; QML validates locally anyway) | props/method | Single source of truth for unsaved state. Fallback: QML draft compare. Alternatively QML keeps a draft object and writes properties only on Save: **recommend this** (decouples live edits, no partial config writes). Needs Codex agreement that setters do not persist; `save()` persists. |
| G6 | `readonly bool tokenStored`, `Q_INVOKABLE void clearToken()`; `token` reads back as empty string when stored (no round-trip of the secret) | props/method | Secret hygiene. Fallback: QML treats `token` as the real value. |
| G7 | `readonly var serverInfo` = { version, defaultRetentionDays, maxRetentionDays, maxUploadBytes, allowedArchiveFormats[], rttMs, checkedAt } (fields optional; empty object before first successful test) | prop | Retention limits, max size, archive warning. |
| G8 | `Q_INVOKABLE void copyToClipboard(QString)` or QML `TextEdit.copy()` fallback | method | Copy command can be done in QML (`TextEdit.selectAll(); copy()`), so optional. |
| G9 | Capture preferences: `string defaultCaptureMode` ("region", "display", "window"), `bool copyUrlAfterUpload` (default true), `readonly var captureCapabilities` (same shape as the one proposed for SnipWindow) | props | Capture page; fallback: page shows only static explanatory text. |
| G10 | `readonly string configPath` | prop | Shown in save-failure message and an "About config" line; low priority. |
| G11 | `signal saved()` and `signal testFinished(bool ok)` | signals | Easier transitions than watching `busy`. |

Questions for Codex (blocking marked *): *1 do property setters persist or only on `save()`? *2 is testConnection result delivered only via `status` today? 3 exact token-create CLI name for help text; 4 does the CLI have `snip --full`/modes for a second shortcut tip? 5 Qt minimum version (affects `Accessible.announce`); 6 whether v1 includes `--profile` (wording in profile-name help) and multi-profile storage shape; 7 maximum test timeout (UI assumes 15 s).

Open product questions: allow "Trust this certificate" for self-signed homelab servers (pinning UX) in v1 or later? Plain-file token storage fallback when keyring is missing? Whether capture preferences belong in Settings at all in v1 given the "upload only on explicit confirm" rule.
