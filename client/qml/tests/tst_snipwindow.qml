import QtQuick
import QtTest
import ".."
import "../components"
import "../logic/SelectionMath.js" as SelectionMath
import "fixtures"

// SnipWindow against fixture controllers (criteria SNIP-*, FLOW-01..05).
Item {
    id: top
    width: 200
    height: 100

    Component {
        id: fixtureComponent
        SnipFixture {}
    }

    Component {
        id: minimalComponent
        SnipFixtureMinimal {}
    }

    Component {
        id: windowComponent
        SnipWindow {
            useSystemClipboard: false
        }
    }

    TestCase {
        id: testCase
        name: "SnipWindow"
        when: windowShown

        property var win: null
        property var fixture: null
        property var overlay: null

        // Opens a snip window showing a 1920x1080 frame (unless told otherwise) and waits until the
        // input guard has passed. Pass waitForGuard = false to test the guard itself.
        // Expected values are always computed from the real window geometry (win.fit), never
        // from an assumed screen size or scale factor.
        function open(windowProps, fixtureProps, fixtureComp, waitForGuard) {
            fixture = createTemporaryObject(fixtureComp || fixtureComponent, top, fixtureProps || {});
            var props = windowProps || {};
            props.controller = fixture;
            if (props.width === undefined)
                props.width = 1000;
            if (props.height === undefined)
                props.height = 700;
            win = createTemporaryObject(windowComponent, top, props);
            verify(win !== null);
            compare(win.visible, false);              // C++ shows it
            win.visible = true;
            win.requestActivate();
            overlay = findChild(win, "overlay");
            verify(overlay !== null);
            tryVerify(function () { return win.active && win.activeFocusItem !== null; }, 10000);
            tryVerify(function () { return overlay.width > 0 && overlay.height > 0; }, 10000);
            if (waitForGuard !== false)
                tryVerify(function () { return !win.guarded(); }, 10000);
            return win;
        }

        function child(name) {
            var item = name.indexOf("handle-") === 0 ? win.handleItem(name.slice(7)) : findChild(win, name);
            verify(item !== null, "missing item " + name);
            return item;
        }

        function drag(x0, y0, x1, y1) {
            mousePress(overlay, x0, y0);
            mouseMove(overlay, (x0 + x1) / 2, (y0 + y1) / 2);
            mouseMove(overlay, x1, y1);
            mouseRelease(overlay, x1, y1);
        }

        // The physical rect a drag between two logical points must produce: each edge is
        // round((p - offset) / scale), clamped to the frame.
        function expected(x0, y0, x1, y1) {
            var f = win.fit, iw = fixture.imageWidth, ih = fixture.imageHeight;
            function px(p, o, max) { return Math.max(0, Math.min(max, Math.round((p - o) / f.s))); }
            var ax = px(x0, f.ox, iw), bx = px(x1, f.ox, iw), ay = px(y0, f.oy, ih), by = px(y1, f.oy, ih);
            return [Math.min(ax, bx), Math.min(ay, by), Math.abs(bx - ax), Math.abs(by - ay)];
        }

        // Logical point for a physical position (to aim the pointer at the selection).
        function lx(physical) { return win.fit.ox + physical * win.fit.s; }
        function ly(physical) { return win.fit.oy + physical * win.fit.s; }

        function sel() {
            return win.selPx === null ? null : [win.selPx.x, win.selPx.y, win.selPx.w, win.selPx.h];
        }

        // Clicks the middle of an item once pending layout work is done, so the click cannot
        // land on a position the item is about to leave (a card appearing, a banner sliding in).
        function click(item) {
            verify(item !== null);
            tryVerify(function () { return item.visible && item.width > 0 && !isPolishScheduled(win); }, 10000);
            mouseClick(item);
        }

        function cleanup() {
            Theme.textScale = 1.0;
            if (win)
                win.visible = false;
        }

        // ---------------------------------------------------------------- contract basics
        function test_startsHiddenAndNeverClosesItself() {
            open();
            fixture.confirmCount = 0;
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            fixture.finishSuccess(true);
            compare(win.uiState, "success");
            compare(win.visible, true);               // SNIP-19: closing is left to core
            compare(fixture.cancelCount, 0);
        }

        // ---------------------------------------------------------------- no accidental upload
        function test_clickCreatesNothing() {            // SNIP-01
            open();
            mouseClick(overlay, 400, 300);
            compare(win.uiState, "initial");
            compare(win.selPx, null);
            compare(fixture.confirmCount + fixture.confirmFullCount, 0);
        }

        function test_enterWithoutSelectionOnlyHints() { // SNIP-02
            open();
            keyClick(Qt.Key_Return);
            compare(fixture.confirmCount + fixture.confirmFullCount, 0);
            compare(win.hintText, "Select an area first");
            compare(win.liveText, "Select an area first");
            compare(child("hintLabel").text, "Select an area first");
        }

        function test_tinyDragIsNotASelection() {        // SNIP-03: under 4x4 physical pixels
            open();
            mousePress(overlay, 300, 300);
            mouseMove(overlay, 360, 300 + 2 * win.fit.s);    // a real drag, but only 2 physical px tall
            compare(win.uiState, "dragging");
            verify(win.selPx.h < win.minSelectionPx);
            mouseRelease(overlay, 360, 300 + 2 * win.fit.s);
            compare(win.uiState, "initial");
            compare(win.selPx, null);
            compare(fixture.confirmCount, 0);
        }

        function test_releaseAndDoubleClickDoNotConfirm() {  // SNIP-04 defaults
            open();
            drag(200, 200, 600, 500);
            compare(win.uiState, "selected");
            mouseDoubleClickSequence(overlay, 400, 350);
            mouseClick(overlay, 400, 350);
            compare(fixture.confirmCount, 0);
        }

        function test_doubleClickConfirmsWhenEnabled() {     // SNIP-04
            open({ doubleClickConfirms: true });
            drag(200, 200, 600, 500);
            mouseDoubleClickSequence(overlay, 900, 700);     // outside: never
            compare(fixture.confirmCount, 0);
            mouseDoubleClickSequence(overlay, 400, 350);
            compare(fixture.confirmCount, 1);
        }

        function test_confirmOnReleaseWhenEnabled() {        // SNIP-04
            open({ confirmOnRelease: true });
            drag(200, 200, 600, 500);
            compare(fixture.confirmCount, 1);
        }

        function test_doubleEnterConfirmsOnce() {            // SNIP-05
            open();
            drag(200, 200, 600, 500);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Enter);
            verify(!child("uploadButton").visible);          // no second way in while uploading
            win.confirmNow();
            compare(fixture.confirmCount, 1);
        }

        function test_pendingReleasesWhenControllerIgnoresConfirm() {
            open(null, null, minimalComponent);
            drag(200, 200, 600, 500);
            keyClick(Qt.Key_Return);
            compare(fixture.confirmCount, 1);
            compare(win.uiState, "uploading");               // derived from busy alone
            fixture.busy = false;
            compare(win.uiState, "selected");
            keyClick(Qt.Key_Return);
            compare(fixture.confirmCount, 2);
        }

        function test_inputGuardAndAutoRepeat() {            // SNIP-06
            open({ inputGuardMs: 600000 }, null, null, false);
            verify(win.guarded());
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Escape);
            mouseClick(overlay, 300, 300);
            drag(200, 200, 400, 400);
            compare(win.selPx, null);
            compare(fixture.confirmCount, 0);
            compare(fixture.cancelCount, 0);
            win.guardUntil = 0;                              // the guard has passed
            verify(!win.guarded());
            keyClick(Qt.Key_Right);
            verify(win.selPx !== null);
            win.handleKey({ key: Qt.Key_Return, modifiers: Qt.NoModifier, isAutoRepeat: true, accepted: false });
            compare(fixture.confirmCount, 0);                // auto-repeat Enter never confirms
            keyClick(Qt.Key_Return);
            compare(fixture.confirmCount, 1);
        }

        // ---------------------------------------------------------------- Esc and right-click
        function test_escWhileDraggingKeepsWindow() {        // SNIP-07
            open();
            mousePress(overlay, 200, 200);
            mouseMove(overlay, 400, 400);
            compare(win.uiState, "dragging");
            keyClick(Qt.Key_Escape);
            compare(win.uiState, "initial");
            compare(fixture.cancelCount, 0);
            mouseRelease(overlay, 400, 400);
            compare(win.selPx, null);
            keyClick(Qt.Key_Escape);
            compare(fixture.cancelCount, 1);
            compare(fixture.confirmCount, 0);                // FLOW-03
        }

        function test_escInSelectedCancelsOnce() {           // SNIP-07
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Escape);
            compare(fixture.cancelCount, 1);
            compare(fixture.closeRequests, 1);
        }

        function test_rightClick() {                         // SNIP-08
            open();
            drag(200, 200, 600, 500);
            mouseClick(overlay, 300, 300, Qt.RightButton);
            compare(win.selPx, null);
            compare(fixture.cancelCount, 0);
            mouseClick(overlay, 300, 300, Qt.RightButton);
            compare(fixture.cancelCount, 1);
        }

        // ---------------------------------------------------------------- geometry through the window
        function test_scaleFactors_data() {                  // DPI-01, DPI-03 through the window
            return [
                { tag: "1", k: 1 }, { tag: "1.25", k: 1.25 }, { tag: "1.5", k: 1.5 }, { tag: "2", k: 2 }
            ];
        }

        function test_scaleFactors(data) {
            // The frame has k physical pixels per logical pixel of a 1000x700 window. If the
            // platform gives the window another size, the fit changes and expected() follows it.
            open({ width: 1000, height: 700 }, { imageWidth: 1000 * data.k, imageHeight: 700 * data.k });
            drag(100, 80, 500, 400);
            compare(sel(), expected(100, 80, 500, 400));
            if (overlay.width === 1000 && overlay.height === 700)
                compare(sel(), [100 * data.k, 80 * data.k, 400 * data.k, 320 * data.k]);
            compare(win.readoutText, win.selPx.w + " \u00D7 " + win.selPx.h);
            compare(child("readoutSize").text, win.readoutText);
            keyClick(Qt.Key_Return);
            compare(fixture.confirmCount, 1);
            var a = fixture.lastConfirm;
            fuzzyCompare(a[4], win.fit.dw, 0.001);
            fuzzyCompare(a[5], win.fit.dh, 0.001);
            verify(SelectionMath.sameRect(SelectionMath.coreCropCover(a, fixture.imageWidth, fixture.imageHeight), win.selPx));
            verify(SelectionMath.sameRect(SelectionMath.coreCrop(a, fixture.imageWidth, fixture.imageHeight), win.selPx));
        }

        function test_letterbox() {                          // DPI-04, SNIP-21
            open({ width: 1000, height: 700 }, { imageWidth: 3000, imageHeight: 600 });   // very wide frame: bars above and below
            verify(win.fit.oy > 20);
            var frame = child("frame");
            fuzzyCompare(frame.y, win.fit.oy, 0.001);
            fuzzyCompare(frame.height, win.fit.dh, 0.001);
            fuzzyCompare(frame.width, overlay.width, 0.001);
            drag(300, 5, 600, overlay.height - 5);           // starts and ends in the bars
            compare(win.selPx.y, 0);
            compare(win.selPx.h, 600);
            compare(sel(), expected(300, 5, 600, overlay.height - 5));
            keyClick(Qt.Key_Return);
            var a = fixture.lastConfirm;
            fuzzyCompare(a[5], win.fit.dh, 0.001);
            verify(a[1] >= 0 && a[1] < 0.01);                // relative to the image, not the window
            verify(SelectionMath.sameRect(SelectionMath.coreCropCover(a, 3000, 600), win.selPx));
        }

        function test_copyDisplayWithoutUploading() {
            open();
            keyClick(Qt.Key_D);
            mouseClick(child("copyImageButton"));
            compare(fixture.imageCopied, [0, 0, 1920, 1080]);
            compare(fixture.confirmCount + fixture.confirmFullCount, 0);
        }

        function test_displayReadout() {                     // DPI-06, SNIP-13
            open();
            keyClick(Qt.Key_D);
            compare(win.uiState, "display");
            compare(win.readoutText, "1920 × 1080");
            compare(fixture.confirmFullCount, 0);
            keyClick(Qt.Key_Return);
            compare(fixture.confirmFullCount, 1);
            compare(fixture.confirmCount, 0);
        }

        function test_ctrlASelectsDisplay() {
            open();
            keyClick(Qt.Key_A, Qt.ControlModifier);
            compare(win.mode, "display");
            keyClick(Qt.Key_R);
            compare(win.mode, "region");
            compare(win.selPx, null);
        }

        // ---------------------------------------------------------------- keyboard selection
        function test_arrowCreatesDefaultThenNudges() {      // SNIP-09, F2
            open(null, { imageWidth: 2560, imageHeight: 1440 });
            keyClick(Qt.Key_Left);
            compare(sel(), [640, 360, 1280, 720]);           // first arrow only creates
            keyClick(Qt.Key_Right);
            compare(sel(), [641, 360, 1280, 720]);
            keyClick(Qt.Key_Down, Qt.ShiftModifier);
            compare(sel(), [641, 370, 1280, 720]);
            for (var i = 0; i < 80; i++)
                keyClick(Qt.Key_Right, Qt.ShiftModifier);
            compare(sel(), [1280, 370, 1280, 720]);          // clamps at the edge without shrinking
            verify(child("selection").activeFocus);
        }

        function test_ctrlArrowResizes() {                   // SNIP-10
            open(null, { imageWidth: 2560, imageHeight: 1440 });
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Right, Qt.ControlModifier);
            compare(sel(), [640, 360, 1281, 720]);
            keyClick(Qt.Key_Up, Qt.ControlModifier | Qt.ShiftModifier);
            compare(sel(), [640, 360, 1281, 710]);
        }

        function test_tabOrderAndHandleNudge() {             // SNIP-11, A11Y-03
            open();
            keyClick(Qt.Key_Right);
            var order = ["selection", "handle-nw", "handle-n", "handle-ne", "handle-e", "handle-se", "handle-s",
                         "handle-sw", "handle-w", "modeRegion", "modeDisplay", "modeWindow", "copyImageButton", "uploadButton",
                         "cancelButton", "helpButton", "selection"];
            compare(win.activeFocusItem.objectName, order[0]);
            for (var i = 1; i < order.length; i++) {
                keyClick(Qt.Key_Tab);
                compare(win.activeFocusItem.objectName, order[i]);
            }
            for (var k = 0; k < 5; k++)
                keyClick(Qt.Key_Tab);
            compare(win.activeFocusItem.objectName, "handle-se");
            var before = sel();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Down, Qt.ShiftModifier);
            compare(sel(), [before[0], before[1], before[2] + 1, before[3] + 10]);
            keyClick(Qt.Key_Backtab);
            compare(win.activeFocusItem.objectName, "handle-e");
            keyClick(Qt.Key_Return);                         // Enter on a handle confirms the selection
            compare(fixture.confirmCount, 1);
        }

        function test_handlesHaveLargeHitAreasAndNames() {   // A11Y-12
            open();
            keyClick(Qt.Key_Right);
            for (var i = 0; i < SelectionMath.HANDLES.length; i++) {
                var h = child("handle-" + SelectionMath.HANDLES[i]);
                verify(h.width >= 24 && h.height >= 24);
                verify(h.Accessible.name !== "");
            }
        }

        function test_pointerMoveAndResize() {
            open({ width: 1000, height: 700 }, { imageWidth: 2000, imageHeight: 1400 });
            drag(200, 200, 600, 500);
            compare(sel(), expected(200, 200, 600, 500));
            var r = win.selPx;
            // Inside: move by a whole number of physical pixels, size unchanged.
            var cx = lx(r.x + r.w / 2), cy = ly(r.y + r.h / 2);
            drag(cx, cy, cx + 50 * win.fit.s, cy + 30 * win.fit.s);
            compare(sel(), [r.x + 50, r.y + 30, r.w, r.h]);
            // SE handle: resize.
            r = win.selPx;
            drag(lx(r.x + r.w), ly(r.y + r.h), lx(r.x + r.w + 40), ly(r.y + r.h + 20));
            compare(sel(), [r.x, r.y, r.w + 40, r.h + 20]);
            // SE handle dragged past the NW corner: the rect flips, width and height stay positive.
            r = win.selPx;
            drag(lx(r.x + r.w), ly(r.y + r.h), lx(r.x - 100), ly(r.y - 60));
            compare(sel(), [r.x - 100, r.y - 60, 100, 60]);
            // Outside: a new selection replaces the old one.
            drag(lx(1500), ly(1000), lx(1700), ly(1200));
            compare(sel(), [1500, 1000, 200, 200]);
            compare(win.uiState, "selected");
            compare(fixture.confirmCount + fixture.confirmFullCount, 0);   // FLOW-02: pointer work never uploads
        }

        // ---------------------------------------------------------------- modes and capabilities
        function test_windowModeIsDisabledWithReason() {     // SNIP-12
            open();
            var region = child("modeRegion"), display = child("modeDisplay"), windowButton = child("modeWindow");
            verify(region.visible && display.visible && windowButton.visible);
            verify(windowButton.softDisabled);
            verify(!display.softDisabled);
            var reason = "Window capture isn't available on this system yet. Region and Display work.";
            compare(windowButton.Accessible.description, reason);
            keyClick(Qt.Key_W);
            compare(win.mode, "region");
            compare(child("hintLabel").text, reason);
            compare(win.liveText, reason);
            win.hintMessage = "";
            click(windowButton);
            compare(win.mode, "region");
            compare(win.hintText, reason);
            compare(fixture.confirmCount + fixture.confirmFullCount, 0);
        }

        function test_withoutCapabilitiesOnlyRegionWorks() { // SNIP-12
            open(null, null, minimalComponent);
            verify(child("modeDisplay").softDisabled);
            verify(child("modeWindow").softDisabled);
            keyClick(Qt.Key_D);
            compare(win.mode, "region");
            compare(win.selPx, null);
            keyClick(Qt.Key_Right);
            compare(win.uiState, "selected");
        }

        function test_displayDisabledWhenCapabilityFalse() {
            open(null, { capabilities: { region: true, fullDisplay: false } });
            verify(child("modeDisplay").softDisabled);
            keyClick(Qt.Key_D);
            compare(win.mode, "region");
        }

        // ---------------------------------------------------------------- uploading
        function test_busyState() {                          // SNIP-14
            open();
            drag(200, 200, 600, 500);
            var before = sel();
            keyClick(Qt.Key_Return);
            compare(win.uiState, "uploading");
            verify(!child("handle-se").visible);
            verify(child("abortButton").visible);
            verify(!child("uploadButton").visible);
            var progress = child("progress");
            verify(progress.indeterminate);
            compare(child("uploadLabel").text, "Uploading…");
            fixture.progress = 0.4;
            verify(!progress.indeterminate);
            compare(child("uploadLabel").text, "Uploading… 40%");
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_D);
            drag(100, 100, 300, 300);
            compare(sel(), before);
            compare(fixture.confirmCount, 1);
            compare(win.hintText, "Esc stops the upload");
        }

        function test_escWhileBusyAbortsAndKeepsSelection() {   // SNIP-15, FLOW-05
            open();
            drag(200, 200, 600, 500);
            var before = sel();
            keyClick(Qt.Key_Return);
            var first = fixture.lastConfirm;
            keyClick(Qt.Key_Escape);
            compare(fixture.cancelCount, 1);
            compare(fixture.closeRequests, 0);
            compare(win.visible, true);
            compare(win.uiState, "selected");
            compare(sel(), before);
            tryCompare(win, "liveText", "Upload canceled.", 10000);
            keyClick(Qt.Key_Return);
            compare(fixture.confirmCount, 2);
            compare(fixture.lastConfirm, first);
            fixture.finishError("x");
            keyClick(Qt.Key_Escape);
            compare(fixture.cancelCount, 2);
            compare(fixture.closeRequests, 1);               // the second Esc, now idle, dismisses
        }

        // ---------------------------------------------------------------- error and retry
        function test_errorThenRetry() {                     // SNIP-16, FLOW-04
            open();
            drag(200, 200, 600, 500);
            keyClick(Qt.Key_Return);
            var first = fixture.lastConfirm;
            var text = "The server rejected the upload token. Check it in grab settings.";
            fixture.finishError(text);
            compare(win.uiState, "error");
            compare(child("errorStatus").text, text);        // verbatim
            verify(child("errorStatus").visible);
            verify(!child("handle-nw").visible);             // handles rest while the card is shown
            verify(child("retryButton").activeFocus);
            tryVerify(function () { return win.liveText.indexOf(text) >= 0; }, 10000);
            keyClick(Qt.Key_Return);
            compare(fixture.confirmCount, 2);
            compare(fixture.lastConfirm, first);
            fixture.finishSuccess(true);
            compare(win.uiState, "success");
        }

        function test_retryRepeatsConfirmFull() {            // SNIP-16
            open();
            keyClick(Qt.Key_D);
            keyClick(Qt.Key_Return);
            fixture.finishError("Server returned 500.");
            click(child("retryButton"));
            compare(fixture.confirmFullCount, 2);
            compare(fixture.confirmCount, 0);
        }

        function test_editAfterErrorConfirmsEditedRect() {   // SNIP-17
            open();
            drag(200, 200, 600, 500);
            var before = sel();
            keyClick(Qt.Key_Return);
            fixture.finishError("Server returned 500.");
            keyClick(Qt.Key_Right, Qt.ShiftModifier);        // inert while the card is shown
            drag(lx(before[0] + 20), ly(before[1] + 20), lx(before[0] + 60), ly(before[1] + 60));
            compare(sel(), before);
            click(child("adjustButton"));
            compare(win.uiState, "selected");
            verify(child("handle-se").visible);
            verify(child("selection").activeFocus);
            keyClick(Qt.Key_Right, Qt.ShiftModifier);
            compare(sel(), [before[0] + 10, before[1], before[2], before[3]]);
            keyClick(Qt.Key_Return);
            compare(fixture.confirmCount, 2);
            verify(SelectionMath.sameRect(SelectionMath.coreCropCover(fixture.lastConfirm, fixture.imageWidth, fixture.imageHeight), win.selPx));
        }

        function test_tabStaysInTheErrorCard() {             // R1-06
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            fixture.finishError("Server returned 500.");
            var order = ["retryButton", "adjustButton", "errorCancelButton", "retryButton", "adjustButton"];
            compare(win.activeFocusItem.objectName, order[0]);
            for (var i = 1; i < order.length; i++) {
                keyClick(Qt.Key_Tab);
                compare(win.activeFocusItem.objectName, order[i]);
            }
            keyClick(Qt.Key_Backtab);
            compare(win.activeFocusItem.objectName, "retryButton");
        }

        function test_errorCardReadingOrderEqualsTabOrder_data() {   // R2-01
            return [{ tag: "wide", width: 1000 }, { tag: "narrow", width: 420 }];
        }

        function test_errorCardReadingOrderEqualsTabOrder(data) {
            open({ width: data.width, height: 700 });
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            fixture.finishError("Server returned 500.");
            var names = ["retryButton", "adjustButton", "errorCancelButton"];
            tryVerify(function () { return !isPolishScheduled(win) && child("retryButton").width > 0; }, 10000);
            verify(child("retryButton").activeFocus);        // the primary action starts focused
            var points = [];
            for (var i = 0; i < names.length; i++) {
                compare(win.activeFocusItem.objectName, names[i]);
                var b = child(names[i]);
                var p = b.mapToItem(overlay, 0, 0);
                verify(p.x >= -0.5 && p.x + b.width <= overlay.width + 0.5, names[i] + " leaves the window");
                points.push({ x: p.x, y: p.y, h: b.height });
                keyClick(Qt.Key_Tab);
            }
            // Reading order: each button is to the right of the previous one on the same row,
            // or on a later row. Either all three share a row or each has its own.
            var sameRow = 0;
            for (var k = 1; k < points.length; k++) {
                if (Math.abs(points[k].y - points[k - 1].y) < 1) {
                    verify(points[k].x > points[k - 1].x, names[k] + " is not after " + names[k - 1]);
                    sameRow++;
                } else {
                    verify(points[k].y >= points[k - 1].y + points[k - 1].h - 0.5, names[k] + " is not below " + names[k - 1]);
                }
            }
            verify(sameRow === 0 || sameRow === 2, "one button is left alone on a row");
        }

        function test_lockedSelectionHasAVisibleNote() {     // R2-03
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            fixture.finishError("Server returned 500.");
            var note = child("errorLockNote");
            verify(note.visible);
            compare(note.text, "Selection kept. Choose Adjust selection to change it.");
            verify(!child("handle-se").visible);
            click(child("adjustButton"));
            verify(!note.visible);
        }

        function test_canceledUploadShowsAHint() {           // R2-02
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Escape);
            compare(win.uiState, "selected");                // the state machine is unchanged
            tryCompare(win, "hintText", "Upload canceled.", 10000);
            verify(child("hint").visible);
            compare(child("hintLabel").text, "Upload canceled.");
            compare(win.liveText, "Upload canceled.");
            win.hintMessage = "";                            // what the timer does after a few seconds
            compare(win.hintText, "Enter uploads · Arrows move · Tab reaches the handles · Esc discards");
        }

        function test_closingAfterCopyFailureSaysTheLinkWasUploaded() {   // R2-04
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            fixture.finishSuccess(false);
            tryVerify(function () { return win.liveText.indexOf("Copy failed") === 0; }, 10000);
            keyClick(Qt.Key_Escape);
            compare(win.liveText, "Closed. The link was uploaded.");
            compare(fixture.closeRequests, 1);
        }

        function test_labelsAndDiscardAnnouncement() {       // R1-08
            open();
            keyClick(Qt.Key_Right);
            compare(child("cancelButton").text, "Discard");
            keyClick(Qt.Key_Return);
            compare(child("abortButton").text, "Stop upload");
            fixture.finishError("Server returned 500.");
            compare(child("errorCancelButton").text, "Discard");
            tryVerify(function () { return win.liveText.indexOf("Upload failed") === 0; }, 10000);
            keyClick(Qt.Key_Escape);
            compare(win.liveText, "Screenshot discarded");
            compare(fixture.closeRequests, 1);
        }

        function test_hintFollowsStateAndMode() {            // R1-04
            open();
            keyClick(Qt.Key_Return);
            compare(win.hintText, "Select an area first");
            keyClick(Qt.Key_Right);                          // state changes: the old message goes
            compare(win.hintText, "Enter uploads · Arrows move · Tab reaches the handles · Esc discards");
            keyClick(Qt.Key_W);
            compare(win.hintText, win.windowReason);
            keyClick(Qt.Key_D);
            compare(win.hintText, "Enter uploads the whole display · R region · Esc discards");
        }

        function test_toolbarFitsNarrowWindows_data() {      // R1-03
            return [{ tag: "wide", width: 1000 }, { tag: "medium", width: 520 }, { tag: "narrow", width: 300 },
                    { tag: "tiny", width: 150 }, { tag: "large text", width: 520, textScale: 2.0 },
                    { tag: "large text narrow", width: 300, textScale: 2.0 },
                    { tag: "large text 480x400", width: 480, height: 400, textScale: 2.0 },
                    { tag: "large text 360x640", width: 360, height: 640, textScale: 2.0 },
                    { tag: "large text 800x600", width: 800, height: 600, textScale: 2.0 },
                    { tag: "short display", width: 640, height: 360 }];
        }

        function test_toolbarFitsNarrowWindows(data) {
            Theme.textScale = data.textScale || 1.0;
            open({ width: data.width, height: data.height || 600 });
            keyClick(Qt.Key_Right);
            var toolbar = child("toolbar"), dock = child("dock");
            // The level depends on the font, so it is derived from the measured widths:
            // everything shown when it fits, then labels without key caps, then icons only.
            tryVerify(function () {
                return toolbar.fullWidth > 0 && toolbar.level === (toolbar.fullWidth <= toolbar.avail ? 0
                    : (toolbar.labelWidth === 0 || toolbar.labelWidth <= toolbar.avail ? 1 : 2));
            }, 10000);
            if (data.tag === "tiny")
                compare(toolbar.level, 2);
            // Wait until the collapse level has settled for this width.
            tryVerify(function () { return !isPolishScheduled(win) && dock.x >= 0 && dock.x + dock.width <= overlay.width + 0.5; }, 10000);
            verify(dock.y >= 0 && dock.y + dock.height <= overlay.height + 0.5);
            var names = ["modeRegion", "modeDisplay", "modeWindow", "copyImageButton", "uploadButton", "cancelButton", "helpButton"];
            var rects = [];
            for (var i = 0; i < names.length; i++) {
                var b = child(names[i]);
                verify(b.visible);
                verify(b.Accessible.name !== "");            // names survive icon-only mode
                var p = b.mapToItem(overlay, 0, 0);
                verify(p.x >= -0.5 && p.x + b.width <= overlay.width + 0.5, names[i] + " leaves the window");
                rects.push({ x: p.x, y: p.y, w: b.width, h: b.height });
            }
            for (var a = 0; a < rects.length; a++)
                for (var c = a + 1; c < rects.length; c++)
                    verify(rects[a].x + rects[a].w <= rects[c].x + 0.5 || rects[c].x + rects[c].w <= rects[a].x + 0.5
                           || rects[a].y + rects[a].h <= rects[c].y + 0.5 || rects[c].y + rects[c].h <= rects[a].y + 0.5,
                           names[a] + " overlaps " + names[c]);
            function overlayRect(item) {
                var p = item.mapToItem(overlay, 0, 0);
                return SelectionMath.makeRect(p.x, p.y, item.width, item.height);
            }
            function verifyClear() {
                var dockRect = overlayRect(dock);
                var readout = child("readout");
                if (readout.visible)
                    verify(!SelectionMath.overlaps(dockRect, overlayRect(readout)), "Dock covers the readout");
                var hint = child("hint");
                if (hint.visible)
                    verify(!SelectionMath.overlaps(dockRect, overlayRect(hint)), "Dock covers the hint");
                if (win.handlesVisible) {
                    for (var k = 0; k < SelectionMath.HANDLES.length; k++) {
                        var handle = SelectionMath.HANDLES[k];
                        verify(!SelectionMath.overlaps(dockRect, overlayRect(child("handle-" + handle))), "Dock covers the " + handle + " handle");
                    }
                }
            }
            verifyClear();
            if (data.height !== undefined) {
                var w = fixture.imageWidth, h = fixture.imageHeight;
                var rw = Math.floor(w * 0.6), rh = Math.floor(h * 0.6);
                for (var y of [0, Math.floor((h - rh) / 2), h - rh]) {
                    for (var x of [0, Math.floor((w - rw) / 2), w - rw]) {
                        win.selPx = SelectionMath.makeRect(x, y, rw, rh);
                        verifyClear();
                    }
                }
                keyClick(Qt.Key_D);
                verifyClear();
            }
        }

        function test_cancelAfterErrorDismisses() {
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            fixture.finishError("Server returned 500.");
            click(child("errorCancelButton"));
            compare(fixture.closeRequests, 1);
        }

        // ---------------------------------------------------------------- success
        function test_successCopied() {                      // SNIP-18, SNIP-19
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            fixture.finishSuccess(true);
            compare(win.uiState, "success");
            compare(child("successTitle").text, "Link copied");
            verify(child("successTitle").visible);
            compare(child("successUrl").text, fixture.resultUrl);
            tryVerify(function () { return win.liveText.indexOf("Link copied") === 0; }, 10000);
            verify(!child("copyAgainButton").visible);
            compare(win.visible, true);
            compare(fixture.cancelCount, 0);
        }

        function test_successCopyFailed() {                  // SNIP-18, SNIP-19, F7
            open(null, { copyRetrySucceeds: false });
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            fixture.finishSuccess(false);
            compare(win.uiState, "successCopyFailed");
            compare(child("copyFailedTitle").text, "Copy failed — copy manually");
            var field = child("resultUrlField");
            verify(field.visible);
            compare(field.text, fixture.resultUrl);
            verify(field.readOnly && field.selectByMouse);
            var copyAgain = child("copyAgainButton");
            verify(copyAgain.activeFocus);
            compare(win.visible, true);
            keyClick(Qt.Key_Return);                         // Enter = Copy again
            compare(fixture.retryCopyCount, 1);
            compare(win.uiState, "successCopyFailed");
            verify(child("copyFailedDetail").text.indexOf("Still couldn't copy") === 0);
            keyClick(Qt.Key_Escape);
            compare(fixture.cancelCount, 1);
            compare(fixture.closeRequests, 1);
        }

        function test_copyAgainSucceeds() {
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            fixture.finishSuccess(false);
            click(child("copyAgainButton"));
            compare(fixture.retryCopyCount, 1);
            compare(win.uiState, "success");
            compare(fixture.cancelCount, 0);
        }

        function test_closeButtonAfterCopyFailure() {
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_Return);
            fixture.finishSuccess(false);
            click(child("closeButton"));
            compare(fixture.closeRequests, 1);
        }

        // ---------------------------------------------------------------- help, announcements, a11y
        function test_helpOverlay() {                        // SNIP-23
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_F1);
            verify(child("helpSheet").visible);
            verify(child("helpClose").activeFocus);
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_D);
            keyClick(Qt.Key_Escape);
            verify(!child("helpSheet").visible);
            compare(win.mode, "region");
            compare(fixture.cancelCount, 0);
            compare(fixture.confirmCount, 0);
            keyClick(Qt.Key_Question);
            verify(child("helpSheet").visible);
            keyClick(Qt.Key_Question);
            verify(!child("helpSheet").visible);
        }

        function test_selectionAnnouncementIsDebounced() {   // A11Y-06
            open(null, { imageWidth: 1280, imageHeight: 720 });
            keyClick(Qt.Key_Right);
            for (var i = 0; i < 5; i++)
                keyClick(Qt.Key_Right);
            verify(win.liveText.indexOf("Selection") !== 0); // not announced per key press
            tryCompare(win, "liveText", "Selection 640 by 360 pixels at 325, 180", 10000);
        }

        function test_openAnnouncementAndNames() {           // A11Y-02
            open();
            verify(win.liveText.indexOf("Screenshot captured.") === 0);
            compare(win.title, "grab screenshot selection");
            compare(overlay.Accessible.name, "grab screenshot selection");
            var names = ["modeRegion", "modeDisplay", "modeWindow", "copyImageButton", "uploadButton", "cancelButton", "helpButton",
                         "abortButton", "retryButton", "errorCancelButton", "copyAgainButton", "closeButton",
                         "resultUrlField", "helpClose", "selection"];
            for (var i = 0; i < names.length; i++)
                verify(child(names[i]).Accessible.name !== "", names[i] + " has no accessible name");
        }

        function test_magnifierToggle() {
            open(null, { imageWidth: 1280, imageHeight: 800, imageUrl: Qt.resolvedUrl("fixtures/frame.png") });
            var mag = child("magnifier");
            tryCompare(child("frame"), "status", Image.Ready, 10000);
            mouseMove(overlay, 300, 300);
            mouseMove(overlay, 320, 310);
            tryCompare(mag, "visible", true, 10000);
            compare(mag.px, Math.floor((320 - win.fit.ox) / win.fit.s));
            compare(mag.py, Math.floor((310 - win.fit.oy) / win.fit.s));
            keyClick(Qt.Key_M);
            compare(mag.visible, false);
        }

        function test_ctrlCCopiesTheLink() {                 // 5.1: Ctrl+C in the success states
            open();
            keyClick(Qt.Key_Right);
            keyClick(Qt.Key_C, Qt.ControlModifier);
            compare(win.lastCopied, "");
            const r = win.selPx;
            compare(fixture.imageCopied, [r.x, r.y, r.w, r.h]);
            compare(fixture.confirmCount + fixture.confirmFullCount, 0);
            keyClick(Qt.Key_Return);
            fixture.finishSuccess(true);
            keyClick(Qt.Key_C, Qt.ControlModifier);
            compare(win.lastCopied, fixture.resultUrl);
        }
    }
}
