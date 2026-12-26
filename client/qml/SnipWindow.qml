pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import "components"
import "logic/SelectionMath.js" as SelectionMath

// Snip overlay: select a region or the whole display on a frozen frame, confirm explicitly,
// then show upload progress, the error with Retry, or the resulting link.
//
// C++ supplies `controller`, sets the screen and calls showFullScreen(). This window never
// closes itself: cancel() asks core to dismiss it, and core closes it after a copied success.
Window {
    id: root

    required property var controller

    // ---- selection behaviors (QML properties, independent of native code)
    property int minSelectionPx: 4
    property bool doubleClickConfirms: has("doubleClickConfirms") && controller.doubleClickConfirms === true
    property bool confirmOnRelease: false
    property bool showMagnifier: !has("showMagnifier") || controller.showMagnifier === true
    property int inputGuardMs: 150
    property int startDragDistance: 4

    // ---- controller members, feature-detected so that a missing one degrades instead of failing
    readonly property int imageWidth: has("imageWidth") ? Number(controller.imageWidth) : 0
    readonly property int imageHeight: has("imageHeight") ? Number(controller.imageHeight) : 0
    readonly property bool ctlBusy: has("busy") && controller.busy === true
    readonly property string ctlKind: has("statusKind") ? String(controller.statusKind) : (ctlBusy ? "uploading" : "idle")
    readonly property string ctlStatus: has("status") ? String(controller.status) : ""
    readonly property real ctlProgress: has("progress") ? Number(controller.progress) : -1
    readonly property string resultUrl: has("resultUrl") ? String(controller.resultUrl) : ""
    readonly property bool ctlCopied: has("copied") && controller.copied === true
    readonly property bool displayEnabled: has("capabilities") && controller.capabilities.fullDisplay === true
                                           && typeof controller.confirmFull === "function"
    readonly property bool windowEnabled: has("capabilities") && controller.capabilities.windowPick === true
                                          && typeof controller.chooseWindow === "function"
    readonly property bool windowSource: has("windowSource") && controller.windowSource === true
    readonly property string windowReason: has("capabilityReasons") && controller.capabilityReasons.window !== undefined
        ? String(controller.capabilityReasons.window)
        : qsTr("Window capture isn't available on this system yet. Region and Display work.")

    // ---- selection state. selPx is the source of truth: whole physical pixels of the frame.
    property var selPx: null
    property string mode: "region"            // region | display
    property var regionSel: null
    property bool pending: false              // confirm sent, waiting for the controller to react
    property bool helpOpen: false
    property bool magnifierOn: showMagnifier
    property string hintMessage: ""
    property string liveText: ""              // last announcement, mirrored in an accessible text item
    property bool copyRetried: false
    // After "Adjust selection" on the error card: the error is put aside and the selection is
    // editable again until the next request.
    property bool errorDismissed: false
    property real guardUntil: 0
    property string lastState: ""
    property bool wasUploading: false
    property string announcedKey: ""
    // Tests turn this off so that they never touch the real clipboard; lastCopied still records.
    property bool useSystemClipboard: true
    property string lastCopied: ""
    property real lastAnnounce: 0

    property string dragKind: ""              // "" | new | move | resize
    property bool dragStarted: false
    property string dragHandle: ""
    property real dragStartX: 0
    property real dragStartY: 0
    property var dragOrigSel: null
    property string dragOrigMode: "region"
    property real pointerX: -1
    property real pointerY: -1
    property string hoverTarget: ""

    readonly property var fit: SelectionMath.fit(overlay.width, overlay.height, imageWidth, imageHeight)
    readonly property string uiState: {
        if (ctlBusy || ctlKind === "uploading")
            return "uploading";
        if (ctlKind === "error" && !errorDismissed)
            return "error";
        if (ctlKind === "success")
            return ctlCopied ? "success" : "successCopyFailed";
        if (dragKind === "new" && dragStarted)
            return "dragging";
        if (dragKind === "move" || dragKind === "resize")
            return "adjusting";
        if (mode === "display")
            return "display";
        return selPx !== null ? "selected" : "initial";
    }
    readonly property bool hasRect: selPx !== null && (uiState !== "dragging" || selPx.w > 0 || selPx.h > 0)
    readonly property var selLogical: selPx !== null ? SelectionMath.logicalRect(selPx, fit) : SelectionMath.makeRect(0, 0, 0, 0)
    readonly property bool handlesVisible: hasRect && mode === "region"
                                           && (uiState === "selected" || uiState === "adjusting")
    readonly property bool panelState: uiState === "uploading" || uiState === "error"
                                       || uiState === "success" || uiState === "successCopyFailed"
    readonly property string readoutText: hasRect ? SelectionMath.readoutText(selPx) : ""
    readonly property string hintText: {
        if (hintMessage !== "")
            return hintMessage;
        const focus = activeFocusItem;
        if (focus && (uiState === "initial" || uiState === "selected" || uiState === "display")) {
            if (focus.objectName.startsWith("handle-"))
                return qsTr("Arrows resize · Shift moves by 10 pixels · Enter uploads");
            if (focus.onImage === true && focus.description)
                return focus.description;
        }
        switch (uiState) {
        case "initial": return qsTr("Drag to select · D full display · Esc discards · F1 keys");
        case "dragging": return qsTr("Release to finish · Shift for a square · Esc cancels the drag");
        case "selected": return qsTr("Enter uploads · Arrows move · Tab reaches the handles · Esc discards");
        case "adjusting": return qsTr("Release to finish · Esc cancels the change");
        case "display": return windowSource ? qsTr("Enter uploads the whole window · R region · Esc discards")
                                             : qsTr("Enter uploads the whole display · R region · Esc discards");
        case "uploading": return qsTr("Esc stops the upload");
        case "error": return qsTr("Enter retries · Esc discards this screenshot");
        case "successCopyFailed": return qsTr("Enter tries the copy again · Esc closes");
        }
        return "";
    }
    // Changes whenever the controller moves to another request state.
    readonly property string ctlKey: ctlKind + "|" + ctlBusy + "|" + ctlCopied

    function has(key: string): bool {
        return controller !== null && controller !== undefined && controller[key] !== undefined;
    }

    function guarded(): bool {
        return Date.now() < guardUntil;
    }

    function canEdit(): bool {
        return !pending && uiState !== "uploading" && uiState !== "error" && uiState !== "success"
                && uiState !== "successCopyFailed";
    }

    // ---- announcements and hints
    function say(text: string) {
        if (text === "")
            return;
        liveText = text;
        overlay.Accessible.announce(text);
    }

    function flashHint(text: string) {
        hintMessage = text;
        hintTimer.restart();
        say(text);
    }

    function setSelection(rect: var, announce: bool) {
        selPx = rect;
        if (announce && rect !== null && !announceTimer.running) {
            // Debounced, and never more often than once per second.
            announceTimer.interval = Math.max(600, 1000 - (Date.now() - lastAnnounce));
            announceTimer.start();
        }
    }

    function announceController() {
        var uploading = ctlBusy || ctlKind === "uploading";
        var key = ctlKey + "|" + ctlStatus;
        if (key === announcedKey)
            return;
        announcedKey = key;
        if (uploading) {
            if (!wasUploading)
                say(qsTr("Uploading"));
        } else if (ctlKind === "error") {
            say(qsTr("Upload failed. %1").arg(ctlStatus));
        } else if (ctlKind === "success" && ctlCopied) {
            say(qsTr("Link copied. %1").arg(resultUrl));
        } else if (ctlKind === "success") {
            say(qsTr("Copy failed. Copy the link manually. %1").arg(resultUrl));
        } else if (wasUploading) {
            // Shown in the hint line for a few seconds as well as announced.
            flashHint(ctlStatus !== "" ? ctlStatus : qsTr("Upload canceled."));
        }
        wasUploading = uploading;
    }

    // ---- actions
    function copyImage() {
        if (pending || ctlBusy || guarded() || typeof controller.copyImage !== "function")
            return;
        if (uiState !== "selected" && uiState !== "display" && uiState !== "error")
            return;
        const rect = mode === "display" ? {x: 0, y: 0, w: imageWidth, h: imageHeight} : selPx;
        if (rect && !controller.copyImage(rect.x, rect.y, rect.w, rect.h))
            flashHint(qsTr("Could not copy the image. Check your clipboard tools."));
    }

    function confirmNow() {
        if (pending || ctlBusy || guarded())
            return;
        if (uiState !== "selected" && uiState !== "display" && uiState !== "error")
            return;
        if (mode === "display") {
            if (!displayEnabled)
                return;
        } else if (!SelectionMath.isValidRect(selPx, minSelectionPx)) {
            return;
        }
        pending = true;
        pendingTimer.restart();
        if (mode === "display") {
            controller.confirmFull();
        } else {
            var a = SelectionMath.confirmArgs(selPx, fit);
            controller.confirm(a[0], a[1], a[2], a[3], a[4], a[5]);
        }
    }

    function defaultAction() {
        switch (uiState) {
        case "initial":
            flashHint(qsTr("Select an area first"));
            break;
        case "selected":
        case "display":
        case "error":
            confirmNow();
            break;
        case "successCopyFailed":
            retryCopy();
            break;
        }
    }

    function retryCopy() {
        if (uiState !== "successCopyFailed" || guarded())
            return;
        if (typeof controller.retryCopy === "function") {
            copyRetried = true;
            controller.retryCopy();
            if (!ctlCopied)
                say(qsTr("Copy failed again. Select the link and press Control C."));
        } else {
            copyUrl();
        }
    }

    function copyUrl() {
        if (resultUrl === "")
            return;
        lastCopied = resultUrl;
        if (useSystemClipboard) {
            clipboardHelper.text = resultUrl;
            clipboardHelper.selectAll();
            clipboardHelper.copy();
            clipboardHelper.deselect();
        }
        flashHint(qsTr("Copied"));
    }

    function setMode(next: string) {
        if (!canEdit() || guarded())
            return;
        if (next === "window") {
            if (windowEnabled)
                controller.chooseWindow();
            else
                flashHint(windowReason);
            return;
        }
        if (next === "display") {
            if (!displayEnabled) {
                flashHint(qsTr("Display capture isn't available on this system."));
                return;
            }
            if (mode !== "display")
                regionSel = selPx;
            mode = "display";
            setSelection(SelectionMath.fullRect(imageWidth, imageHeight), false);
            say((windowSource ? qsTr("Whole window selected, %1 by %2 pixels. Press Enter to upload.")
                              : qsTr("Whole display selected, %1 by %2 pixels. Press Enter to upload.")).arg(imageWidth).arg(imageHeight));
        } else if (mode === "display") {
            mode = "region";
            setSelection(regionSel, true);
            say(selPx !== null ? qsTr("Region mode") : qsTr("Region mode. No selection."));
        }
        focusSelection();
    }

    // Esc and the Discard / Stop upload buttons. Core decides what cancel() means: while
    // uploading it stops the upload and keeps the window, otherwise it closes the window.
    function cancel() {
        if (guarded())
            return;
        if (uiState !== "uploading")
            say(uiState === "successCopyFailed" ? qsTr("Closed. The link was uploaded.")
                : (uiState === "success" ? qsTr("Closed") : qsTr("Screenshot discarded")));
        controller.cancel();
    }

    function adjustAfterError() {
        errorDismissed = true;
        focusSelection();
        say(qsTr("Adjust the selection, then press Enter to upload."));
    }

    function toggleHelp(open: bool) {
        helpOpen = open;
        if (open) {
            helpScroll.contentY = 0;
            helpClose.forceActiveFocus(Qt.TabFocusReason);
        } else
            focusSelection();
    }

    function focusSelection() {
        if (hasRect && uiState !== "uploading" && uiState !== "success")
            selection.forceActiveFocus(Qt.TabFocusReason);
        else
            overlay.forceActiveFocus(Qt.OtherFocusReason);
    }

    // The handle item for "nw", "n", ... (tests and pointer focus).
    function handleItem(name: string): Item {
        return handleRepeater.itemAt(SelectionMath.HANDLES.indexOf(name));
    }

    function focusedHandle(): string {
        var item = root.activeFocusItem;
        return item !== null && item.handleName !== undefined ? String(item.handleName) : "";
    }

    // ---- keyboard (design/requirements.md section 5.1)
    function handleKey(event: var) {
        var key = event.key;
        var ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        var shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        var alt = (event.modifiers & Qt.AltModifier) !== 0;
        if (key === Qt.Key_Tab || key === Qt.Key_Backtab)
            return;
        if (helpOpen) {
            if (key === Qt.Key_Escape || key === Qt.Key_F1 || key === Qt.Key_Question)
                toggleHelp(false);
            event.accepted = true;
            return;
        }
        event.accepted = true;
        if (guarded())
            return;
        if (key === Qt.Key_F1 || key === Qt.Key_Question) {
            toggleHelp(true);
            return;
        }
        if (key === Qt.Key_Escape) {
            if (event.isAutoRepeat)
                return;
            if (dragKind !== "")
                abortDrag();
            else
                cancel();
            return;
        }
        if (key === Qt.Key_Return || key === Qt.Key_Enter) {
            if (!event.isAutoRepeat)     // auto-repeat never confirms
                defaultAction();
            return;
        }
        if (key === Qt.Key_Space)        // Space never confirms from the frame
            return;
        if (ctrl && key === Qt.Key_C) {
            if (uiState === "success" || uiState === "successCopyFailed")
                copyUrl();
            else if (!event.isAutoRepeat)
                copyImage();
            return;
        }
        if (!canEdit())
            return;

        var dx = key === Qt.Key_Left ? -1 : (key === Qt.Key_Right ? 1 : 0);
        var dy = key === Qt.Key_Up ? -1 : (key === Qt.Key_Down ? 1 : 0);
        if (dx !== 0 || dy !== 0) {
            if (alt)
                return;
            var step = shift ? 10 : 1;
            if (selPx === null) {
                mode = "region";
                setSelection(SelectionMath.defaultRect(imageWidth, imageHeight), true);
                focusSelection();
                return;
            }
            if (mode === "display") {    // becomes an editable full-size region
                mode = "region";
                return;
            }
            var handle = focusedHandle();
            if (ctrl)
                setSelection(SelectionMath.resizeFromBottomRight(selPx, dx * step, dy * step, imageWidth, imageHeight, minSelectionPx), true);
            else if (handle !== "")
                setSelection(SelectionMath.nudgeHandle(selPx, handle, dx * step, dy * step, imageWidth, imageHeight, minSelectionPx), true);
            else
                setSelection(SelectionMath.moveRect(selPx, dx * step, dy * step, imageWidth, imageHeight), true);
            return;
        }
        if (ctrl && key === Qt.Key_A) {
            setMode("display");
            return;
        }
        if (ctrl || alt)
            return;
        if (key === Qt.Key_D) {
            setMode("display");
        } else if (key === Qt.Key_R) {
            setMode("region");
        } else if (key === Qt.Key_W) {
            setMode("window");
        } else if (key === Qt.Key_M) {
            magnifierOn = !magnifierOn;
            flashHint(magnifierOn ? qsTr("Magnifier on") : qsTr("Magnifier off"));
        }
    }

    // ---- pointer
    function handleAt(x: real, y: real): string {
        if (!handlesVisible)
            return "";
        for (var i = 0; i < SelectionMath.HANDLES.length; i++) {
            var h = SelectionMath.HANDLES[i];
            var a = SelectionMath.handleAnchor(h);
            if (Math.abs(x - (selLogical.x + a.fx * selLogical.w)) <= 12 && Math.abs(y - (selLogical.y + a.fy * selLogical.h)) <= 12)
                return h;
        }
        return "";
    }

    function insideSelection(x: real, y: real): bool {
        return hasRect && mode === "region" && x >= selLogical.x && x <= selLogical.x + selLogical.w
               && y >= selLogical.y && y <= selLogical.y + selLogical.h;
    }

    function physX(x: real): int {
        return SelectionMath.toPhysical(x, fit.ox, fit.s, imageWidth);
    }

    function physY(y: real): int {
        return SelectionMath.toPhysical(y, fit.oy, fit.s, imageHeight);
    }

    function pressAt(x: real, y: real) {
        if (guarded() || !canEdit() || helpOpen)
            return;
        var handle = handleAt(x, y);
        var inside = handle === "" && insideSelection(x, y);
        dragOrigSel = selPx;
        dragOrigMode = mode;
        dragStartX = x;
        dragStartY = y;
        dragHandle = handle;
        dragStarted = false;
        dragKind = handle !== "" ? "resize" : (inside ? "move" : "new");
        if (handle !== "")
            handleItem(handle).forceActiveFocus(Qt.MouseFocusReason);
        else if (inside)
            selection.forceActiveFocus(Qt.MouseFocusReason);
        else
            overlay.forceActiveFocus(Qt.MouseFocusReason);
    }

    function moveTo(x: real, y: real, square: bool) {
        pointerX = x;
        pointerY = y;
        if (dragKind === "") {
            var h = handleAt(x, y);
            hoverTarget = h !== "" ? h : (insideSelection(x, y) && canEdit() ? "move" : "");
            return;
        }
        if (dragKind === "new") {
            if (!dragStarted && Math.abs(x - dragStartX) < startDragDistance && Math.abs(y - dragStartY) < startDragDistance)
                return;
            dragStarted = true;
            mode = "region";
            setSelection(SelectionMath.rectFromDrag(fit, imageWidth, imageHeight, dragStartX, dragStartY, x, y, square), true);
        } else if (dragKind === "move") {
            setSelection(SelectionMath.moveRect(dragOrigSel, physX(x) - physX(dragStartX), physY(y) - physY(dragStartY),
                                                imageWidth, imageHeight), true);
        } else {
            setSelection(SelectionMath.dragHandle(dragOrigSel, dragHandle, physX(x), physY(y),
                                                  imageWidth, imageHeight, minSelectionPx).rect, true);
        }
    }

    function releaseDrag() {
        if (dragKind === "")
            return;
        var kind = dragKind;
        var started = dragStarted;
        dragKind = "";
        dragStarted = false;
        if (kind !== "new")
            return;
        if (!started) {
            // A click is never a selection and never uploads.
            selPx = dragOrigSel;
            mode = dragOrigMode;
        } else if (!SelectionMath.isValidRect(selPx, minSelectionPx)) {
            selPx = null;
        } else {
            focusSelection();
            if (confirmOnRelease)
                confirmNow();
        }
    }

    function abortDrag() {
        if (dragKind === "")
            return;
        dragKind = "";
        dragStarted = false;
        selPx = dragOrigSel;
        mode = dragOrigMode;
    }

    function contextAction() {
        if (guarded() || helpOpen)
            return;
        if (dragKind !== "") {
            abortDrag();
            return;
        }
        if (!canEdit())
            return;
        if (selPx !== null) {
            selPx = null;
            regionSel = null;
            mode = "region";
            overlay.forceActiveFocus(Qt.OtherFocusReason);
            say(qsTr("Selection cleared"));
        } else {
            cancel();
        }
    }

    visible: false
    flags: Qt.Window | Qt.FramelessWindowHint
    color: "#111315"
    title: qsTr("grab screenshot selection")

    Component.onCompleted: {
        if (has("initialMode") && controller.initialMode === "display" && displayEnabled) {
            mode = "display";
            setSelection(SelectionMath.fullRect(imageWidth, imageHeight), false);
        }
    }

    onVisibleChanged: {
        if (!visible)
            return;
        guardUntil = Date.now() + inputGuardMs;
        overlay.forceActiveFocus(Qt.OtherFocusReason);
        say(windowSource ? qsTr("Window captured. Enter uploads, R selects a region, Escape cancels.")
                         : qsTr("Screenshot captured. Drag or press an arrow key to select, D for full display, Escape to cancel."));
    }

    // Keep key input on the overlay when the focused item disappears with a state change.
    onActiveFocusItemChanged: {
        if (visible && (activeFocusItem === null || activeFocusItem === contentItem))
            overlay.forceActiveFocus(Qt.OtherFocusReason);
    }

    onModeChanged: hintMessage = ""

    onCtlKeyChanged: {
        errorDismissed = false;
        pending = false;
        pendingTimer.stop();
        // Announce after the controller has finished updating its properties.
        Qt.callLater(root.announceController);
    }

    onUiStateChanged: {
        var previous = lastState;
        lastState = uiState;
        hintMessage = "";            // a hint about the previous state would be stale
        if (uiState === "error")
            retryButton.forceActiveFocus(Qt.TabFocusReason);
        else if (uiState === "successCopyFailed")
            copyAgainButton.forceActiveFocus(Qt.TabFocusReason);
        else if (uiState === "uploading" || uiState === "success")
            overlay.forceActiveFocus(Qt.OtherFocusReason);
        else if (previous === "uploading" || previous === "error")
            focusSelection();
        if (uiState !== "successCopyFailed")
            copyRetried = false;
    }

    Timer {
        id: pendingTimer
        interval: 2000
        onTriggered: root.pending = false
    }

    Timer {
        id: hintTimer
        interval: 3500
        onTriggered: root.hintMessage = ""
    }

    Timer {
        id: announceTimer
        onTriggered: {
            if (root.selPx === null)
                return;
            root.lastAnnounce = Date.now();
            root.say(qsTr("Selection %1 by %2 pixels at %3, %4").arg(root.selPx.w).arg(root.selPx.h).arg(root.selPx.x).arg(root.selPx.y));
        }
    }

    TextEdit {
        id: clipboardHelper
        visible: false
        Accessible.ignored: true
    }

    Item {
        id: overlay
        objectName: "overlay"
        anchors.fill: parent
        focus: true

        Keys.onPressed: (event) => root.handleKey(event)

        Accessible.role: Accessible.Pane
        Accessible.name: qsTr("grab screenshot selection")
        Accessible.description: root.hintText
        Accessible.focusable: true

        Item {
            id: content
            anchors.fill: parent
            enabled: !root.helpOpen

            Image {
                id: frame
                objectName: "frame"
                x: root.fit.ox
                y: root.fit.oy
                width: root.fit.dw
                height: root.fit.dh
                source: root.has("imageUrl") ? root.controller.imageUrl : ""
                smooth: false
                mipmap: false
                asynchronous: false
                fillMode: Image.Stretch
                Accessible.ignored: true
            }

            // Scrim: one rectangle without a selection, four around it otherwise.
            Rectangle {
                anchors.fill: parent
                visible: !root.hasRect
                color: root.panelState ? Theme.scrimBusy : Theme.scrim
            }

            Rectangle {
                visible: root.hasRect
                width: parent.width
                height: Math.max(0, root.selLogical.y)
                color: root.panelState && root.uiState !== "error" ? Theme.scrimBusy : Theme.scrim
            }

            Rectangle {
                visible: root.hasRect
                y: root.selLogical.y + root.selLogical.h
                width: parent.width
                height: Math.max(0, parent.height - y)
                color: root.panelState && root.uiState !== "error" ? Theme.scrimBusy : Theme.scrim
            }

            Rectangle {
                visible: root.hasRect
                y: root.selLogical.y
                width: Math.max(0, root.selLogical.x)
                height: root.selLogical.h
                color: root.panelState && root.uiState !== "error" ? Theme.scrimBusy : Theme.scrim
            }

            Rectangle {
                visible: root.hasRect
                x: root.selLogical.x + root.selLogical.w
                y: root.selLogical.y
                width: Math.max(0, parent.width - x)
                height: root.selLogical.h
                color: root.panelState && root.uiState !== "error" ? Theme.scrimBusy : Theme.scrim
            }

            MouseArea {
                id: pointer
                objectName: "pointerArea"
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                hoverEnabled: true
                cursorShape: {
                    switch (root.dragKind !== "" && root.dragKind !== "new" ? (root.dragKind === "move" ? "move" : root.dragHandle) : root.hoverTarget) {
                    case "move": return Qt.SizeAllCursor;
                    case "n":
                    case "s": return Qt.SizeVerCursor;
                    case "e":
                    case "w": return Qt.SizeHorCursor;
                    case "nw":
                    case "se": return Qt.SizeFDiagCursor;
                    case "ne":
                    case "sw": return Qt.SizeBDiagCursor;
                    }
                    return root.canEdit() ? Qt.CrossCursor : Qt.ArrowCursor;
                }

                onPressed: (mouse) => {
                    if (mouse.button === Qt.RightButton)
                        root.contextAction();
                    else
                        root.pressAt(mouse.x, mouse.y);
                }
                onPositionChanged: (mouse) => root.moveTo(mouse.x, mouse.y, (mouse.modifiers & Qt.ShiftModifier) !== 0)
                onReleased: (mouse) => {
                    if (mouse.button === Qt.LeftButton)
                        root.releaseDrag();
                }
                onCanceled: root.abortDrag()
                onExited: {
                    root.pointerX = -1;
                    root.pointerY = -1;
                }
                onDoubleClicked: (mouse) => {
                    if (!root.doubleClickConfirms || mouse.button !== Qt.LeftButton)
                        return;
                    root.releaseDrag();     // the second press may have started a move
                    if (root.uiState === "selected" && root.insideSelection(mouse.x, mouse.y))
                        root.confirmNow();
                }
            }

            // The selection: two-tone border (white inside, black outside) drawn outside the
            // selected pixels, plus 8 handles with 24 x 24 hit areas.
            Item {
                id: selection
                objectName: "selection"
                x: root.selLogical.x
                y: root.selLogical.y
                width: root.selLogical.w
                height: root.selLogical.h
                visible: root.hasRect
                // While a status card is shown, Tab stays inside the card.
                enabled: !root.panelState
                activeFocusOnTab: true

                Accessible.role: Accessible.Graphic
                Accessible.name: root.mode === "display"
                    ? (root.windowSource ? qsTr("Whole window selected") : qsTr("Whole display selected")) : qsTr("Selection")
                Accessible.description: root.hasRect
                    ? qsTr("%1 by %2 pixels at %3, %4").arg(root.selPx.w).arg(root.selPx.h).arg(root.selPx.x).arg(root.selPx.y) : ""
                Accessible.focusable: true

                readonly property int inset: root.mode === "display" ? 2 : 0
                readonly property int ringWidth: selection.activeFocus ? 2 : 1

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: selection.inset - 2 * selection.ringWidth
                    color: "transparent"
                    border.width: selection.ringWidth
                    border.color: "#000000"
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: selection.inset - selection.ringWidth
                    color: "transparent"
                    border.width: selection.ringWidth
                    border.color: "#FFFFFF"
                }

                Repeater {
                    id: handleRepeater
                    model: SelectionMath.HANDLES

                    delegate: Item {
                        id: handle

                        required property string modelData
                        readonly property string handleName: modelData
                        readonly property var anchor: SelectionMath.handleAnchor(modelData)

                        objectName: "handle-" + modelData
                        x: anchor.fx * selection.width - 12
                        y: anchor.fy * selection.height - 12
                        width: 24
                        height: 24
                        visible: root.handlesVisible
                        activeFocusOnTab: true

                        Accessible.role: Accessible.Button
                        Accessible.name: SelectionMath.handleName(modelData)
                        Accessible.description: qsTr("Arrow keys move this edge. Shift moves by 10 pixels.")
                        Accessible.focusable: true

                        Rectangle {
                            anchors.centerIn: parent
                            width: handle.activeFocus ? 12 : 10
                            height: width
                            radius: Theme.radiusHandle
                            color: "#FFFFFF"
                            border.width: 1
                            border.color: "#000000"

                            GFocusRing {
                                active: handle.activeFocus
                                onImage: true
                                radius: Theme.radiusHandle
                            }
                        }
                    }
                }
            }

            // Size readout: always physical pixels.
            Rectangle {
                id: readout
                objectName: "readout"
                visible: root.hasRect
                readonly property bool above: root.selLogical.y - height - 8 >= 4
                x: Math.max(4, Math.min(overlay.width - width - 4, root.selLogical.x + (above ? 0 : 8)))
                y: above ? root.selLogical.y - height - 8 : root.selLogical.y + 8
                width: readoutRow.implicitWidth + 2 * Theme.s3
                height: readoutRow.implicitHeight + 2 * Theme.s1
                radius: Theme.radiusControl
                color: Theme.snipPill
                border.width: 1
                border.color: Theme.snipBorder

                Accessible.role: Accessible.StaticText
                Accessible.name: root.hasRect ? qsTr("%1 pixels at %2").arg(root.readoutText).arg(SelectionMath.positionText(root.selPx)) : ""

                Row {
                    id: readoutRow
                    anchors.centerIn: parent
                    spacing: Theme.s3

                    GText {
                        objectName: "readoutSize"
                        kind: "mono"
                        font.weight: Font.DemiBold
                        color: Theme.snipText
                        text: root.readoutText
                        Accessible.ignored: true
                    }

                    GText {
                        kind: "mono"
                        color: Theme.snipTextMuted
                        text: root.hasRect ? qsTr("at %1").arg(SelectionMath.positionText(root.selPx)) : ""
                        Accessible.ignored: true
                    }
                }
            }

            // Magnifier: 15 x 15 physical pixels at 8x, nearest neighbor.
            Rectangle {
                id: magnifier
                objectName: "magnifier"
                readonly property bool inFrame: root.pointerX >= root.fit.ox && root.pointerX <= root.fit.ox + root.fit.dw
                                                && root.pointerY >= root.fit.oy && root.pointerY <= root.fit.oy + root.fit.dh
                readonly property int px: Math.max(0, Math.min(root.imageWidth - 1, Math.floor((root.pointerX - root.fit.ox) / root.fit.s)))
                readonly property int py: Math.max(0, Math.min(root.imageHeight - 1, Math.floor((root.pointerY - root.fit.oy) / root.fit.s)))
                visible: root.magnifierOn && inFrame && frame.status === Image.Ready
                         && (root.uiState === "initial" || root.uiState === "dragging" || root.uiState === "adjusting")
                x: root.pointerX + 20 + width > overlay.width ? root.pointerX - width - 20 : root.pointerX + 20
                y: root.pointerY + 20 + height > overlay.height ? root.pointerY - height - 20 : root.pointerY + 20
                width: 126
                height: 126 + coords.implicitHeight + 2
                radius: Theme.radiusControl
                color: "#000000"
                border.width: 1
                border.color: "#FFFFFF"
                Accessible.ignored: true

                Item {
                    x: 3
                    y: 3
                    width: 120
                    height: 120
                    clip: true

                    Image {
                        source: magnifier.visible ? frame.source : ""
                        smooth: false
                        mipmap: false
                        width: root.imageWidth * 8
                        height: root.imageHeight * 8
                        x: -(magnifier.px - 7) * 8
                        y: -(magnifier.py - 7) * 8
                        Accessible.ignored: true
                    }

                    Rectangle {
                        x: 55
                        y: 55
                        width: 10
                        height: 10
                        color: "transparent"
                        border.width: 1
                        border.color: "#000000"

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            color: "transparent"
                            border.width: 1
                            border.color: "#FFFFFF"
                        }
                    }
                }

                GText {
                    id: coords
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 124
                    kind: "mono"
                    font.pixelSize: 11
                    color: "#FFFFFF"
                    text: magnifier.px + ", " + magnifier.py
                    Accessible.ignored: true
                }
            }

            // Dock: the toolbar, or the status panel while uploading and afterwards. It sits at
            // the selection (below, above or inside) and at the top center when there is none.
            Item {
                id: dock
                objectName: "dock"
                readonly property var occupied: {
                    var areas = root.handlesVisible ? SelectionMath.handleBoxes(root.selLogical) : [];
                    if (readout.visible)
                        areas.push(SelectionMath.makeRect(readout.x, readout.y, readout.width, readout.height));
                    return areas;
                }
                readonly property var position: root.hasRect && root.uiState !== "dragging"
                    ? SelectionMath.dockPosition(root.selLogical, width, height, overlay.width, overlay.height, 8, 16, occupied)
                    : ({ x: Math.round((overlay.width - width) / 2), y: 16 })
                x: position.x
                y: position.y
                width: root.panelState ? panel.width : toolbar.width
                height: root.panelState ? panel.height : toolbar.height
                visible: root.uiState !== "dragging"

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                }

                Rectangle {
                    id: toolbar
                    objectName: "toolbar"
                    visible: !root.panelState
                    // Collapse steps when the row does not fit (large text, small screens):
                    // 0 = labels and key caps, 1 = labels, 2 = icons only. If icons alone are
                    // still too wide the Flow wraps to a second row.
                    property int level: 0
                    property real fullWidth: 0       // natural width measured at level 0
                    property real labelWidth: 0      // natural width measured at level 1
                    readonly property real avail: Math.max(Theme.controlHeight, overlay.width - 16 - 2 * Theme.s2)
                    readonly property real natural: modeGroup.width + copyImageButton.width + uploadButton.width + cancelButton.width
                                                    + helpButton.width + 4 * toolbarRow.spacing

                    function relevel() {
                        if (level === 0)
                            fullWidth = natural;
                        else if (level === 1)
                            labelWidth = natural;
                        level = fullWidth <= avail ? 0 : (labelWidth === 0 || labelWidth <= avail ? 1 : 2);
                    }

                    onNaturalChanged: Qt.callLater(toolbar.relevel)
                    onAvailChanged: Qt.callLater(toolbar.relevel)

                    width: toolbarRow.width + 2 * Theme.s2
                    height: toolbarRow.height + 2 * Theme.s2
                    radius: Theme.radiusCard
                    color: Theme.snipPanel
                    border.width: 1
                    border.color: Theme.snipBorder

                    Accessible.role: Accessible.ToolBar
                    Accessible.name: qsTr("Capture actions")

                    Flow {
                        id: toolbarRow
                        x: Theme.s2
                        y: Theme.s2
                        width: Math.min(toolbar.natural, toolbar.avail)
                        spacing: Theme.s2

                        Rectangle {
                            id: modeGroup
                            width: modeRow.implicitWidth + 2
                            height: modeRow.implicitHeight + 2
                            radius: Theme.radiusControl + 1
                            color: "transparent"
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.55)

                            Row {
                                id: modeRow
                                x: 1
                                y: 1

                                GButton {
                                    id: modeRegion
                                    objectName: "modeRegion"
                                    showKeyHint: toolbar.level === 0
                                    iconOnly: toolbar.level === 2
                                    onImage: true
                                    variant: "ghost"
                                    iconName: "region"
                                    text: qsTr("Region")
                                    selected: root.mode === "region"
                                    description: qsTr("Select a part of the screen. Shortcut: R.")
                                    Accessible.checkable: true
                                    Accessible.checked: selected
                                    onActivated: root.setMode("region")
                                }

                                GButton {
                                    id: modeDisplay
                                    objectName: "modeDisplay"
                                    showKeyHint: toolbar.level === 0
                                    iconOnly: toolbar.level === 2
                                    onImage: true
                                    variant: "ghost"
                                    iconName: "monitor"
                                    text: root.windowSource ? qsTr("Whole window") : qsTr("Display")
                                    selected: root.mode === "display"
                                    softDisabled: !root.displayEnabled
                                    disabledReason: qsTr("Display capture isn't available on this system.")
                                    description: root.windowSource ? qsTr("Select the whole window. Shortcut D.")
                                                                   : qsTr("Select the whole display. Shortcut: D.")
                                    Accessible.checkable: true
                                    Accessible.checked: selected
                                    onActivated: root.setMode("display")
                                    onRefused: (reason) => root.flashHint(reason)
                                }

                                GButton {
                                    id: modeWindow
                                    objectName: "modeWindow"
                                    showKeyHint: toolbar.level === 0
                                    iconOnly: toolbar.level === 2
                                    onImage: true
                                    variant: "ghost"
                                    iconName: "window"
                                    text: root.windowSource ? qsTr("Choose window") : qsTr("Window")
                                    keyHint: root.windowEnabled ? "W" : qsTr("Unavailable")
                                    softDisabled: !root.windowEnabled
                                    disabledReason: root.windowReason
                                    Accessible.checkable: true
                                    Accessible.checked: false
                                    onActivated: root.setMode("window")
                                    onRefused: (reason) => root.flashHint(reason)
                                }
                            }
                        }

                        GButton {
                            id: copyImageButton
                            objectName: "copyImageButton"
                            visible: typeof root.controller.copyImage === "function"
                            description: qsTr("Copies the image without uploading.")
                            showKeyHint: toolbar.level === 0
                            iconOnly: toolbar.level === 2
                            onImage: true
                            variant: "ghost"
                            iconName: "copy"
                            text: qsTr("Copy image")
                            keyHint: qsTr("Ctrl+C")
                            softDisabled: !(root.uiState === "selected" || root.uiState === "display") || root.pending
                            disabledReason: qsTr("Select an area first")
                            onActivated: root.copyImage()
                            onRefused: (reason) => { if (!root.pending) root.flashHint(reason); }
                        }

                        GButton {
                            id: uploadButton
                            objectName: "uploadButton"
                            showKeyHint: toolbar.level === 0
                            iconOnly: toolbar.level === 2
                            onImage: true
                            variant: "primary"
                            iconName: "upload"
                            text: qsTr("Upload")
                            keyHint: qsTr("Enter")
                            softDisabled: !(root.uiState === "selected" || root.uiState === "display") || root.pending
                            disabledReason: qsTr("Select an area first")
                            onActivated: root.confirmNow()
                            onRefused: (reason) => { if (!root.pending) root.flashHint(reason); }
                        }

                        GButton {
                            id: cancelButton
                            objectName: "cancelButton"
                            showKeyHint: toolbar.level === 0
                            iconOnly: toolbar.level === 2
                            onImage: true
                            variant: "ghost"
                            iconName: "close"
                            text: qsTr("Discard")
                            keyHint: qsTr("Esc")
                            description: qsTr("Closes without uploading. The screenshot is discarded.")
                            onActivated: root.cancel()
                        }

                        GButton {
                            id: helpButton
                            objectName: "helpButton"
                            onImage: true
                            variant: "ghost"
                            iconName: "keyboard"
                            tip: qsTr("Keyboard help (F1)")
                            onActivated: root.toggleHelp(true)
                        }
                    }
                }

                Rectangle {
                    id: panel
                    objectName: "panel"
                    visible: root.panelState
                    width: Math.min(overlay.width - 16, Math.max(360, Math.round(Theme.base * 32)))
                    height: panelColumn.implicitHeight + 2 * Theme.s3
                    radius: Theme.radiusCard
                    color: Theme.snipPanel
                    border.width: 1
                    border.color: Theme.snipBorder

                    ColumnLayout {
                        id: panelColumn
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.s3
                        anchors.leftMargin: Theme.s4
                        anchors.rightMargin: Theme.s4
                        spacing: Theme.s2

                        // ---- uploading
                        RowLayout {
                            visible: root.uiState === "uploading"
                            spacing: Theme.s3

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2

                                GText {
                                    objectName: "uploadLabel"
                                    Layout.fillWidth: true
                                    kind: "strong"
                                    color: Theme.snipText
                                    text: root.ctlProgress >= 1 ? qsTr("Waiting for share link…")
                                          : (root.ctlProgress >= 0
                                             ? qsTr("Uploading… %1%").arg(Math.floor(root.ctlProgress * 100))
                                             : qsTr("Uploading…"))
                                }

                                GProgress {
                                    objectName: "progress"
                                    Layout.fillWidth: true
                                    value: root.ctlProgress >= 1 ? -1 : root.ctlProgress
                                    label: qsTr("Upload progress")
                                }
                            }

                            GButton {
                                id: abortButton
                                objectName: "abortButton"
                                onImage: true
                                text: qsTr("Stop upload")
                                keyHint: qsTr("Esc")
                                description: qsTr("Stops the upload and keeps your selection.")
                                onActivated: root.cancel()
                            }
                        }

                        // ---- error
                        RowLayout {
                            visible: root.uiState === "error"
                            spacing: Theme.s2

                            GIcon {
                                name: "error"
                                color: Theme.snipDanger
                            }

                            GText {
                                Layout.fillWidth: true
                                kind: "strong"
                                color: Theme.snipText
                                text: qsTr("Upload failed")
                            }
                        }

                        GText {
                            objectName: "errorStatus"
                            visible: root.uiState === "error"
                            Layout.fillWidth: true
                            color: Theme.snipText
                            text: root.ctlStatus
                            wrapMode: Text.Wrap
                            Accessible.role: Accessible.AlertMessage
                        }

                        GText {
                            visible: root.uiState === "error"
                            Layout.fillWidth: true
                            kind: "caption"
                            color: Theme.snipTextMuted
                            text: qsTr("If the server address or token changed, run \"grab settings\" and fix it there. Otherwise choose Retry; your selection is kept.")
                        }

                        GText {
                            objectName: "errorLockNote"
                            visible: root.uiState === "error"
                            Layout.fillWidth: true
                            kind: "caption"
                            color: Theme.snipTextMuted
                            text: root.mode === "display" ? qsTr("The whole display stays selected.")
                                                          : qsTr("Selection kept. Choose Adjust selection to change it.")
                        }

                        // Reading order equals Tab order: Retry, Adjust selection, Discard. When the
                        // row does not fit, the buttons stack instead of leaving one alone on a row.
                        Flow {
                            id: errorActions
                            objectName: "errorActions"
                            visible: root.uiState === "error"
                            Layout.fillWidth: true
                            readonly property real natural: retryButton.width + adjustButton.width + errorCancelButton.width + 2 * spacing
                            flow: natural <= width ? Flow.LeftToRight : Flow.TopToBottom
                            spacing: Theme.s2

                            GButton {
                                id: retryButton
                                objectName: "retryButton"
                                onImage: true
                                variant: "primary"
                                iconName: "retry"
                                text: qsTr("Retry")
                                keyHint: qsTr("Enter")
                                softDisabled: root.pending
                                description: qsTr("Uploads the same selection again.")
                                onActivated: root.confirmNow()
                            }

                            GButton {
                                id: adjustButton
                                objectName: "adjustButton"
                                onImage: true
                                iconName: "region"
                                text: qsTr("Adjust selection")
                                description: qsTr("Puts this message aside so that you can change the selection, then upload again.")
                                onActivated: root.adjustAfterError()
                            }

                            GButton {
                                id: errorCancelButton
                                objectName: "errorCancelButton"
                                onImage: true
                                variant: "ghost"
                                text: qsTr("Discard")
                                keyHint: qsTr("Esc")
                                description: qsTr("Closes and discards this screenshot.")
                                onActivated: root.cancel()
                            }
                        }

                        // ---- success, link copied
                        RowLayout {
                            visible: root.uiState === "success"
                            spacing: Theme.s3

                            GIcon {
                                name: "check"
                                size: Math.round(Theme.base * 1.7)
                                color: Theme.snipSuccess
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                GText {
                                    objectName: "successTitle"
                                    kind: "strong"
                                    color: Theme.snipText
                                    text: qsTr("Link copied")
                                }

                                GText {
                                    objectName: "successUrl"
                                    Layout.fillWidth: true
                                    kind: "mono"
                                    color: Theme.snipText
                                    text: root.resultUrl
                                    wrapMode: Text.NoWrap
                                    elide: Text.ElideMiddle
                                }
                            }
                        }

                        // ---- success, copy failed
                        RowLayout {
                            visible: root.uiState === "successCopyFailed"
                            spacing: Theme.s2

                            GIcon {
                                name: "warning"
                                color: Theme.snipWarning
                            }

                            GText {
                                objectName: "copyFailedTitle"
                                Layout.fillWidth: true
                                kind: "strong"
                                color: Theme.snipText
                                text: qsTr("Copy failed — copy manually")
                            }
                        }

                        GText {
                            objectName: "copyFailedDetail"
                            visible: root.uiState === "successCopyFailed"
                            Layout.fillWidth: true
                            kind: "caption"
                            color: Theme.snipTextMuted
                            text: root.copyRetried
                                  ? qsTr("Still couldn't copy the link. Select it below and press Ctrl+C.")
                                  : qsTr("The upload finished, but grab couldn't put the link on the clipboard. Select the link and press Ctrl+C, or try again.")
                        }

                        GTextField {
                            id: resultUrlField
                            objectName: "resultUrlField"
                            visible: root.uiState === "successCopyFailed"
                            Layout.fillWidth: true
                            readOnly: true
                            label: qsTr("Share link")
                            text: root.resultUrl
                            color: "#FFFFFF"
                            background: Rectangle {
                                radius: Theme.radiusControl
                                color: "#000000"
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.55)

                                GFocusRing {
                                    active: resultUrlField.activeFocus
                                    onImage: true
                                }
                            }
                            onActiveFocusChanged: if (activeFocus) selectAll()
                        }

                        RowLayout {
                            visible: root.uiState === "successCopyFailed"
                            spacing: Theme.s2

                            Item {
                                Layout.fillWidth: true
                            }

                            GButton {
                                id: closeButton
                                objectName: "closeButton"
                                onImage: true
                                variant: "ghost"
                                text: qsTr("Close")
                                keyHint: qsTr("Esc")
                                onActivated: root.cancel()
                            }

                            GButton {
                                id: copyAgainButton
                                objectName: "copyAgainButton"
                                onImage: true
                                variant: "primary"
                                iconName: "copy"
                                text: qsTr("Copy again")
                                keyHint: qsTr("Enter")
                                description: qsTr("Tries to put the link on the clipboard again.")
                                onActivated: root.retryCopy()
                            }
                        }
                    }
                }
            }

            // Let the hint step aside when both edges are occupied.
            Rectangle {
                id: hint
                objectName: "hint"
                function clearAt(top: real): bool {
                    const area = SelectionMath.makeRect(x, top, width, height);
                    return !dock.occupied.some(item => SelectionMath.overlaps(area, item))
                        && (!dock.visible || !SelectionMath.overlaps(area,
                            SelectionMath.makeRect(dock.x, dock.y, dock.width, dock.height)));
                }
                readonly property real bottomY: overlay.height - height - Theme.s4
                readonly property bool atBottom: clearAt(bottomY)
                visible: root.hintText !== "" && (atBottom || clearAt(Theme.s4))
                anchors.horizontalCenter: parent.horizontalCenter
                y: atBottom ? bottomY : Theme.s4
                width: Math.min(overlay.width - 32, hintLabel.implicitWidth + 2 * Theme.s4)
                height: hintLabel.height + 2 * Theme.s1
                radius: Math.min(height / 2, 16)
                color: Theme.snipPill
                border.width: 1
                border.color: root.hintMessage !== "" ? "#FFFFFF" : Theme.snipBorder

                GText {
                    id: hintLabel
                    objectName: "hintLabel"
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, overlay.width - 32 - 2 * Theme.s4)
                    horizontalAlignment: Text.AlignHCenter
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: Theme.snipText
                    font.weight: root.hintMessage !== "" ? Font.DemiBold : Font.Normal
                    text: root.hintText
                }
            }

            // Mirrors the last announcement for assistive technology that polls instead of
            // listening for announcements.
            GText {
                objectName: "live"
                width: 1
                height: 1
                opacity: 0
                text: root.liveText
                Accessible.role: Accessible.StaticText
                Accessible.name: root.liveText
            }
        }

        // Help: the key reference. Esc closes it without cancelling the snip.
        Rectangle {
            id: helpSheet
            objectName: "helpSheet"
            visible: root.helpOpen
            anchors.centerIn: parent
            width: Math.min(overlay.width - 32, Math.round(Theme.base * 40))
            height: Math.min(overlay.height - 32, helpColumn.implicitHeight + helpClose.height + 3 * Theme.s5)
            radius: Theme.radiusCard
            color: Theme.snipPanel
            border.width: 1
            border.color: Theme.snipBorder
            clip: true

            Accessible.role: Accessible.Dialog
            Accessible.name: qsTr("Keys")

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
            }

            Flickable {
                id: helpScroll
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: helpClose.top
                anchors.margins: Theme.s5
                contentWidth: width
                contentHeight: helpColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}

                ColumnLayout {
                    id: helpColumn
                    width: helpScroll.width
                    spacing: Theme.s2

                    GText {
                        kind: "title"
                        color: Theme.snipText
                        text: qsTr("Keys")
                    }

                    Repeater {
                        model: [
                            { keys: qsTr("Enter"), what: qsTr("Upload the selection (the only way to upload, with the Upload button)") },
                            { keys: qsTr("Esc"), what: qsTr("Cancel the drag, cancel the upload, or close") },
                            { keys: qsTr("Arrows"), what: qsTr("Create a selection, then move it by 1 pixel") },
                            { keys: qsTr("Shift+Arrows"), what: qsTr("Move by 10 pixels") },
                            { keys: qsTr("Ctrl+Arrows"), what: qsTr("Resize from the bottom-right corner (with Shift: 10 pixels)") },
                            { keys: qsTr("Tab"), what: qsTr("Selection, its 8 handles, then the toolbar. Arrows move a focused handle.") },
                            { keys: qsTr("D or Ctrl+A"), what: qsTr("Whole display") },
                            { keys: qsTr("R"), what: qsTr("Region") },
                            { keys: qsTr("W"), what: qsTr("Window (not available yet)") },
                            { keys: qsTr("M"), what: qsTr("Magnifier on or off") },
                            { keys: qsTr("Ctrl+C"), what: qsTr("Copy the image without uploading, or the link after upload") },
                            { keys: qsTr("Right-click"), what: qsTr("Clear the selection, or close when there is none") },
                            { keys: qsTr("F1 or ?"), what: qsTr("Show or hide this list") }
                        ]

                        delegate: RowLayout {
                            id: keyRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.s4

                            Accessible.role: Accessible.StaticText
                            Accessible.name: keyRow.modelData.keys + ": " + keyRow.modelData.what

                            GText {
                                Layout.preferredWidth: Math.round(Theme.base * 9)
                                Layout.alignment: Qt.AlignTop
                                kind: "mono"
                                color: Theme.snipText
                                text: keyRow.modelData.keys
                                Accessible.ignored: true
                            }

                            GText {
                                Layout.fillWidth: true
                                color: Theme.snipTextMuted
                                text: keyRow.modelData.what
                                Accessible.ignored: true
                            }
                        }
                    }
                }
            }

            GButton {
                id: helpClose
                objectName: "helpClose"
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Theme.s5
                onImage: true
                text: qsTr("Close")
                keyHint: qsTr("Esc")
                onActivated: root.toggleHelp(false)
            }
        }
    }
}
