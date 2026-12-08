import QtQuick
import QtTest
import "../../client/qml"

Item {
    id: harness

    Component {
        id: settingsComponent
        SettingsWindow {}
    }

    Component {
        id: snipComponent
        SnipWindow {
            width: 640
            height: 480
        }
    }

    Component {
        id: historyComponent
        HistoryWindow {}
    }

    Component {
        id: previewScope
        QtObject {}
    }

    Component {
        id: uploadProgress
        QtObject {
            property bool busy: false
            property real progress: 0.6
            property int imageWidth: 640
            property int imageHeight: 480
        }
    }

    TestCase {
        name: "DesktopWithGoServer"
        when: windowShown

        function show(window) {
            verify(window !== null);
            window.show();
            window.requestActivate();
            tryVerify(() => window.active && window.activeFocusItem !== null, 10000);
        }

        function child(window, name) {
            const item = findChild(window, name);
            verify(item !== null, "Missing item " + name);
            return item;
        }

        function test_each_display_previews_its_own_frame() {
            const scope = createTemporaryObject(previewScope, harness);
            const component = Qt.resolvedUrl("../../client/qml/SnipWindow.qml");
            const colors = [Qt.rgba(1, 0, 0, 1), Qt.rgba(0, 0, 1, 1)];
            const windows = colors.map(color => integration.openPreview(scope, component, color));
            for (let i = 0; i < windows.length; ++i) {
                show(windows[i]);
                const frame = child(windows[i], "frame");
                tryCompare(frame, "status", Image.Ready);
                verify(waitForRendering(frame));
                compare(grabImage(frame).pixel(100, 100), colors[i]);
            }
        }

        function type(field, text) {
            field.forceActiveFocus();
            field.selectAll();
            for (let i = 0; i < text.length; ++i)
                keyClick(text.charAt(i));
        }

        function initTestCase() {
            verify(integration.url.length > 0);
            const controller = integration.openSettings(harness);
            const window = createTemporaryObject(settingsComponent, harness, { controller });
            show(window);
            verify(window.firstRun);

            type(child(window, "urlField"), integration.url);
            if (integration.token.length > 0) {
                type(child(window, "tokenField"), "incorrect-token");
                keyClick(Qt.Key_Return, Qt.ControlModifier);
                tryCompare(controller, "statusKind", "error", 10000);
                type(child(window, "tokenField"), integration.token);
            } else {
                const signIn = child(window, "browserSignInButton");
                signIn.forceActiveFocus();
                keyClick(Qt.Key_Space);
                tryCompare(controller, "status", "Signed in. You can now test the connection.", 15000);
            }
            keyClick(Qt.Key_Return, Qt.ControlModifier);
            tryCompare(controller, "statusKind", "success", 10000);
            compare(controller.serverInfo.maxRetentionDays, 3);

            const retention = child(window, "retentionSpin");
            type(retention.contentItem, "2");
            keyClick(Qt.Key_Tab);
            compare(window.draftRetention, 2);

            keyClick(Qt.Key_2, Qt.ControlModifier);
            const tar = child(window, "archiveTarZst");
            tryVerify(() => tar.visible && tar.width > 0 && !isPolishScheduled(window), 10000);
            mouseClick(tar);
            verify(tar.checked);
            keyClick(Qt.Key_S, Qt.ControlModifier);
            tryCompare(child(window, "statusLabel"), "text", "Saved · Connection works");
            window.close();

            const reopened = integration.openSettings(harness);
            compare(reopened.serverUrl, integration.url);
            compare(reopened.archiveFormat, "tar.zst");
            compare(reopened.retentionDays, 2);
        }

        function test_progress_waits_for_share_link() {
            const controller = createTemporaryObject(uploadProgress, harness);
            const window = createTemporaryObject(snipComponent, harness, { controller });
            show(window);
            controller.busy = true;
            const progress = child(window, "progress");
            const label = child(window, "uploadLabel");
            compare(progress.value, 0.6);
            compare(label.text, "Uploading… 60%");

            controller.progress = 1;
            verify(progress.indeterminate);
            compare(label.text, "Waiting for share link…");
            window.hide();
        }

        function test_upload_and_delete_data() {
            return [
                { tag: "region", x: 80, y: 120, w: 200, h: 150 },
                { tag: "display", x: 0, y: 0, w: 640, h: 480 }
            ];
        }

        function test_upload_and_delete(data) {
            const controller = integration.openSnip(harness);
            verify(controller !== null);
            const window = createTemporaryObject(snipComponent, harness, { controller });
            show(window);
            tryVerify(() => window.fit.s > 0 && !window.guarded(), 10000);

            if (data.tag === "display") {
                keyClick(Qt.Key_D);
                compare(window.mode, "display");
            } else {
                const overlay = child(window, "overlay");
                const fit = window.fit;
                const x = fit.ox + data.x * fit.s;
                const y = fit.oy + data.y * fit.s;
                mousePress(overlay, x, y);
                mouseMove(overlay, x + data.w * fit.s, y + data.h * fit.s);
                mouseRelease(overlay, x + data.w * fit.s, y + data.h * fit.s);
                compare(window.uiState, "selected");
            }
            compare(controller.statusKind, "idle");
            keyClick(Qt.Key_Return);
            tryCompare(controller, "statusKind", "success", 10000);
            compare(integration.checkShare(controller.resultUrl, Qt.rect(data.x, data.y, data.w, data.h)), "");
            window.hide();

            const history = integration.openHistory(harness);
            const uploads = createTemporaryObject(historyComponent, harness, { controller: history });
            show(uploads);
            history.refresh();
            tryCompare(history, "busy", false, 10000);
            verify(history.items.length > 0);
            compare(history.items[0].url, controller.resultUrl);

            const list = child(uploads, "uploadsList");
            tryVerify(() => list.itemAtIndex(0) !== null);
            const remove = child(list.itemAtIndex(0), "deleteShareButton");
            mouseClick(remove);
            const dialog = child(uploads, "confirmDelete");
            tryCompare(dialog, "visible", true);
            dialog.reject();
            compare(history.items[0].url, controller.resultUrl);

            mouseClick(remove);
            tryCompare(dialog, "visible", true);
            const count = history.items.length;
            dialog.accept();
            tryVerify(() => history.items.length === count - 1, 10000);
            const request = new XMLHttpRequest();
            request.open("GET", controller.resultUrl);
            request.send();
            tryVerify(() => request.readyState === XMLHttpRequest.DONE, 10000);
            compare(request.status, 404);
            uploads.hide();
        }
    }
}
