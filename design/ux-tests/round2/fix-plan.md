# UX round 2: fix plan and decisions

Round 2 retested US-1..US-5 against the prototype at 7cc8fda. All five passed with friction, with no regressions. Every R1 item was fixed except R1-03 (small viewports at 200% text) and R1-09 (repeated clamp announcement), which carry forward below. Each fix applies to the HTML prototype and the QML unless marked prototype-only, and each has a QML test where it is testable.

## Fixes
| ID | Source | Fix |
|---|---|---|
| R2-01 | US-2-F6 | Error card: visible button order equals Tab order (Retry first and focused, then Adjust selection, Discard), and Retry never wraps alone. |
| R2-02 | US-2-F10 | Brief visible "Upload canceled." hint after Esc aborts an upload. Presentational only; no state-machine change. |
| R2-03 | US-2-F8 | Visible cue that the selection is locked while the error card is shown (handles dimmed or hidden, plus a card caption). |
| R2-04 | US-2-F11 | Closing after a successful upload with a failed copy announces "Closed. The link was uploaded." |
| R2-05 | US-1-R2-F1, US-5-F1 (R1-03 residual) | At every viewport down to 480x400 and 360x640 with 200% text, the dock covers none of the 8 handles and not the size readout, and the hint neither overlaps the dock nor balloons. Tests check every handle against the dock at 480x400 and 360x640 (textScale 2.0), 800x600 (2.0) and 640x360 (1.0), with selections at each edge and corner and a full-display selection. |
| R2-06 | US-1-R2-F2 | The hint follows focus (toolbar button, handle, selection body). |
| R2-07 | US-3-F1 | The test result card sits in layout flow, never overlays the form, and is dismissible. |
| R2-08 | US-3-F2 (R1-09 residual) | The retention clamp is announced once, on entering the clamped state. Tested with repeated ArrowUp at the maximum. |
| R2-09 | US-3-F3 | Retention copy without serverInfo: "Your server may reject values above its limit. Run Test connection to see it." |
| R2-10 | US-3-F4 | Prototype-only: the TLS mock scenario never fires for an http:// URL. |
| R2-11 | US-3-F5 | After Save, the card and footer agree: "Saved · Connection works" if the tested values match, otherwise "Saved, not verified", and the stale success card is removed. |
| R2-12 | US-3-F7 (part) | Shortcut page intro spacing. |
| R2-13 | US-3-F8 | Alt mnemonics for Server URL, Access token and Retention, as requirements.md section 5.2 specifies. |
| R2-14 | US-4-F4 | Prototype-only: the simulated terminal stays usable at 200% text. |
| R2-15 | US-5-F2 | Expanding "More providers" scrolls the new content into view. |
| R2-16 | US-5-F3 | The keyboard-help dialog opens at the top. |
| R2-17 | US-5-F4 | Platform-specific footnotes follow the platform. |
| R2-18 | US-5-F5 | Prototype-only: no extra Tab stop on the settings tab scroller in Firefox. |
| R2-19 | US-5-F6 | Activating a disabled "coming later" item announces its reason. |
| R2-20 | US-4-F2 | Prototype-only: folder-upload network/server failures end with core's new sentence "Check the server, then retry the upload." (core fixed in CLI and Dolphin notifications, verified against HTTP 503 and a refused connection). |

## Intentional, no change
| Finding | Rationale |
|---|---|
| US-2-F7, US-2-F12 | Upload errors stay unclassified: core reports free text only. The 401 text itself names `grab settings`, so Retry remains the safe default and the generic help applies to every error. Revisit only if a retest shows a story blocked. |
| US-2-F9 | Esc while adjusting after an error discards, consistent with the visible "Discard Esc" label and Esc everywhere else in the overlay. |
| US-1-R2-F3 | "Select an area first" is guidance rather than an error: it is shown in the hint line and announced, with no modal or toast. |
| US-3-F6 | v0.1 is KDE-first. The Windows/macOS shortcut page honestly states that in-app recording is planned and gives the command to bind. |
| US-3-F7 (token below fold) | Happens only at 200% text on first run, while the setup banner shows. One Tab from the focused URL field reaches the token. |
| US-4-F1 | The tar.zst description is the core team's factual copy. No unverified size or speed claims. |
| US-4-F3 | The not-configured and 401 texts already name `grab settings`. A notification action would need a process waiting after the CLI exits, so v0.1 keeps actionable text and a short-lived CLI (core decision). |
| US-4-F5 | Notifications stacking across runs mirrors real desktop notification behaviour. |
