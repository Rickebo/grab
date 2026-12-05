# Grab QML module

The desktop UI of grab: the screenshot selection overlay and the settings window. Qt 6.8 or
newer. Only `QtQuick`, `QtQuick.Controls.Basic`, `QtQuick.Layouts`, `QtQuick.Shapes` and
`QtQuick.Window` are imported. No images, fonts or network resources are loaded; icons are
`QtQuick.Shapes` paths and text uses the system font.

## Layout

```
client/qml/
  qmldir                  module Grab (source-tree use only, see "CMake")
  SnipWindow.qml          full-screen selection overlay
  SettingsWindow.qml      settings window with four pages
  components/
    qmldir                declares the Theme singleton and the components
    Theme.qml             colours, spacing, type sizes, light/dark/high contrast
    GBadge GBanner GButton GCard GChip GFocusRing GIcon GProgress GRadio
    GSidebar GSpinBox GText GTextField
  logic/
    SelectionMath.js      geometry: fit, logical <-> physical pixels, nudge, resize, confirm arguments
    FormLogic.js          URL and token checks, retention bounds, labels
  tests/
    tst_selectionmath.qml   geometry and DPI math (no window)
    tst_snipwindow.qml      SnipWindow driven with real key and mouse events
    tst_settingswindow.qml  SettingsWindow driven with real key and mouse events
    fixtures/               QML stand-ins for the C++ controllers, and frame.png
    preview/                SnipPreview.qml, SettingsPreview.qml for manual viewing
```

The two `logic/*.js` files are the same code as `design/prototype/js/selection-math.js` and
`form-logic.js` with a leading `.pragma library` line. Change both copies together.

The windows import their neighbours by relative path (`import "components"`,
`import "logic/SelectionMath.js" as SelectionMath`), so they load both from the source tree and
from a compiled module.

## What C++ must provide

Both windows have a `required property var controller` and start with `visible: false`; C++
shows and closes them. QML never closes the snip window itself.

**SnipWindow** reads `imageUrl`, `imageWidth`, `imageHeight` (physical pixels), `busy`,
`progress` (0..1, or below 0 for unknown), `status`, `statusKind`
(`idle`/`uploading`/`success`/`error`), `resultUrl`, `copied`, `capabilities` (map with
`region`, `fullDisplay`, `window`) and calls `confirm(x, y, w, h, displayWidth, displayHeight)`,
`confirmFull()`, `cancel()` and, if present, `retryCopy()`. Missing optional members are
tolerated: without `capabilities` only Region is offered, without `retryCopy` the "Copy again"
button is hidden.

**SettingsWindow** reads and writes `serverUrl`, `token`, `archiveFormat` (`zip`/`tar.zst`),
`retentionDays`, reads `busy`, `status`, `statusKind`, `serverInfo` (map with optional
`maxRetentionDays`, `defaultRetentionDays`, `maxUploadBytes`), and calls `testConnection()` and
`save()`.

The fixtures in `tests/fixtures/` are the executable form of this contract. If a controller
changes, change the fixture in the same commit.

## Running the tests

From the repository root, with the Qt 6 bin directory on `PATH` (on some Linux distributions
plain `qmltestrunner` and `qmllint` are the Qt 5 tools; use the ones from the Qt 6 bin
directory):

```
QT_QPA_PLATFORM=offscreen qmltestrunner -import client/qml -input client/qml/tests
```

Expected last line: `Totals: 127 passed, 0 failed, 0 skipped, 0 blacklisted`.

Environment:

| Variable | Value | Why |
| --- | --- | --- |
| `QT_QPA_PLATFORM` | `offscreen` (or `minimal`) | no display needed; both were run on Linux |
| `QT_QUICK_BACKEND` | `software` (optional) | for runners without a GPU; the tests do not read pixels |
| `QT_QUICK_CONTROLS_STYLE` | `Basic` (optional) | the files import `QtQuick.Controls.Basic` directly, so this changes nothing |

A compiled runner (`QUICK_TEST_MAIN`) works the same way: pass `-input client/qml/tests`, and
`-import` the directory that holds the module if the tests should use the built one.

What the tests rely on, and do not rely on:

- No clipboard, network or file access. The windows are created with
  `useSystemClipboard: false`; Paste then reads the `testClipboard` property and Copy records
  into `lastCopied`. `frame.png` is read from the test directory.
- No fixed sleeps. Waiting is done with `tryCompare`/`tryVerify` (10 s limit). The 150 ms input
  guard of SnipWindow is waited for by its state (`guarded()`), and the guard test sets a very
  long guard and then clears it.
- No assumed screen size, scale factor or font metrics. Expected pixel rectangles are computed
  from the window's actual fit (`win.fit`) and the fixture's image size; clicks on controls wait
  until layout is settled.
- Shortcuts are sent with `Qt.ControlModifier`. On macOS Qt maps that to the Command key, so
  Ctrl+S in this document means Cmd+S there; the QML compares against `Qt.ControlModifier` and
  needs no platform branch. `Qt.MetaModifier` is not used.
- The tests need window activation to deliver key events. The offscreen and minimal platforms
  activate windows at once. On a native platform a runner without a window manager may not.

Lint and previews:

```
qmllint client/qml/*.qml client/qml/components/*.qml client/qml/tests/*.qml \
        client/qml/tests/fixtures/*.qml client/qml/tests/preview/*.qml
QT_QPA_PLATFORM=offscreen qml client/qml/tests/preview/SnipPreview.qml
QT_QPA_PLATFORM=offscreen qml client/qml/tests/preview/SettingsPreview.qml
```

