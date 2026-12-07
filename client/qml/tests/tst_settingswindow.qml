import QtQuick
import QtQuick.Controls.Basic
import QtTest
import ".."
import "fixtures"

// SettingsWindow against the fixture controller (criteria SET-*, FLOW-06, A11Y-*).
// No real clipboard, network or files: Paste reads `testClipboard`, Copy records `lastCopied`.
Item {
    id: top
    width: 200
    height: 100

    readonly property string fakeToken: "not-a-real-token-0123456789abcdef"

    Component {
        id: fixtureComponent
        SettingsFixture {}
    }

    Component {
        id: windowComponent
        SettingsWindow {
            useSystemClipboard: false
        }
    }

    TestCase {
        id: testCase
        name: "SettingsWindow"
        when: windowShown

        property var win: null
        property var fixture: null

        function configured() {
            return { serverUrl: "https://grab.home.lan:8443", token: top.fakeToken, archiveFormat: "zip", retentionDays: 0 };
        }

        function open(fixtureProps, windowProps) {
            fixture = createTemporaryObject(fixtureComponent, top, fixtureProps || {});
            fixture.resetRecording();
            return reopen(windowProps);
        }

        // A second window on the same fixture, as when Settings is opened again.
        function reopen(windowProps) {
            var props = windowProps || {};
            props.controller = fixture;
            win = createTemporaryObject(windowComponent, top, props);
            verify(win !== null);
            win.visible = true;
            win.requestActivate();
            tryVerify(function () { return win.active && win.activeFocusItem !== null; }, 10000);
            return win;
        }

        // findChild() does not see Repeater delegates, so fall back to a walk of the item tree.
        function walk(item, name) {
            if (!item)
                return null;
            if (item.objectName === name)
                return item;
            var kids = item.children || [];
            for (var i = 0; i < kids.length; i++) {
                var found = walk(kids[i], name);
                if (found)
                    return found;
            }
            return null;
        }

        function find(name) {
            return findChild(win, name) || walk(win.contentItem, name);
        }

        function child(name) {
            var item = find(name);
            verify(item !== null, "missing item " + name);
            return item;
        }

        // Types into a field with real key events, replacing what was there.
        function type(fieldName, text) {
            var field = child(fieldName);
            field.forceActiveFocus();
            field.selectAll();
            if (text === "") {
                keyClick(Qt.Key_Backspace);
                return;
            }
            for (var i = 0; i < text.length; i++)
                keyClick(text.charAt(i));
        }

        function leaveField() {
            child("sidebar").forceActiveFocus();
        }

        // Clicks the middle of an item once pending layout work is done, so the click cannot
        // land on a position the item is about to leave (a card appearing, a banner sliding in).
        function click(item) {
            verify(item !== null);
            tryVerify(function () { return item.visible && item.width > 0 && !isPolishScheduled(win); }, 10000);
            mouseClick(item);
        }

        function cleanup() {
            if (win) {
                win.allowClose = true;
                win.visible = false;
            }
        }

        // ---------------------------------------------------------------- first run
        function test_firstRun() {                           // SET-01
            open();
            compare(win.page, 0);
            verify(win.firstRun);
            verify(child("setupBanner").visible);
            verify(child("urlField").activeFocus);
            verify(child("testButton").softDisabled);
            verify(child("saveButton").softDisabled);
            compare(child("statusLabel").text, "Enter a server address and token.");
            verify(child("testButton").Accessible.description !== "");
        }

        function test_firstRunSetupByKeyboard() {            // F8, FLOW-06, SET-03, SET-07
            open();
            type("urlField", "grab.home.lan:8443");
            compare(win.draftUrl, "grab.home.lan:8443");
            compare(fixture.writeCount, 0);                  // typing never writes controller properties
            keyClick(Qt.Key_Tab);                            // leaving the field tidies the address
            compare(win.draftUrl, "https://grab.home.lan:8443");
            compare(child("urlField").text, "https://grab.home.lan:8443");
            compare(child("urlMessage").text, "Added https://");
            verify(child("urlMessage").visible);
            type("tokenField", top.fakeToken);
            compare(fixture.writeCount, 0);
            verify(!child("testButton").softDisabled);

            keyClick(Qt.Key_Return, Qt.ControlModifier);     // Test connection
            compare(fixture.calls, ["set serverUrl", "set token", "testConnection"]);
            compare(fixture.serverUrl, "https://grab.home.lan:8443");
            compare(fixture.token, top.fakeToken);
            fixture.finishTest(true);
            compare(child("resultTitle").text, "Connected to grab.home.lan");

            fixture.resetRecording();
            keyClick(Qt.Key_S, Qt.ControlModifier);          // Save
            compare(fixture.saveCount, 1);
            compare(fixture.calls, ["save"]);                // values unchanged since the test: no new writes needed
            compare(fixture.saved.serverUrl, "https://grab.home.lan:8443");
            verify(!win.dirty);
            compare(child("statusLabel").text, "Saved · Connection works");
            verify(child("nextShortcutBanner").visible);

            // Opening Settings again shows the saved values as the clean baseline.
            win.allowClose = true;
            win.visible = false;
            reopen();
            compare(win.draftUrl, "https://grab.home.lan:8443");
            compare(win.draftToken, top.fakeToken);
            verify(!win.dirty);
            verify(!win.firstRun);
            verify(!child("setupBanner").visible);
        }

        // ---------------------------------------------------------------- draft, dirty, revert
        function test_draftIsWrittenOnlyOnTestOrSave() {     // SET-07
            open(configured());
            type("urlField", "https://other.lan");
            type("tokenField", "another-fake-token-123");
            win.setRetention(7, false);
            child("archiveTarZst").toggle();
            child("archiveTarZst").toggled();
            verify(win.dirty);
            compare(fixture.writeCount, 0);
            compare(fixture.serverUrl, "https://grab.home.lan:8443");

            click(child("testButton"));
            compare(fixture.testCount, 1);
            compare(fixture.calls, ["set serverUrl", "set token", "set archiveFormat", "set retentionDays", "testConnection"]);
            fixture.finishTest(true);

            fixture.resetRecording();
            click(child("saveButton"));
            compare(fixture.saveCount, 1);
            compare(fixture.saved, { serverUrl: "https://other.lan", token: "another-fake-token-123", archiveFormat: "tar.zst", retentionDays: 7, provider: "http", remote: ({}) });
            verify(!win.dirty);
        }

        function test_dirtyAndRevert() {                     // SET-14
            open(configured());
            var revert = child("revertButton");
            verify(revert.softDisabled);
            verify(child("saveButton").softDisabled);
            compare(child("statusLabel").text, "");
            verify(!child("sidebarDot0").visible);

            type("urlField", "https://other.lan");
            verify(win.dirty);
            compare(child("statusLabel").text, "Unsaved changes");
            verify(child("sidebarDot0").visible);
            verify(!child("sidebarDot1").visible);
            verify(!revert.softDisabled);
            verify(!child("saveButton").softDisabled);

            click(revert);
            verify(!win.dirty);
            compare(win.draftUrl, "https://grab.home.lan:8443");
            compare(child("urlField").text, "https://grab.home.lan:8443");
            verify(!child("sidebarDot0").visible);
            compare(fixture.writeCount, 0);
        }

        // ---------------------------------------------------------------- server URL
        function test_urlErrorsBlockTestAndSave_data() {     // SET-04
            return [
                { tag: "userinfo", url: "https://user:secret@grab.lan", message: "Put the token in the token field, not the URL" },
                { tag: "query", url: "https://grab.lan/?a=1", message: "Remove everything after the address (? or #)" },
                { tag: "fragment", url: "https://grab.lan/#top", message: "Remove everything after the address (? or #)" },
                { tag: "scheme", url: "ftp://grab.lan", message: "Use an https:// or http:// address." }
            ];
        }

        function test_urlErrorsBlockTestAndSave(data) {
            open(configured());
            type("urlField", data.url);
            leaveField();
            compare(win.urlErrorShown, data.message);
            var message = child("urlMessage");
            verify(message.visible);
            compare(message.kind, "error");
            compare(message.text, data.message);
            verify(child("urlField").Accessible.description.indexOf(data.message) >= 0);
            verify(child("testButton").softDisabled);
            verify(child("saveButton").softDisabled);
            compare(child("statusLabel").text, "1 problem");
            click(child("saveButton"));
            keyClick(Qt.Key_S, Qt.ControlModifier);
            compare(fixture.saveCount, 0);
            compare(fixture.writeCount, 0);
        }

        function test_errorsAppearAfterAPauseNotOnTheFirstKey() {
            open();
            var field = child("urlField");
            field.forceActiveFocus();
            keyClick("f");
            keyClick("t");
            keyClick("p");
            keyClick(":");
            keyClick("/");
            keyClick("/");
            keyClick("x");
            compare(win.urlErrorShown, "");
            tryVerify(function () { return win.urlErrorShown !== ""; }, 10000);
        }

        function test_httpWarning_data() {                   // SET-05
            return [
                { tag: "public host", url: "http://files.example.com", warn: true },
                { tag: "private address", url: "http://192.168.1.5", warn: false },
                { tag: "localhost", url: "http://localhost:8080", warn: false },
                { tag: "lan name", url: "http://nas.lan", warn: false },
                { tag: "https", url: "https://files.example.com", warn: false }
            ];
        }

        function test_httpWarning(data) {
            open(configured());
            type("urlField", data.url);
            leaveField();
            var message = child("urlMessage");
            compare(win.urlCheck.warning !== "", data.warn);
            if (data.warn) {
                verify(message.visible);
                compare(message.kind, "warning");
                compare(message.text, "This connection is not encrypted. Your token and files can be read on the network.");
            }
            // Allowed either way.
            verify(!child("testButton").softDisabled);
            verify(!child("saveButton").softDisabled);
            compare(child("capText-encryption").text, data.url.indexOf("https") === 0 ? "Encrypted (HTTPS)" : "Not encrypted (HTTP)");
        }

        function test_trailingSlashIsRemovedAndPathKept() {
            open(configured());
            type("urlField", "https://grab.lan/files/");
            leaveField();
            compare(win.draftUrl, "https://grab.lan/files");
        }

        // ---------------------------------------------------------------- token
        function test_tokenMaskRevealAndPaste() {            // SET-06
            open(configured());
            var field = child("tokenField");
            var reveal = child("revealButton");
            compare(field.echoMode, TextInput.Password);
            compare(reveal.text, "Show");
            click(reveal);
            compare(field.echoMode, TextInput.Normal);
            compare(reveal.text, "Hide");

            win.testClipboard = "  pasted-fake-token-xyz \n";
            click(child("pasteButton"));
            compare(win.draftToken, "pasted-fake-token-xyz");
            compare(win.tokenNote, "Pasted, 21 characters");
            compare(child("tokenMessage").text, "Pasted, 21 characters");
            compare(fixture.writeCount, 0);

            // The token never appears in accessible text.
            verify(field.Accessible.name.indexOf("pasted-fake") < 0);
            verify(field.Accessible.description.indexOf("pasted-fake") < 0);
            verify(field.Accessible.description.indexOf("Token set, hidden.") >= 0);
            verify(child("statusLabel").text.indexOf("pasted-fake") < 0);

            // It re-masks when the window closes.
            win.allowClose = true;
            win.close();
            tryCompare(win, "visible", false, 10000);
            compare(win.revealed, false);
            compare(field.echoMode, TextInput.Password);
        }

        function test_tokenRules() {
            open(configured());
            type("tokenField", "");
            leaveField();
            tryCompare(win, "tokenErrorShown", "Enter the access token.", 10000);   // shown after a pause
            verify(child("saveButton").softDisabled);
            win.testClipboard = "";
            click(child("pasteButton"));
            compare(win.tokenNote, "The clipboard is empty.");
        }

        // ---------------------------------------------------------------- test connection
        function test_testBusyThenSuccessThenStale() {       // SET-11, SET-12, SET-17
            open(configured());
            compare(child("capText-size").text, "Not known yet — run Test connection");
            var testButton = child("testButton");
            click(testButton);
            compare(fixture.testCount, 1);
            verify(win.testing);
            compare(testButton.text, "Testing…");
            verify(testButton.busy);
            verify(testButton.softDisabled);
            verify(child("saveButton").softDisabled);
            compare(child("statusLabel").text, "Contacting grab.home.lan…");
            verify(child("urlField").enabled && !child("urlField").readOnly);   // fields stay editable
            click(testButton);                          // a second click while busy does nothing
            keyClick(Qt.Key_F5);
            compare(fixture.testCount, 1);

            fixture.finishTest(true);
            verify(!win.testing);
            compare(testButton.text, "Test connection");
            var card = child("resultCard");
            verify(card.visible);
            compare(child("resultTitle").text, "Connected to grab.home.lan");
            compare(child("resultStatus").text, "Connected to the server.");      // core's text, verbatim
            var info = child("resultInfo");
            verify(info.visible);
            verify(info.text.indexOf("Default retention: 30 days") >= 0);
            verify(info.text.indexOf("Longest retention: 365 days") >= 0);
            verify(info.text.indexOf("Largest upload: 512 MB") >= 0);
            verify(!child("resultHelp").visible);
            verify(!child("resultStale").visible);
            compare(child("capText-size").text, "Up to 512 MB, reported by server");
            verify(win.maxKnown);
            compare(win.retentionMax, 365);

            // Editing the token afterwards makes the result stale and drops the server limits.
            type("tokenField", "changed-fake-token-000");
            verify(child("resultStale").visible);
            verify(child("statusLabel").text.indexOf("Settings changed since last test") >= 0);
            verify(!win.maxKnown);
            compare(child("capText-size").text, "Not known yet — run Test connection");
        }

        function test_testSuccessWithoutServerInfo() {       // SET-12: only the keys present
            open(configured());
            click(child("testButton"));
            fixture.finishTest(true, ({ maxUploadBytes: 1048576 }));
            var info = child("resultInfo");
            compare(info.text, "Largest upload: 1 MB");
            verify(!win.maxKnown);
            click(child("testButton"));
            fixture.finishTest(true, ({}));
            verify(!info.visible);
            verify(child("resultCard").visible);
        }

        function test_testFailureShowsStatusVerbatim() {     // SET-13, F13, F14
            open(configured());
            var field = child("tokenField");
            field.forceActiveFocus();
            keyClick(Qt.Key_Return, Qt.ControlModifier);
            compare(fixture.testCount, 1);
            var text = "The server rejected the upload token. Check it in grab settings.";
            fixture.finishTest(false, null, text);
            compare(child("resultTitle").text, "Connection test failed");
            compare(child("resultStatus").text, text);
            var help = child("resultHelp");
            verify(help.visible);
            verify(help.text.indexOf("trust store") >= 0);
            verify(help.text.indexOf("no option to skip certificate checks") >= 0);
            verify(field.activeFocus);                       // focus is not moved
            verify(!child("urlField").invalid && !field.invalid);   // no field is blamed
            compare(win.draftToken, top.fakeToken);          // the draft is preserved
            compare(fixture.serverInfo, ({}));
            click(child("resultDismiss"));
            verify(!child("resultCard").visible);
        }

        // ---------------------------------------------------------------- retention
        function test_retentionDefaultAndPositive() {        // SET-08, SET-09
            open(configured());
            var spin = child("retentionSpin");
            compare(spin.value, 0);
            compare(spin.contentItem.text, "Server default");
            compare(child("retentionSentence").text, "New uploads follow the server default.");
            verify(child("chip0").checked);
            verify(child("neverDeletes").text.indexOf("Your grab server removes expired uploads.") === 0);
            verify(child("neverDeletes").visible);

            click(child("chip7"));
            compare(win.draftRetention, 7);
            compare(spin.value, 7);
            compare(spin.contentItem.text, "7 days");
            compare(child("retentionSentence").text, "Request expiry after 7 days for new uploads.");
            verify(child("chip7").checked && !child("chip0").checked);
            verify(win.dirty);
            compare(fixture.writeCount, 0);

            // Without server info there is no invented cap: only the hard limit.
            compare(win.retentionMax, 106751);
            compare(spin.to, 106751);
            win.setRetention(5000, false);
            compare(win.draftRetention, 5000);
            verify(child("retentionUnit").text.indexOf("Run Test connection") >= 0);
        }

        function test_retentionTypedAndClampedToServerMaximum() {   // SET-08
            open(configured());
            click(child("testButton"));
            fixture.finishTest(true);                        // maximum 365, default 30
            var spin = child("retentionSpin");
            compare(spin.to, 365);
            compare(spin.contentItem.text, "Server default (30 days)");
            compare(child("retentionSentence").text, "New uploads follow the server default (30 days).");

            spin.forceActiveFocus();
            var input = spin.contentItem;
            input.forceActiveFocus();
            input.selectAll();
            keyClick("4");
            keyClick("0");
            keyClick("0");
            keyClick(Qt.Key_Tab);
            compare(win.draftRetention, 365);
            compare(win.retentionNote, "Server allows at most 365 days.");
            verify(child("retentionNote").visible);
            compare(child("retentionNote").text, "Server allows at most 365 days.");
            compare(spin.value, 365);

            input.forceActiveFocus();
            keyClick(Qt.Key_Up);
            keyClick(Qt.Key_Up);
            compare(win.draftRetention, 365);
            compare(win.retentionNote, "Server allows at most 365 days.");

            win.setRetention(7, true);
            compare(win.retentionNote, "");
            spin.forceActiveFocus();
            keyClick(Qt.Key_PageUp);
            compare(win.draftRetention, 17);
            keyClick(Qt.Key_PageDown);
            keyClick(Qt.Key_PageDown);
            compare(win.draftRetention, 0);
        }

        function test_retentionChipsAboveMaximumAreDisabled() {     // SET-08
            open(configured());
            win.setRetention(90, false);
            click(child("testButton"));
            fixture.finishTest(true, ({ maxRetentionDays: 7, defaultRetentionDays: 3 }));
            compare(win.draftRetention, 7);                  // clamped when the limit became known
            compare(win.retentionNote, "Server allows at most 7 days.");
            verify(child("chip0").enabled && child("chip1").enabled && child("chip7").enabled);
            verify(!child("chip30").enabled && !child("chip90").enabled);
            verify(child("chip30").Accessible.description !== "");
        }

        // ---------------------------------------------------------------- archive format
        function test_archiveFormat() {                      // SET-10
            open(configured());
            keyClick(Qt.Key_2, Qt.ControlModifier);
            compare(win.page, 1);
            var zip = child("archiveZip"), tar = child("archiveTarZst");
            verify(zip.checked && !tar.checked);
            compare(child("archivePreview").text, "my-folder.zip");
            click(tar);
            verify(tar.checked && !zip.checked);
            compare(win.draftArchive, "tar.zst");
            verify(win.dirty);
            compare(child("archivePreview").text, "my-folder.tar.zst");
            verify(child("sidebarDot1").visible);
            verify(!child("sidebarDot0").visible);
            verify(child("archiveHelp").text.indexOf("TAR.ZST is a compressed archive commonly supported on Linux. ZIP is easier to open across platforms.") >= 0);
            verify(child("archiveScope").visible);
            compare(fixture.writeCount, 0);
            keyClick(Qt.Key_S, Qt.ControlModifier);
            compare(fixture.archiveFormat, "tar.zst");
            compare(fixture.saved.archiveFormat, "tar.zst");
            click(zip);
            keyClick(Qt.Key_S, Qt.ControlModifier);
            compare(fixture.saved.archiveFormat, "zip");
        }

        // ---------------------------------------------------------------- save
        function test_saveWithoutTestIsNotVerified() {       // SET-16
            open(configured());
            type("urlField", "https://other.lan");
            click(child("saveButton"));
            compare(fixture.saveCount, 1);
            compare(child("statusLabel").text, "Saved, not verified");
            var testNow = child("testNowButton");
            verify(testNow.visible);
            click(testNow);
            compare(fixture.testCount, 1);
            fixture.finishTest(true);
            verify(!testNow.visible);
        }

        function test_saveFailureKeepsDraft() {              // SET-13
            open(configured(), null);
            fixture.saveFails = true;
            type("urlField", "https://other.lan");
            keyClick(Qt.Key_S, Qt.ControlModifier);
            compare(fixture.saveCount, 1);
            compare(child("resultTitle").text, "Couldn't save settings");
            compare(child("resultStatus").text, "Could not save settings: permission denied.");
            verify(child("resultHelp").visible);
            verify(win.dirty);
            compare(win.draftUrl, "https://other.lan");
            compare(win.baseUrl, "https://grab.home.lan:8443");
            verify(!child("saveButton").softDisabled);
            fixture.saveFails = false;
            keyClick(Qt.Key_S, Qt.ControlModifier);
            verify(!win.dirty);
            verify(!child("resultCard").visible);
        }

        // ---------------------------------------------------------------- close guard
        function test_closeGuardCancel() {                   // SET-15
            open(configured());
            type("urlField", "https://other.lan");
            keyClick(Qt.Key_Escape);                         // Esc asks to close
            var guard = child("closeGuard");
            tryCompare(guard, "opened", true, 10000);
            compare(win.visible, true);
            tryVerify(function () { return child("guardSaveButton").activeFocus; }, 10000);
            compare(child("guardSaveButton").text, "Save");
            click(child("guardCancelButton"));
            tryCompare(guard, "visible", false, 10000);
            compare(win.visible, true);
            verify(win.dirty);
            compare(fixture.writeCount, 0);
            tryVerify(function () { return child("urlField").activeFocus; }, 10000);   // focus restored
        }

        function test_closeGuardDiscard() {                  // SET-15
            open(configured());
            type("urlField", "https://other.lan");
            win.close();
            var guard = child("closeGuard");
            tryCompare(guard, "opened", true, 10000);
            compare(win.visible, true);
            click(child("guardDiscardButton"));
            tryCompare(win, "visible", false, 10000);
            compare(fixture.writeCount, 0);
            compare(fixture.saveCount, 0);
        }

        function test_closeGuardSave() {                     // SET-15
            open(configured());
            type("urlField", "https://other.lan");
            keyClick(Qt.Key_W, Qt.ControlModifier);
            tryCompare(child("closeGuard"), "opened", true, 10000);
            tryVerify(function () { return child("guardSaveButton").activeFocus; }, 10000);
            keyClick(Qt.Key_Return);                         // Save is the default
            tryCompare(win, "visible", false, 10000);
            compare(fixture.saveCount, 1);
            compare(fixture.saved.serverUrl, "https://other.lan");
        }

        function test_closeGuardSaveFailureKeepsWindow() {
            open(configured());
            fixture.saveFails = true;
            type("urlField", "https://other.lan");
            win.close();
            tryCompare(child("closeGuard"), "opened", true, 10000);
            click(child("guardSaveButton"));
            tryCompare(child("closeGuard"), "visible", false, 10000);
            compare(win.visible, true);
            compare(child("resultTitle").text, "Couldn't save settings");
        }

        function test_closeGuardWithProblemsOffersFix() {
            open(configured());
            type("urlField", "https://grab.lan/?x=1");
            win.close();
            tryCompare(child("closeGuard"), "opened", true, 10000);
            compare(child("guardSaveButton").text, "Fix problems");
            click(child("guardSaveButton"));
            tryCompare(child("closeGuard"), "visible", false, 10000);
            compare(win.visible, true);
            compare(fixture.saveCount, 0);
            tryVerify(function () { return child("urlField").activeFocus; }, 10000);
        }

        function test_closeWhenCleanClosesAtOnce() {
            open(configured());
            keyClick(Qt.Key_Escape);
            tryCompare(win, "visible", false, 10000);
            compare(fixture.writeCount, 0);
        }

        // ---------------------------------------------------------------- pages and keyboard
        function test_sidebarAndPageShortcuts() {            // SET-02, SET-24
            open(configured());
            var sidebar = child("sidebar");
            compare(sidebar.model.length, 4);
            compare([sidebar.model[0].title, sidebar.model[1].title, sidebar.model[2].title, sidebar.model[3].title],
                    ["Upload", "Files & archives", "Capture", "Shortcut"]);
            verify(sidebar.activeFocus);                     // initial focus when configured
            keyClick(Qt.Key_Down);
            compare(win.page, 1);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Down);
            compare(win.page, 3);
            keyClick(Qt.Key_Down);
            compare(win.page, 0);                            // wraps
            keyClick(Qt.Key_Up);
            compare(win.page, 3);
            for (var i = 0; i < 4; i++) {
                keyClick(Qt.Key_1 + i, Qt.ControlModifier);
                compare(win.page, i);
                compare(child("pages").currentIndex, i);
                verify(child("saveButton").visible);         // the footer stays on every page
                verify(child("revertButton").visible);
                verify(child("statusLabel").visible);
            }
            click(child("sidebarItem1"));
            compare(win.page, 1);
        }

        function test_enterInATextFieldSubmitsNothing() {    // SET-24
            open(configured());
            type("urlField", "https://other.lan");
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Enter);
            child("tokenField").forceActiveFocus();
            keyClick(Qt.Key_Return);
            compare(fixture.saveCount, 0);
            compare(fixture.testCount, 0);
            compare(fixture.writeCount, 0);
        }

        function test_tabOrderOnTheUploadPage() {            // A11Y-03
            open(configured());
            var expected = ["sidebar", "destinationOptions", "urlField", "tokenField", "revealButton", "pasteButton", "chip0", "retentionSpin",
                            "testButton", "revertButton", "saveButton", "sidebar"];
            compare(win.activeFocusItem.objectName, expected[0]);
            var seen = [expected[0]];
            for (var i = 0; i < 40 && seen.length < expected.length; i++) {
                keyClick(Qt.Key_Tab);
                var name = win.activeFocusItem.objectName;
                if (name === "" && win.activeFocusItem.parent)
                    name = win.activeFocusItem.parent.objectName;       // the spin box's text input
                if (expected.indexOf(name) >= 0 && name !== seen[seen.length - 1])
                    seen.push(name);
            }
            compare(seen, expected);
        }

        // ---------------------------------------------------------------- providers and capabilities
        function test_destinationProviderSettings() {
            open(configured());
            var destination = child("destinationOptions");
            compare(destination.count, 5);
            compare(destination.currentValue, "http");
            win.chooseProvider("s3");
            compare(destination.currentValue, "s3");
            verify(child("directFields").visible);
            verify(!child("urlField").visible);
            verify(child("region").visible);
            verify(!child("knownHosts").visible);
            verify(child("retentionSpin").visible);
            verify(!win.valid);
            win.draftRemote = ({ remoteUrl: "https://s3.example/bucket", shareBaseUrl: "https://cdn.example",
                                 username: "test", secret: "secret" });
            verify(win.valid);
            verify(win.save());
            compare(fixture.saved.provider, "s3");
            compare(fixture.saved.remote.remoteUrl, "https://s3.example/bucket");
            win.chooseProvider("sftp");
            verify(child("knownHosts").visible);
            verify(!child("retentionSpin").visible);
            compare(win.remoteValue("secret"), "");
            win.chooseProvider("s3");
            compare(win.remoteValue("secret"), "secret");
        }

        function test_capabilityStrip() {                    // SET-17
            open(configured());
            var keys = ["link", "retention", "size", "folder", "encryption"];
            for (var i = 0; i < keys.length; i++) {
                verify(child("cap-" + keys[i]).visible);
                verify(child("cap-" + keys[i]).Accessible.name !== "");
            }
            compare(child("capText-folder").text, "As one ZIP archive");
        }

        function test_capturePage() {
            open(configured());
            keyClick(Qt.Key_3, Qt.ControlModifier);
            compare(child("captureModes").text, "This desktop supports region and display captures.");
            var defaultMode = child("prefDefaultMode");
            compare(defaultMode.count, 2);
            fixture.windowCaptureAvailable = true;
            compare(defaultMode.count, 3);
            verify(child("captureModes").text.indexOf("covered window") > 0);
            compare(defaultMode.currentValue, "region");
            click(child("prefDoubleClick"));
            click(child("prefMagnifier"));
            win.draftCapture = "window";
            verify(win.dirty);
            verify(win.save());
            compare(fixture.captureMode, "window");
            compare(fixture.doubleClickConfirms, true);
            compare(fixture.showMagnifier, false);
        }

        // ---------------------------------------------------------------- shortcut page
        function test_shortcutPageCopiesTheCommand() {       // SET-19, SET-20
            open(configured());
            keyClick(Qt.Key_4, Qt.ControlModifier);
            var field = child("commandField");
            compare(field.text, "grab snip");
            verify(field.readOnly);
            var copy = child("copyCommandButton");
            compare(copy.text, "Copy");
            click(copy);
            compare(win.lastCopied, "grab snip");
            compare(copy.text, "Copied");
            verify(!child("openSystemSettingsButton").visible);   // not part of this version's contract
            verify(child("detectNote").text.indexOf("can't detect") > 0);
            verify(!child("testButton").visible);            // nothing to test on this page
            verify(!win.dirty);
        }

        function test_shortcutPagePerPlatform() {
            open(configured(), { platformOs: "linux" });
            keyClick(Qt.Key_4, Qt.ControlModifier);
            verify(child("shortcutIntro").text.indexOf("KDE's System Settings") > 0);
            verify(child("spectacleNote").visible);
            verify(find("shortcutStep2") !== null);
            win.platformOs = "windows";
            verify(child("shortcutIntro").text.indexOf("shortcut.ps1") >= 0);
            verify(!child("spectacleNote").visible);
            tryVerify(function () { return find("shortcutStep0") === null; }, 10000);
            compare(child("commandField").text, "grab snip");
            win.platformOs = "osx";
            verify(child("shortcutIntro").text.indexOf("Command+Shift+9") >= 0);
        }

        // ---------------------------------------------------------------- accessibility
        function test_accessibleNamesAndDescriptions() {     // A11Y-02, A11Y-11, A11Y-12
            open(configured());
            var controls = ["sidebar", "urlField", "tokenField", "revealButton", "pasteButton", "retentionSpin", "chip0",
                            "chip7", "destinationOptions", "testButton", "revertButton", "saveButton", "archiveZip",
                            "archiveTarZst", "commandField", "copyCommandButton", "resultDismiss", "guardSaveButton",
                            "guardDiscardButton", "guardCancelButton"];
            for (var i = 0; i < controls.length; i++)
                verify(child(controls[i]).Accessible.name !== "", controls[i] + " has no accessible name");
            var described = ["urlField", "tokenField", "retentionSpin", "archiveZip", "archiveTarZst"];
            for (var k = 0; k < described.length; k++)
                verify(child(described[k]).Accessible.description !== "", described[k] + " has no description");
            compare(child("retentionSpin").Accessible.name, "Retention");
            var sized = ["testButton", "revertButton", "saveButton", "revealButton", "pasteButton", "chip0", "urlField"];
            for (var s = 0; s < sized.length; s++) {
                var item = child(sized[s]);
                verify(item.height >= 32 && item.width >= 32, sized[s] + " is smaller than 32x32");
            }
            compare(win.title, "grab Settings");
        }

        function test_focusRingFollowsKeyboardFocus() {      // A11Y-04
            open(configured());
            var save = child("saveButton");
            save.forceActiveFocus(Qt.TabFocusReason);
            verify(save.visualFocus);
            save.forceActiveFocus(Qt.MouseFocusReason);
            child("revertButton").forceActiveFocus(Qt.MouseFocusReason);
            verify(!child("revertButton").visualFocus);      // not on mouse press
        }
    }
}
