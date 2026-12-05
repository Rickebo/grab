# Round 2 fix verification

Opus ran discovery, Fable built the interactive prototype and Qt Quick UI,
and Sonnet walked through five user stories in each of two rounds. The
[round 2 fix plan](fix-plan.md) links those findings to the changes and
records the reasons for keeping some behaviors. Claude hit its usage limit
after committing the second-round reports. Codex completed and ran the
regression checks below against `bf59f8e`.

## Browser checks

| Interaction | Result |
| --- | --- |
| Drag a selection into each corner and edge, then switch to Display | At 480×400, 360×640 and 800×600 with text at 200%, and 640×360 with text at 100%, the toolbar stayed clear of all eight handles and the size readout. |
| Focus a resize handle and open keyboard help | The hint described resizing. Keyboard help opened at the top. |
| Trigger an upload error, Tab through the actions, then retry | Retry received focus. Tab followed the displayed order, and Retry completed the simulated upload. |
| Press Esc during a slow upload | The upload stopped, the existing selection stayed available, and the cancellation hint appeared. |
| Test the connection and type a retention period above the server maximum | The result sat inside the settings layout. The clamp was announced once and stayed quiet across three further ArrowUp presses. |
| Save the tested settings, edit the URL, then save again | The first save was verified. The second showed “Saved, not verified” and cleared the old result. |
| Use the URL, token and retention mnemonics, and expand more providers | All three mnemonics focused the intended field. The expanded cards scrolled into view. |
| Test an HTTP URL with the TLS failure fixture, then simulate a failed folder upload at 200% text | The HTTP connection check succeeded. The terminal fit the viewport and the upload failure explained how to retry. |
| Open the Windows settings fixture and activate a planned option | The Linux-only Dolphin note stayed hidden. Keyboard activation announced why the planned option was unavailable. |
| Tab from the selected settings page to the server URL in Firefox | The sidebar scroller was skipped. |

The first nine checks ran in Chromium. The prototype simulates uploads and
desktop feedback.

## Native checks

- CTest passed the Qt Quick settings and snip interaction suite and capture
  geometry tests. The Wayland smoke test also used the KDE screenshot portal
  with two virtual displays scaled to 150% and 125%. A 200×150 logical
  selection produced a 300×225 PNG. Display mode captured the second output
  as a 1152×648 PNG. Both share URLs returned the images and matched the
  clipboard contents after grab exited.
- The CLI-to-server smoke test passed for file and directory uploads. The Go
  race suite passed, including the test that an expired share stops serving
  its file and the backend removes the stored object.