All three print nothing when everything is fine. Run a preview without `QT_QPA_PLATFORM` to
look at it.

## CMake

Proposed registration (the build files are not part of this directory):

```cmake
set(grab_qml_dir ${CMAKE_SOURCE_DIR}/client/qml)
set(grab_qml_files
    SnipWindow.qml SettingsWindow.qml
    components/Theme.qml components/GBadge.qml components/GBanner.qml components/GButton.qml
    components/GCard.qml components/GChip.qml components/GFocusRing.qml components/GIcon.qml
    components/GProgress.qml components/GRadio.qml components/GSidebar.qml
    components/GSpinBox.qml components/GText.qml components/GTextField.qml
    logic/SelectionMath.js logic/FormLogic.js)
set(grab_qml_paths)
foreach(file IN LISTS grab_qml_files)
    set_source_files_properties(${grab_qml_dir}/${file} PROPERTIES QT_RESOURCE_ALIAS ${file})
    list(APPEND grab_qml_paths ${grab_qml_dir}/${file})
endforeach()
set_source_files_properties(${grab_qml_dir}/components/Theme.qml
    PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
set_source_files_properties(${grab_qml_dir}/components/qmldir
    PROPERTIES QT_RESOURCE_ALIAS components/qmldir)

qt_add_qml_module(grab-desktop
    URI Grab
    VERSION 1.0
    QML_FILES ${grab_qml_paths}
    RESOURCES ${grab_qml_dir}/components/qmldir)
```

Notes:

- `logic/*.js` must be in `QML_FILES`; the windows import them by relative path.
- `components/qmldir` must be available next to the components, because the relative
  `import "components"` finds the `Theme` singleton through it.
- Do not add the top-level `client/qml/qmldir` as a resource. `qt_add_qml_module` generates its
  own; the checked-in one exists so that the previews and tests run from the source tree.
- This snippet has not been built by the QML author. The project's real build integrates the
  module and is the reference.

## Contract notes

Decisions taken where the contract left room. Each is the more conservative reading.

- **Confirm arguments are inset.** `confirm()` receives the selection in logical display
  coordinates, inset by 0.001 physical pixels per edge. Whether core crops with `round()` or
  with `floor(left)`/`ceil(right)`, it gets back exactly the integer pixel rectangle the readout
  showed. Tested for both at scale 1, 1.25, 1.5 and 2, including letterboxed frames.
- **Uploads need an explicit action.** Only Enter or the Upload button confirm. A click,
  releasing the mouse and a double click do not (`confirmOnRelease` and `doubleClickConfirms`
  exist as properties, default off, and are not shown as settings). Auto-repeat Enter is
  ignored, and a second confirm is swallowed until the controller reacts or 2 s pass.
- **Enter on a focused button activates that button.** Elsewhere Enter is the default action of
  the state: upload, retry, or copy again.
- **Esc.** While dragging it drops the drag. While uploading it calls `cancel()` ("Stop upload")
  and expects the window to stay with the selection kept (`statusKind` back to `idle`).
  Otherwise it announces "Screenshot discarded", calls `cancel()` ("Discard") and expects C++
  to close the window.
- **Selections under 4 x 4 physical pixels are discarded.**
- **An upload error locks the selection** until the user chooses Retry, Discard or "Adjust
  selection". Tab stays inside the error card meanwhile. After "Adjust selection" the error is
  put aside and Enter uploads the edited selection.
- **Toolbar on small screens or with large text**: key caps are dropped first, then labels
  (icons keep their accessible names and get tooltips), then the row wraps. The toolbar sits
  16 px outside the selection (below, else above, else inside) so it never covers a handle.
- **Display mode is not editable.** Dragging in Display mode starts a new region selection.
- **Window mode is always shown disabled** with the reason, unless `capabilities.window` is true.
- **Success.** With `copied` true QML shows "Link copied" and waits for C++ to close the window.
  With `copied` false it shows the link in a selectable field, and "Copy again" when the
  controller has `retryCopy()`.
- **`imageUrl` must change for every capture**, or the `Image` cache shows the previous frame.
- **Settings are a draft.** Nothing is written to the controller while the user edits. Test
  connection and Save write the changed properties and then call the method. The draft survives
  a failed test or save.
- **Save result is read synchronously**: right after `save()` returns, `statusKind` must be
  `success` or `error`.
- **Server limits go stale.** `serverInfo` is used only while the address and token still equal
  the tested ones. After an edit the retention maximum falls back to the hard limit of 106751
  days and the result card says "Settings changed since last test".
- **Retention** is 0 (server default) or a positive whole number; values above the known server
  maximum are clamped with a visible note.
- **Closing with unsaved changes** opens a Save / Discard / Cancel dialog. This covers Esc,
  Ctrl+W and the window's close button; QML cannot stop C++ from destroying the window.
- **The token is never put in accessible text**, and it is masked again when the window closes.
- **Not in this version, so not shown as working controls:** capture preferences, opening the
  system shortcut settings, cancelling a connection test, in-app shortcut recording. They appear
  as "Coming later" rows or are hidden.
- **Monospace font** is picked per platform from installed system fonts (`Theme.monoFamily`).
- **Screen-reader announcements** use `Accessible.announce` (Qt 6.8). They were checked through
  the `liveText` property in tests, not with a real screen reader.
