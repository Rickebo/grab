pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Window
import "components"
import "logic/FormLogic.js" as FormLogic

// Settings for the self-hosted HTTP(S) profile.
//
// The form edits a QML-side draft. The controller's writable properties are written only when
// the user tests or saves; `baseline` is what the controller held when the window opened or
// after the last successful save.
ApplicationWindow {
    id: root

    required property var controller

    // "linux" shows the KDE shortcut steps. Overridable for tests and previews.
    property string platformOs: Qt.platform.os

    // ---- controller members, feature-detected
    readonly property bool ctlBusy: has("busy") && controller.busy === true
    readonly property string ctlKind: has("statusKind") ? String(controller.statusKind) : (ctlBusy ? "testing" : "idle")
    readonly property string ctlStatus: has("status") ? String(controller.status) : ""
    readonly property bool testing: ctlBusy || ctlKind === "testing"
    readonly property string shortcutCommand: has("shortcutCommand") ? String(controller.shortcutCommand) : "grab snip"
    readonly property bool canOpenShortcutSettings: has("canOpenShortcutSettings") && controller.canOpenShortcutSettings === true
                                                    && typeof controller.openShortcutSettings === "function"

    // ---- draft and baseline
    property string draftUrl: ""
    property string draftToken: ""
    property string draftArchive: "zip"
    property int draftRetention: 0
    property string baseUrl: ""
    property string baseToken: ""
    property string baseArchive: "zip"
    property int baseRetention: 0
    property string baseCapture: "region"
    property bool baseDoubleClick: false
    property bool baseMagnifier: true
    property string draftCapture: "region"
    property bool draftDoubleClick: false
    property bool draftMagnifier: true
    readonly property bool windowCaptureAvailable: has("windowCaptureAvailable") && controller.windowCaptureAvailable
    readonly property bool captureDirty: draftCapture !== baseCapture || draftDoubleClick !== baseDoubleClick
                                         || draftMagnifier !== baseMagnifier

    readonly property var urlCheck: FormLogic.checkServerUrl(draftUrl)
    readonly property bool canSignIn: typeof controller.signIn === "function"
    readonly property bool signingIn: ctlKind === "signingIn"
    readonly property string tokenError: canSignIn && draftToken === "" ? "" : FormLogic.checkToken(draftToken)
    readonly property string cleanUrl: urlCheck.error !== "" ? draftUrl.trim() : urlCheck.value
    readonly property bool uploadDirty: cleanUrl !== baseUrl || draftToken !== baseToken || draftRetention !== baseRetention
    readonly property bool filesDirty: draftArchive !== baseArchive
    readonly property bool dirty: uploadDirty || filesDirty || captureDirty
    readonly property bool valid: urlCheck.error === "" && tokenError === ""
    readonly property bool firstRun: baseUrl === "" && baseToken === ""

    // ---- form feedback
    property bool touchedUrl: false
    property bool touchedToken: false
    property string urlNote: ""
    property string tokenNote: ""
    property string retentionNote: ""
    property string providerNote: ""
    property bool revealed: false
    property bool moreProviders: false
    property bool showNextShortcut: false
    readonly property string urlErrorShown: touchedUrl ? urlCheck.error : ""
    readonly property string tokenErrorShown: touchedToken ? tokenError : ""
    readonly property int problems: (urlErrorShown !== "" ? 1 : 0) + (tokenErrorShown !== "" ? 1 : 0)

    // ---- test / save tracking
    property string lastAction: ""            // "" | test | save
    property bool awaitingTest: false
    property bool stillWaiting: false
    property bool hasTested: false
    property string testedUrl: ""
    property string testedToken: ""
    property bool testedOk: false
    property var testedInfo: ({})
    readonly property bool testedMatchesDraft: hasTested && testedUrl === cleanUrl && testedToken === draftToken
    // Server limits apply only while they describe the values that were tested.
    readonly property var activeInfo: testedOk && testedMatchesDraft ? testedInfo : ({})
    readonly property bool maxKnown: FormLogic.retentionMaxKnown(activeInfo)
    readonly property int retentionMax: FormLogic.retentionMax(activeInfo)

    property string cardType: ""              // "" | testOk | testFailed | saveFailed
    property string cardStatus: ""
    property string cardHost: ""
    property var cardInfo: ({})
    readonly property bool cardStale: cardType !== "" && cardType !== "saveFailed" && !testedMatchesDraft

    property string savedNote: ""             // "" | verified | unverified
    property string flashText: ""
    // An edit after a test replaces the passing "Connection works" with the stale notice at once.
    onCardStaleChanged: if (cardStale) flashText = ""
    property string flashKind: ""             // "" | ok | error
    readonly property bool unverified: !dirty && savedNote === "unverified" && !(testedOk && testedMatchesDraft)

    readonly property string testBlockedReason: testing ? qsTr("A connection test is running.")
        : (!valid ? qsTr("Enter a valid server address and token first.") : "")
    readonly property string saveBlockedReason: testing ? qsTr("Wait for the connection test to finish.")
        : (!valid ? qsTr("Enter a valid server address and token first.")
                  : (!dirty ? qsTr("There are no changes to save.") : ""))

    readonly property string footerKind: {
        if (testing)
            return "";
        if (flashText !== "")
            return flashKind;
        return problems > 0 ? "error" : "";
    }
    readonly property string footerText: {
        if (signingIn)
            return ctlStatus;
        if (testing)
            return stillWaiting ? qsTr("Still waiting. The server may be slow or unreachable.")
                                : qsTr("Contacting %1…").arg(hostOf(cleanUrl));
        if (flashText !== "")
            return flashText;
        if (problems > 0)
            return problems === 1 ? qsTr("1 problem") : qsTr("%1 problems").arg(problems);
        if (firstRun && !valid)
            return canSignIn ? qsTr("Enter a server address.") : qsTr("Enter a server address and token.");
        if (cardStale)
            return dirty ? qsTr("Unsaved changes · Settings changed since last test") : qsTr("Settings changed since last test");
        if (dirty)
            return qsTr("Unsaved changes");
        if (unverified)
            return qsTr("Saved, not verified");
        return "";
    }

    property int page: 0
    // Tests turn this off so that they never touch the real clipboard: Paste then reads
    // testClipboard, and lastCopied still records what Copy would have written.
    property bool useSystemClipboard: true
    property string testClipboard: ""
    property string lastCopied: ""
    property bool allowClose: false
    property var guardReturnItem: null
    readonly property var pageTitles: [qsTr("Upload"), qsTr("Files & archives"), qsTr("Capture"), qsTr("Shortcut")]

    function has(key: string): bool {
        return controller !== null && controller !== undefined && controller[key] !== undefined;
    }

    function hostOf(url: string): string {
        var c = FormLogic.checkServerUrl(url);
        return c.host !== "" ? c.host : qsTr("the server");
    }

    function say(text: string) {
        if (text !== "")
            statusLabel.Accessible.announce(text);
    }

    function flash(text: string, kind: string, ms: int) {
        flashText = text;
        flashKind = kind;
        flashTimer.interval = ms > 0 ? ms : 3000;
        flashTimer.restart();
    }

    function loadFromController() {
        baseUrl = has("serverUrl") ? String(controller.serverUrl) : "";
        baseToken = has("token") ? String(controller.token) : "";
        baseArchive = has("archiveFormat") && String(controller.archiveFormat) === "tar.zst" ? "tar.zst" : "zip";
        baseRetention = has("retentionDays") ? Math.max(0, Number(controller.retentionDays)) : 0;
        baseCapture = has("captureMode") ? String(controller.captureMode) : "region";
        baseDoubleClick = has("doubleClickConfirms") && controller.doubleClickConfirms === true;
        baseMagnifier = !has("showMagnifier") || controller.showMagnifier === true;
        resetDraft();
    }

    function resetDraft() {
        draftUrl = baseUrl;
        draftToken = baseToken;
        draftArchive = baseArchive;
        draftRetention = baseRetention;
        draftCapture = baseCapture;
        draftDoubleClick = baseDoubleClick;
        draftMagnifier = baseMagnifier;
        touchedUrl = false;
        touchedToken = false;
        urlNote = "";
        tokenNote = "";
        retentionNote = "";
    }

    // Tidies the address when the field loses focus (adds https://, strips trailing slashes).
    function commitUrl() {
        touchedUrl = touchedUrl || draftUrl.trim() !== "";
        if (urlCheck.error === "" && urlCheck.value !== draftUrl) {
            urlNote = urlCheck.addedScheme ? qsTr("Added https://") : "";
            draftUrl = urlCheck.value;
        }
    }

    function writeDraftToController() {
        controller.serverUrl = cleanUrl;
        controller.token = draftToken;
        controller.archiveFormat = draftArchive;
        controller.retentionDays = draftRetention;
        if (has("captureMode")) {
            controller.captureMode = draftCapture;
            controller.doubleClickConfirms = draftDoubleClick;
            controller.showMagnifier = draftMagnifier;
        }
    }

    function test() {
        commitUrl();
        if (testBlockedReason !== "") {
            touchedUrl = true;
            touchedToken = true;
            flash(testBlockedReason, "", 4000);
            return;
        }
        writeDraftToController();
        lastAction = "test";
        hasTested = true;
        testedUrl = cleanUrl;
        testedToken = draftToken;
        testedOk = false;
        testedInfo = ({});
        flashText = "";
        stillWaiting = false;
        awaitingTest = true;
        waitTimer.restart();
        controller.testConnection();
        if (!testing)
            finishTest();        // the controller answered synchronously
    }

    function finishTest() {
        if (!awaitingTest)
            return;
        awaitingTest = false;
        waitTimer.stop();
        stillWaiting = false;
        var ok = ctlKind === "success";
        testedOk = ok;
        testedInfo = ok && has("serverInfo") ? controller.serverInfo : ({});
        cardType = ok ? "testOk" : "testFailed";
        cardStatus = ctlStatus;
        cardInfo = testedInfo;
        cardHost = hostOf(testedUrl);
        if (ok)
            setRetention(draftRetention, false);
        flash(ok ? qsTr("Connection works") : qsTr("Connection test failed"), ok ? "ok" : "error", 4000);
        say(ok ? qsTr("Connected to %1. %2").arg(cardHost).arg(ctlStatus)
               : qsTr("Connection test failed. %1").arg(ctlStatus));
    }

    function beginSignIn() {
        commitUrl();
        writeDraftToController();
        lastAction = "browser";
        controller.signIn();
    }

    // Returns true when the settings were saved. save() is synchronous in core.
    function save(): bool {
        commitUrl();
        if (saveBlockedReason !== "") {
            touchedUrl = true;
            touchedToken = true;
            flash(saveBlockedReason, "", 4000);
            return false;
        }
        var wasFirstRun = firstRun;
        writeDraftToController();
        lastAction = "save";
        controller.save();
        if (has("statusKind") && String(controller.statusKind) === "error") {
            cardType = "saveFailed";
            cardStatus = ctlStatus;
            cardInfo = ({});
            cardHost = "";
            flash(qsTr("Couldn't save settings"), "error", 4000);
            say(qsTr("Couldn't save settings. %1").arg(ctlStatus));
            return false;
        }
        baseUrl = cleanUrl;
        baseToken = draftToken;
        baseArchive = draftArchive;
        baseRetention = draftRetention;
        baseCapture = draftCapture;
        baseDoubleClick = draftDoubleClick;
        baseMagnifier = draftMagnifier;
        draftUrl = baseUrl;
        var verified = testedOk && testedMatchesDraft;
        if (!verified || cardType === "saveFailed")
            cardType = "";
        savedNote = verified ? "verified" : "unverified";
        if (wasFirstRun)
            showNextShortcut = true;
        flash(verified ? qsTr("Saved · Connection works") : qsTr("Saved, not verified"), "ok", 3000);
        return true;
    }

    function revert() {
        if (!dirty)
            return;
        resetDraft();
        flash(qsTr("Reverted to the saved settings"), "", 3000);
    }

    function setRetention(value: int, announce: bool) {
        var r = FormLogic.clampRetention(value, activeInfo);
        var enteredClamp = r.clamped && r.note !== retentionNote;
        draftRetention = r.value;
        retentionNote = r.note;
        if (enteredClamp && announce)
            say(r.note);
    }

    function pasteToken() {
        var t = testClipboard.trim();
        if (useSystemClipboard) {
            clipboardHelper.text = "";
            clipboardHelper.paste();
            t = clipboardHelper.text.trim();
            clipboardHelper.text = "";
        }
        if (t === "") {
            tokenNote = qsTr("The clipboard is empty.");
            return;
        }
        draftToken = t;
        touchedToken = true;
        tokenNote = qsTr("Pasted, %1 characters").arg(t.length);
        say(tokenNote);
    }

    function copyCommand() {
        lastCopied = shortcutCommand;
        if (useSystemClipboard) {
            clipboardHelper.text = shortcutCommand;
            clipboardHelper.selectAll();
            clipboardHelper.copy();
            clipboardHelper.text = "";
        }
        copyButton.copied = true;
        copiedTimer.restart();
        say(qsTr("Copied"));
    }

    function goToPage(index: int, focusSidebar: bool) {
        page = Math.max(0, Math.min(3, index));
        if (focusSidebar)
            sidebar.forceActiveFocus(Qt.TabFocusReason);
    }

    function explain(text: string) {
        providerNote = text;
        say(text);
    }

    function guardSave() {
        if (!valid) {
            guard.close();
            touchedUrl = true;
            touchedToken = true;
            page = 0;
            (urlCheck.error !== "" ? urlField : tokenField).forceActiveFocus(Qt.TabFocusReason);
            return;
        }
        guard.close();
        if (save()) {
            allowClose = true;
            root.close();
        } else {
            saveButton.forceActiveFocus(Qt.TabFocusReason);
        }
    }

    // Scrolls the page so that the focused control is visible.
    function revealItem(item: Item) {
        var flick = pages.children[page];
        if (!item || !flick || flick.contentItem === undefined)
            return;
        var p = item.parent;
        while (p && p !== flick.contentItem)
            p = p.parent;
        if (!p)
            return;
        var top = item.mapToItem(flick.contentItem, 0, 0).y;
        if (top < flick.contentY + Theme.s4)
            flick.contentY = Math.max(0, top - Theme.s5);
        else if (top + item.height > flick.contentY + flick.height - Theme.s4)
            flick.contentY = Math.min(Math.max(0, flick.contentHeight - flick.height), top + item.height - flick.height + Theme.s5);
    }

    title: qsTr("grab Settings")
    width: Math.round(Math.max(720, Theme.base * 52))
    height: Math.round(Math.max(640, Theme.base * 44))
    minimumWidth: 560
    minimumHeight: 480
    color: Theme.bg

    Component.onCompleted: {
        loadFromController();
        if (firstRun)
            urlField.forceActiveFocus(Qt.OtherFocusReason);
        else
            sidebar.forceActiveFocus(Qt.OtherFocusReason);
    }

    onVisibleChanged: if (visible) allowClose = false
    onActiveFocusItemChanged: revealItem(activeFocusItem)
    onTestingChanged: if (!testing) finishTest()
    onClosing: (close) => {
        if (allowClose) {
            revealed = false;
            return;
        }
        commitUrl();
        if (dirty) {
            close.accepted = false;
            if (!guard.opened) {
                guardReturnItem = activeFocusItem;
                guard.open();
            }
        } else {
            revealed = false;       // the token re-masks when the window closes
        }
    }

    Timer {
        id: flashTimer
        onTriggered: root.flashText = ""
    }

    Timer {
        id: waitTimer
        interval: 15000
        onTriggered: root.stillWaiting = true
    }

    Timer {
        id: copiedTimer
        interval: 2000
        onTriggered: copyButton.copied = false
    }

    Timer {
        id: urlPause
        interval: 300
        onTriggered: root.touchedUrl = true
    }

    Timer {
        id: tokenPause
        interval: 300
        onTriggered: root.touchedToken = true
    }

    TextEdit {
        id: clipboardHelper
        visible: false
        Accessible.ignored: true
    }

    Shortcut {
        sequences: ["Ctrl+S"]
        enabled: !guard.opened
        onActivated: root.save()
    }

    Shortcut {
        sequences: ["Ctrl+Return", "Ctrl+Enter", "F5"]
        enabled: !guard.opened
        onActivated: root.test()
    }

    Shortcut {
        sequences: ["Ctrl+1"]
        enabled: !guard.opened
        onActivated: root.goToPage(0, true)
    }

    Shortcut {
        sequences: ["Ctrl+2"]
        enabled: !guard.opened
        onActivated: root.goToPage(1, true)
    }

    Shortcut {
        sequences: ["Ctrl+3"]
        enabled: !guard.opened
        onActivated: root.goToPage(2, true)
    }

    Shortcut {
        sequences: ["Ctrl+4"]
        enabled: !guard.opened
        onActivated: root.goToPage(3, true)
    }

    Shortcut {
        sequences: ["Escape", "Ctrl+W"]
        enabled: !guard.opened
        onActivated: root.close()
    }

    Shortcut {
        sequences: ["Alt+S"]
        enabled: !guard.opened
        onActivated: {
            root.page = 0;
            urlField.forceActiveFocus(Qt.ShortcutFocusReason);
        }
    }

    Shortcut {
        sequences: ["Alt+A"]
        enabled: !guard.opened
        onActivated: {
            root.page = 0;
            tokenField.forceActiveFocus(Qt.ShortcutFocusReason);
        }
    }

    Shortcut {
        sequences: ["Alt+R"]
        enabled: !guard.opened
        onActivated: {
            root.page = 0;
            retentionSpin.forceActiveFocus(Qt.ShortcutFocusReason);
        }
    }

    // A scrolling page with padded column content.
    component SettingsPage: Flickable {
        id: pageFlick

        default property alias content: pageColumn.data
        property string heading: ""

        contentWidth: width
        contentHeight: pageColumn.implicitHeight + 2 * Theme.s5
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Accessible.role: Accessible.PageTab
        Accessible.name: heading

        ScrollBar.vertical: ScrollBar {
            policy: pageFlick.contentHeight > pageFlick.height ? ScrollBar.AlwaysOn : ScrollBar.AsNeeded
        }

        ColumnLayout {
            id: pageColumn
            x: Theme.s5
            y: Theme.s5
            width: pageFlick.width - 2 * Theme.s5 - Theme.s2
            spacing: Theme.s3

            GText {
                Layout.fillWidth: true
                kind: "heading"
                text: pageFlick.heading
            }
        }
    }

    // Field label with an underlined Alt mnemonic.
    component FieldLabel: GText {
        property string plain: ""
        property string mnemonic: ""

        Layout.fillWidth: true
        Layout.topMargin: Theme.s3
        kind: "strong"
        textFormat: mnemonic !== "" ? Text.StyledText : Text.PlainText
        text: {
            var i = mnemonic !== "" ? plain.indexOf(mnemonic) : -1;
            return i < 0 ? plain : plain.slice(0, i) + "<u>" + mnemonic + "</u>" + plain.slice(i + 1);
        }
        Accessible.name: plain
    }

    // A planned option: focusable so that its reason can be read, never editable.
    component PlannedRow: Control {
        id: planned

        property string title: ""
        property string value: ""
        property string reason: qsTr("Coming later")

        Layout.fillWidth: true
        implicitHeight: Math.max(Theme.controlHeight + Theme.s2, plannedText.implicitHeight + 2 * Theme.s2)
        focusPolicy: Qt.StrongFocus

        Accessible.role: Accessible.StaticText
        Accessible.name: value !== "" ? qsTr("%1: %2. Unavailable. %3").arg(title).arg(value).arg(reason)
                                      : qsTr("%1. Unavailable. %2").arg(title).arg(reason)
        Accessible.focusable: true

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                root.say(planned.reason);
                event.accepted = true;
            }
        }

        background: Rectangle {
            radius: Theme.radiusControl
            color: Theme.surface
            border.width: 1
            border.color: Theme.border

            GFocusRing {
                active: planned.visualFocus
            }
        }

        contentItem: Item {
            Column {
                id: plannedText
                anchors.left: parent.left
                anchors.leftMargin: Theme.s4
                anchors.right: plannedBadge.left
                anchors.rightMargin: Theme.s3
                anchors.verticalCenter: parent.verticalCenter

                GText {
                    width: parent.width
                    kind: "strong"
                    muted: true
                    text: planned.title
                    Accessible.ignored: true
                }

                GText {
                    width: parent.width
                    kind: "caption"
                    muted: true
                    visible: text !== ""
                    text: planned.value
                    Accessible.ignored: true
                }
            }

            GBadge {
                id: plannedBadge
                anchors.right: parent.right
                anchors.rightMargin: Theme.s4
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Coming later")
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            GSidebar {
                id: sidebar
                objectName: "sidebar"
                Layout.fillHeight: true
                currentIndex: root.page
                model: [
                    { title: root.pageTitles[0], icon: "upload", dirty: root.uploadDirty },
                    { title: root.pageTitles[1], icon: "archive", dirty: root.filesDirty },
                    { title: root.pageTitles[2], icon: "region", dirty: false },
                    { title: root.pageTitles[3], icon: "keyboard", dirty: false }
                ]
                onPicked: (index) => root.page = index
            }

            Rectangle {
                Layout.fillHeight: true
                implicitWidth: 1
                color: Theme.border
            }

            StackLayout {
                id: pages
                objectName: "pages"
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: root.page

                // ================= Upload =================
                SettingsPage {
                    id: uploadPage
                    objectName: "pageUpload"
                    heading: root.pageTitles[0]

                    GBanner {
                        objectName: "setupBanner"
                        Layout.fillWidth: true
                        visible: root.firstRun
                        text: qsTr("Set up your server to start uploading. You need its address and an access token.")
                    }

                    RowLayout {
                        visible: root.showNextShortcut
                        Layout.fillWidth: true
                        spacing: Theme.s2

                        GBanner {
                            objectName: "nextShortcutBanner"
                            Layout.fillWidth: true
                            iconName: "keyboard"
                            text: qsTr("Next: set a shortcut so one key starts a capture.")
                        }

                        GButton {
                            objectName: "nextShortcutButton"
                            text: qsTr("Open the Shortcut page")
                            onActivated: {
                                root.showNextShortcut = false;
                                root.goToPage(3, true);
                            }
                        }
                    }

                    // The one live destination. Other providers live in the disclosure at the bottom.
                    Rectangle {
                        objectName: "providerRow"
                        Layout.fillWidth: true
                        implicitHeight: providerRowLayout.implicitHeight + 2 * Theme.s2
                        radius: Theme.radiusControl
                        color: Theme.surface
                        border.width: 1
                        border.color: Theme.border

                        Accessible.role: Accessible.StaticText
                        Accessible.name: qsTr("Uploads go to: Home server, HTTP(S) grab server, live")

                        RowLayout {
                            id: providerRowLayout
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Theme.s3
                            anchors.rightMargin: Theme.s3
                            spacing: Theme.s2

                            GIcon {
                                name: "link"
                            }

                            GText {
                                kind: "strong"
                                text: qsTr("Home server")
                                Accessible.ignored: true
                            }

                            GText {
                                Layout.fillWidth: true
                                muted: true
                                text: qsTr("HTTP(S) grab server")
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                                Accessible.ignored: true
                            }

                            GBadge {
                                text: qsTr("Live")
                                tone: Theme.success
                                outline: Theme.success
                            }
                        }
                    }

                    FieldLabel {
                        plain: qsTr("Server URL")
                        mnemonic: qsTr("S")
                    }

                    GTextField {
                        id: urlField
                        objectName: "urlField"
                        Layout.fillWidth: true
                        label: qsTr("Server URL")
                        help: qsTr("The address of your grab server. https:// is added if you leave it out.")
                        message: root.urlErrorShown !== "" ? root.urlErrorShown
                               : (root.urlCheck.warning !== "" ? root.urlCheck.warning : root.urlNote)
                        invalid: root.urlErrorShown !== ""
                        placeholderText: "https://grab.example.lan"
                        inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                        text: root.draftUrl
                        onTextEdited: {
                            root.draftUrl = text;
                            root.urlNote = "";
                            urlPause.restart();
                        }
                        onActiveFocusChanged: if (!activeFocus) root.commitUrl()
                    }

                    GText {
                        Layout.fillWidth: true
                        kind: "caption"
                        muted: true
                        text: urlField.help
                        Accessible.ignored: true
                    }

                    GBanner {
                        objectName: "urlMessage"
                        Layout.fillWidth: true
                        framed: false
                        visible: text !== ""
                        kind: root.urlErrorShown !== "" ? "error" : (root.urlCheck.warning !== "" ? "warning" : "info")
                        text: urlField.message
                        onTextChanged: if (kind === "warning" && text !== "") root.say(text)
                    }

                    FieldLabel {
                        plain: qsTr("Access token")
                        mnemonic: qsTr("A")
                    }

                    GridLayout {
                        id: tokenGrid
                        Layout.fillWidth: true
                        columns: width < Theme.base * 34 ? 1 : 2
                        columnSpacing: Theme.s2
                        rowSpacing: Theme.s2

                        GTextField {
                            id: tokenField
                            objectName: "tokenField"
                            Layout.fillWidth: true
                            label: root.canSignIn ? qsTr("Access token (optional)") : qsTr("Access token")
                            help: qsTr("Stored in grab's config file, readable only by your user account.")
                            // The token itself never appears in accessible text.
                            message: (root.draftToken !== "" ? qsTr("Token set, hidden.") : qsTr("No token set."))
                                     + (root.tokenErrorShown !== "" ? " " + root.tokenErrorShown
                                                                   : (root.tokenNote !== "" ? " " + root.tokenNote : ""))
                            invalid: root.tokenErrorShown !== ""
                            echoMode: root.revealed ? TextInput.Normal : TextInput.Password
                            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                            text: root.draftToken
                            onTextEdited: {
                                // Pasting with Ctrl+V lands here: surrounding whitespace is dropped.
                                var t = text.trim();
                                if (t !== text && t.length >= text.length - 4 && text.length > 8)
                                    root.tokenNote = qsTr("Pasted, %1 characters").arg(t.length);
                                else
                                    root.tokenNote = "";
                                root.draftToken = t;
                                tokenPause.restart();
                            }
                            onActiveFocusChanged: if (!activeFocus) root.touchedToken = root.touchedToken || root.draftToken !== ""
                        }

                        RowLayout {
                            spacing: Theme.s2

                            GButton {
                                id: revealButton
                                objectName: "revealButton"
                                iconName: root.revealed ? "eye-off" : "eye"
                                text: root.revealed ? qsTr("Hide") : qsTr("Show")
                                description: root.revealed ? qsTr("Hides the token.") : qsTr("Shows the token on screen.")
                                onActivated: root.revealed = !root.revealed
                            }

                            GButton {
                                id: pasteButton
                                objectName: "pasteButton"
                                text: qsTr("Paste")
                                description: qsTr("Replaces the token with the clipboard text.")
                                onActivated: root.pasteToken()
                            }
                        }
                    }

                    GText {
                        Layout.fillWidth: true
                        kind: "caption"
                        muted: true
                        text: qsTr("Stored in grab's config file, readable only by your user account. To create one, run \"openssl rand -hex 32\" and set the same value as GRAB_TOKEN on the server.")
                    }

                    GBanner {
                        objectName: "tokenMessage"
                        Layout.fillWidth: true
                        framed: false
                        visible: text !== ""
                        kind: root.tokenErrorShown !== "" ? "error" : "info"
                        text: root.tokenErrorShown !== "" ? root.tokenErrorShown : root.tokenNote
                    }

                    Flow {
                        Layout.fillWidth: true
                        visible: root.canSignIn && root.draftToken === ""
                        spacing: Theme.s2

                        GButton {
                            objectName: "browserSignInButton"
                            variant: "secondary"
                            text: qsTr("Sign in with browser")
                            visible: !root.signingIn
                            enabled: root.urlCheck.error === "" && !root.ctlBusy
                            onActivated: root.beginSignIn()
                        }

                        GButton {
                            variant: "ghost"
                            text: qsTr("Cancel sign-in")
                            visible: root.signingIn
                            onActivated: root.controller.cancelSignIn()
                        }

                        GButton {
                            objectName: "forgetSignInButton"
                            variant: "ghost"
                            text: qsTr("Forget saved sign-in")
                            visible: !root.signingIn
                            enabled: root.urlCheck.error === "" && !root.ctlBusy
                            onActivated: {
                                root.commitUrl();
                                root.writeDraftToController();
                                root.lastAction = "browser";
                                root.controller.signOut();
                            }
                        }
                    }

                    GBanner {
                        objectName: "browserSignInStatus"
                        Layout.fillWidth: true
                        visible: root.lastAction === "browser" && root.ctlStatus !== ""
                        kind: root.ctlKind === "error" ? "error" : "info"
                        text: visible ? root.ctlStatus : ""
                    }

                    FieldLabel {
                        plain: qsTr("Retention")
                        mnemonic: qsTr("R")
                    }

                    Flow {
                        id: chipFlow
                        objectName: "retentionChips"
                        Layout.fillWidth: true
                        spacing: Theme.s2

                        readonly property bool anyChecked: FormLogic.RETENTION_PRESETS.indexOf(root.draftRetention) >= 0

                        function move(from: int, delta: int) {
                            var n = chipRepeater.count;
                            for (var k = 1; k <= n; k++) {
                                var index = (from + delta * k + n * k) % n;
                                var chip = chipRepeater.itemAt(index);
                                if (chip.enabled) {
                                    chip.forceActiveFocus(Qt.TabFocusReason);
                                    root.setRetention(FormLogic.RETENTION_PRESETS[index], true);
                                    return;
                                }
                            }
                        }

                        Accessible.role: Accessible.Grouping
                        Accessible.name: qsTr("Retention presets")

                        Repeater {
                            id: chipRepeater
                            model: FormLogic.RETENTION_PRESETS

                            delegate: GChip {
                                id: chip

                                required property int modelData
                                required property int index
                                readonly property int days: modelData

                                objectName: "chip" + modelData
                                text: modelData === 0 ? qsTr("Server default") : FormLogic.daysText(modelData)
                                checked: root.draftRetention === modelData
                                enabled: !(root.maxKnown && modelData > root.retentionMax)
                                description: enabled ? "" : qsTr("Server allows at most %1.").arg(FormLogic.daysText(root.retentionMax))
                                // One tab stop for the group; Left/Right move inside it.
                                focusPolicy: checked || activeFocus || (!chipFlow.anyChecked && index === 0) ? Qt.StrongFocus : Qt.ClickFocus
                                onChosen: root.setRetention(modelData, true)
                                Keys.onLeftPressed: chipFlow.move(index, -1)
                                Keys.onRightPressed: chipFlow.move(index, 1)
                            }
                        }
                    }

                    GSpinBox {
                        id: retentionSpin
                        objectName: "retentionSpin"
                        Layout.fillWidth: true
                        Layout.maximumWidth: Math.round(Theme.base * 24)
                        label: qsTr("Retention")
                        help: retentionSentence.text + " " + retentionHelp.text
                        from: 0
                        to: root.retentionMax
                        value: root.draftRetention
                        // A new function whenever the server limits change, so the text refreshes.
                        textFromValue: {
                            var info = root.activeInfo;
                            return function (value, locale) {
                                return FormLogic.retentionLabel(value, info);
                            };
                        }
                        valueFromText: function (text, locale) {
                            var n = FormLogic.parseRetentionText(text);
                            if (n < 0) {
                                root.retentionNote = qsTr("Enter a whole number of days, or 0 for the server default.");
                                return root.draftRetention;
                            }
                            root.setRetention(n, true);
                            return root.draftRetention;
                        }
                        onValueModified: root.setRetention(value, true)
                        Keys.onPressed: (event) => {
                            if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                                root.setRetention(Math.max(0, root.draftRetention + (event.key === Qt.Key_PageUp ? 10 : -10)), true);
                                event.accepted = true;
                            }
                        }
                    }

                    GText {
                        objectName: "retentionUnit"
                        Layout.fillWidth: true
                        kind: "caption"
                        muted: true
                        text: root.maxKnown
                              ? qsTr("Days; 0 means the server default. This server allows up to %1.").arg(root.retentionMax)
                              : qsTr("Days; 0 means the server default. Your server may reject values above its limit. Run Test connection to see it.")
                    }

                    GText {
                        id: retentionSentence
                        objectName: "retentionSentence"
                        Layout.fillWidth: true
                        text: FormLogic.retentionSentence(root.draftRetention, root.activeInfo)
                    }

                    GBanner {
                        objectName: "retentionNote"
                        Layout.fillWidth: true
                        framed: false
                        visible: text !== ""
                        text: root.retentionNote
                    }

                    GText {
                        id: retentionHelp
                        objectName: "neverDeletes"
                        Layout.fillWidth: true
                        kind: "caption"
                        muted: true
                        text: qsTr("grab never deletes files on the server; the server removes expired uploads. Changing this affects new uploads only.")
                    }

                    GText {
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.s3
                        kind: "strong"
                        text: qsTr("What this server supports")
                    }

                    GridLayout {
                        objectName: "capStrip"
                        Layout.fillWidth: true
                        columns: width < Theme.base * 34 ? 1 : 2
                        columnSpacing: Theme.s2
                        rowSpacing: Theme.s2

                        Repeater {
                            model: [
                                { key: "link", icon: "link", tone: "ok", title: qsTr("Share link"), text: qsTr("From the server") },
                                { key: "retention", icon: "clock", tone: "ok", title: qsTr("Server-side retention"), text: qsTr("Set above") },
                                { key: "size", icon: "size", tone: "", title: qsTr("Max file size"), text: FormLogic.maxSizeText(root.activeInfo) },
                                { key: "folder", icon: "archive", tone: "ok", title: qsTr("Folder upload"),
                                  text: root.draftArchive === "tar.zst" ? qsTr("As one tar.zst archive") : qsTr("As one ZIP archive") },
                                { key: "encryption", icon: root.urlCheck.scheme === "http" ? "warning" : "lock",
                                  tone: root.urlCheck.scheme === "https" ? "ok" : (root.urlCheck.scheme === "http" ? "warn" : ""),
                                  title: qsTr("Encryption"), text: FormLogic.encryptionText(root.urlCheck.error === "" ? root.urlCheck : null) }
                            ]

                            delegate: Rectangle {
                                id: cap

                                required property var modelData

                                objectName: "cap-" + modelData.key
                                Layout.fillWidth: true
                                implicitHeight: capText.implicitHeight + 2 * Theme.s2
                                radius: Theme.radiusControl
                                color: Theme.surface
                                border.width: 1
                                border.color: Theme.border

                                Accessible.role: Accessible.StaticText
                                Accessible.name: cap.modelData.title + ": " + cap.modelData.text

                                GIcon {
                                    id: capIcon
                                    x: Theme.s3
                                    y: Theme.s2 + 2
                                    name: cap.modelData.icon
                                    color: cap.modelData.tone === "ok" ? Theme.success
                                         : (cap.modelData.tone === "warn" ? Theme.warning : Theme.text)
                                }

                                Column {
                                    id: capText
                                    anchors.left: capIcon.right
                                    anchors.leftMargin: Theme.s2
                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.s3
                                    y: Theme.s2

                                    GText {
                                        width: parent.width
                                        kind: "strong"
                                        text: cap.modelData.title
                                        Accessible.ignored: true
                                    }

                                    GText {
                                        objectName: "capText-" + cap.modelData.key
                                        width: parent.width
                                        kind: "caption"
                                        muted: true
                                        text: cap.modelData.text
                                        Accessible.ignored: true
                                    }
                                }
                            }
                        }
                    }

                    // ---- other providers: visible, honest, never a fake form
                    GButton {
                        id: moreButton
                        objectName: "moreProvidersButton"
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.s3
                        variant: "ghost"
                        iconName: "info"
                        text: qsTr("More providers: S3, FTP, FTPS, SFTP (coming later)")
                        description: root.moreProviders ? qsTr("Expanded. Activate to hide the list and the comparison.")
                                                        : qsTr("Collapsed. Activate to show the list and the comparison.")
                        onActivated: {
                            root.moreProviders = !root.moreProviders;
                            if (root.moreProviders) {
                                Qt.callLater(() => {
                                    const top = providers.mapToItem(uploadPage.contentItem, 0, 0).y;
                                    uploadPage.contentY = Math.max(0, Math.min(top, uploadPage.contentHeight - uploadPage.height));
                                });
                            }
                        }
                    }

                    ColumnLayout {
                        id: providers
                        objectName: "moreProviders"
                        visible: root.moreProviders
                        Layout.fillWidth: true
                        spacing: Theme.s2

                        Repeater {
                            model: ["S3", "FTP", "FTPS", "SFTP"]

                            delegate: PlannedRow {
                                required property string modelData
                                objectName: "provider" + modelData
                                title: modelData
                                reason: qsTr("%1 isn't available yet. It is planned for a later version.").arg(modelData)
                            }
                        }

                        PlannedRow {
                            objectName: "addProfile"
                            title: qsTr("Add profile")
                            value: qsTr("One profile, \"Home server\", is available today.")
                            reason: qsTr("More than one profile is planned for a later version.")
                        }

                        GText {
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.s2
                            kind: "strong"
                            text: qsTr("What each provider supports")
                        }

                        GridLayout {
                            id: matrix
                            objectName: "capabilityMatrix"
                            Layout.fillWidth: true
                            columns: 6
                            columnSpacing: Theme.s2
                            rowSpacing: Theme.s1

                            readonly property var heads: [qsTr("Capability"), qsTr("HTTP(S) grab server"), qsTr("S3"), qsTr("FTP"), qsTr("FTPS"), qsTr("SFTP")]
                            readonly property var rows: [
                                [qsTr("In this version"), qsTr("Live"), qsTr("Coming later"), qsTr("Coming later"), qsTr("Coming later"), qsTr("Coming later")],
                                [qsTr("Sign-in"), qsTr("Access token"), qsTr("Access key and secret"), qsTr("User and password"), qsTr("User and password"), qsTr("Password or key file")],
                                [qsTr("Encrypted connection"), qsTr("Yes with https, no with http"), qsTr("Yes"), qsTr("No"), qsTr("Yes"), qsTr("Yes")],
                                [qsTr("Share link"), qsTr("Made by the server"), qsTr("Needs a public address"), qsTr("Needs a public address"), qsTr("Needs a public address"), qsTr("Needs a public address")],
                                [qsTr("Expiry set in grab"), qsTr("Yes"), qsTr("No, set it on the bucket"), qsTr("No"), qsTr("No"), qsTr("No")],
                                [qsTr("grab deletes expired files"), qsTr("Never"), qsTr("Never"), qsTr("Never"), qsTr("Never"), qsTr("Never")],
                                [qsTr("Largest upload"), qsTr("Shown after Test connection"), qsTr("5 GB per file"), qsTr("Set by the server"), qsTr("Set by the server"), qsTr("Set by the server")],
                                [qsTr("Folders"), qsTr("One archive (ZIP or tar.zst)"), qsTr("One archive"), qsTr("One archive"), qsTr("One archive"), qsTr("One archive")]
                            ]
                            readonly property var cells: {
                                var out = [];
                                for (var c = 0; c < heads.length; c++)
                                    out.push({ text: heads[c], head: true, name: heads[c] });
                                for (var r = 0; r < rows.length; r++) {
                                    for (var k = 0; k < 6; k++)
                                        out.push({ text: rows[r][k], head: k === 0,
                                                   name: k === 0 ? rows[r][0] : heads[k] + ", " + rows[r][0] + ": " + rows[r][k] });
                                }
                                return out;
                            }

                            Repeater {
                                model: matrix.cells

                                delegate: GText {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.alignment: Qt.AlignTop
                                    kind: "caption"
                                    font.weight: modelData.head ? Font.DemiBold : Font.Normal
                                    text: modelData.text
                                    Accessible.name: modelData.name
                                }
                            }
                        }
                    }

                    GBanner {
                        objectName: "providerNote"
                        Layout.fillWidth: true
                        framed: false
                        visible: text !== ""
                        text: root.providerNote
                    }
                }

                // ================= Files & archives =================
                SettingsPage {
                    objectName: "pageFiles"
                    heading: root.pageTitles[1]

                    FieldLabel {
                        plain: qsTr("Folder archive format")
                    }

                    GText {
                        id: archiveHelp
                        objectName: "archiveHelp"
                        Layout.fillWidth: true
                        kind: "caption"
                        muted: true
                        text: qsTr("A folder is packed into one archive before it is uploaded. TAR.ZST is a compressed archive commonly supported on Linux. ZIP is easier to open across platforms.")
                    }

                    GRadio {
                        id: zipRadio
                        objectName: "archiveZip"
                        Layout.fillWidth: true
                        text: qsTr("ZIP")
                        badge: qsTr("Default")
                        description: qsTr("Easier to open across platforms.") + " " + archiveScope.text
                        checked: root.draftArchive === "zip"
                        onToggled: if (checked) root.draftArchive = "zip"
                    }

                    GRadio {
                        id: tarRadio
                        objectName: "archiveTarZst"
                        Layout.fillWidth: true
                        text: qsTr("TAR.ZST")
                        description: qsTr("A compressed archive commonly supported on Linux.") + " " + archiveScope.text
                        checked: root.draftArchive === "tar.zst"
                        onToggled: if (checked) root.draftArchive = "tar.zst"
                    }

                    FieldLabel {
                        plain: qsTr("Example")
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: previewFlow.implicitHeight + 2 * Theme.s3
                        radius: Theme.radiusControl
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.borderStrong

                        Accessible.role: Accessible.StaticText
                        Accessible.name: qsTr("my-folder uploads as %1").arg(archivePreview.text)

                        Flow {
                            id: previewFlow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: Theme.s4
                            spacing: Theme.s2

                            GIcon {
                                name: "folder"
                            }

                            GText {
                                kind: "mono"
                                text: "my-folder"
                                Accessible.ignored: true
                            }

                            GText {
                                muted: true
                                text: qsTr("uploads as")
                                Accessible.ignored: true
                            }

                            GIcon {
                                name: "archive"
                            }

                            GText {
                                id: archivePreview
                                objectName: "archivePreview"
                                kind: "mono"
                                text: FormLogic.archiveFileName(root.draftArchive)
                                Accessible.ignored: true
                            }
                        }
                    }

                    GText {
                        id: archiveScope
                        objectName: "archiveScope"
                        Layout.fillWidth: true
                        kind: "caption"
                        muted: true
                        text: root.platformOs === "linux"
                              ? qsTr("Single files upload as they are. Applies to folders uploaded from the CLI or Dolphin.")
                              : qsTr("Single files upload as they are. Applies to folders uploaded from the CLI.")
                    }
                }

                // ================= Capture =================
                SettingsPage {
                    objectName: "pageCapture"
                    heading: root.pageTitles[2]

                    GCard {
                        Layout.fillWidth: true

                        GBanner {
                            objectName: "captureRule"
                            Layout.fillWidth: true
                            framed: false
                            kind: "success"
                            text: root.draftDoubleClick
                                  ? qsTr("Press Enter, choose Upload, or double-click the selection to upload.")
                                  : qsTr("Press Enter or choose Upload to share the selection.")
                        }

                        GBanner {
                            objectName: "captureModes"
                            Layout.fillWidth: true
                            framed: false
                            text: root.windowCaptureAvailable
                                  ? qsTr("Use the desktop window picker to capture a window, including a covered window.")
                                  : qsTr("This desktop supports region and display captures.")
                        }
                    }

                    FieldLabel {
                        plain: qsTr("Default capture mode")
                    }

                    ComboBox {
                        id: captureOption
                        objectName: "prefDefaultMode"
                        Layout.fillWidth: true
                        textRole: "label"
                        valueRole: "value"
                        Accessible.name: qsTr("Default capture mode")
                        model: [
                            { label: qsTr("Region"), value: "region" },
                            { label: qsTr("Display"), value: "display" }
                        ].concat(root.windowCaptureAvailable ? [{ label: qsTr("Window"), value: "window" }] : [])
                        currentIndex: Math.max(0, model.findIndex(option => option.value === root.draftCapture))
                        onActivated: root.draftCapture = currentValue
                    }

                    CheckBox {
                        objectName: "prefDoubleClick"
                        text: qsTr("Double-click the selection to upload")
                        checked: root.draftDoubleClick
                        onToggled: root.draftDoubleClick = checked
                    }

                    CheckBox {
                        objectName: "prefMagnifier"
                        text: qsTr("Show magnifier")
                        checked: root.draftMagnifier
                        onToggled: root.draftMagnifier = checked
                    }
                }

                // ================= Shortcut =================
                SettingsPage {
                    objectName: "pageShortcut"
                    heading: root.pageTitles[3]

                    readonly property bool kde: root.platformOs === "linux"

                    GText {
                        objectName: "shortcutIntro"
                        Layout.fillWidth: true
                        text: root.platformOs === "linux"
                              ? qsTr("grab does not run in the background, so the key is set in KDE's System Settings. It runs the command below.")
                              : qsTr("Recording a shortcut inside grab is planned for a later release. Until then, use your system's shortcut tool to run the command below.")
                    }

                    Repeater {
                        model: root.platformOs === "linux" ? [
                            qsTr("1. Open System Settings, go to Keyboard → Shortcuts, and choose Add New → Command or Script."),
                            qsTr("2. Paste the command below into the command box and add it."),
                            qsTr("3. Select the new entry, choose Add custom shortcut, and press the key you want, for example Print Screen.")
                        ] : []

                        delegate: GText {
                            required property string modelData
                            required property int index
                            objectName: "shortcutStep" + index
                            Layout.fillWidth: true
                            text: modelData
                        }
                    }

                    FieldLabel {
                        plain: qsTr("Command")
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2

                        GTextField {
                            id: commandField
                            objectName: "commandField"
                            Layout.fillWidth: true
                            readOnly: true
                            label: qsTr("Command")
                            help: qsTr("Read-only. Use Copy, then paste it into your system's shortcut settings.")
                            text: root.shortcutCommand
                        }

                        GButton {
                            id: copyButton
                            objectName: "copyCommandButton"
                            property bool copied: false
                            iconName: copied ? "check" : "copy"
                            text: copied ? qsTr("Copied") : qsTr("Copy")
                            description: qsTr("Copies the command.")
                            onActivated: root.copyCommand()
                        }
                    }

                    GButton {
                        objectName: "openSystemSettingsButton"
                        visible: root.canOpenShortcutSettings
                        iconName: "open"
                        text: qsTr("Open System Settings")
                        onActivated: root.controller.openShortcutSettings()
                    }

                    GBanner {
                        objectName: "spectacleNote"
                        Layout.fillWidth: true
                        visible: root.platformOs === "linux"
                        kind: "warning"
                        text: qsTr("Print Screen is used by Spectacle on a fresh install; change that entry first.")
                    }

                    GBanner {
                        objectName: "detectNote"
                        Layout.fillWidth: true
                        framed: false
                        text: qsTr("grab can't detect whether the shortcut is set.")
                    }

                    PlannedRow {
                        objectName: "prefRecorder"
                        title: qsTr("Record a shortcut in grab")
                        value: root.platformOs === "linux" ? qsTr("On KDE, shortcuts are set in System Settings.")
                                                           : qsTr("Planned for a later release.")
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Theme.border
        }

        // ---- result of the last test or failed save: always visible, above the buttons
        Rectangle {
            id: resultCard
            objectName: "resultCard"
            visible: root.cardType !== ""
            Layout.fillWidth: true
            implicitHeight: Math.min(resultColumn.implicitHeight + 2 * Theme.s3, root.height * 0.32)
            color: Theme.surface

            Accessible.role: root.cardType === "testOk" ? Accessible.StaticText : Accessible.AlertMessage
            Accessible.name: resultTitle.text + ". " + root.cardStatus

            Rectangle {
                width: 3
                height: parent.height
                color: root.cardType === "testOk" ? Theme.success : Theme.danger
            }

            Flickable {
                id: resultScroll
                anchors.fill: parent
                contentWidth: width
                contentHeight: resultColumn.implicitHeight + 2 * Theme.s3
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                ScrollBar.vertical: ScrollBar {}

                ColumnLayout {
                    id: resultColumn
                    x: Theme.s4
                    y: Theme.s3
                    width: resultScroll.width - 2 * Theme.s4
                    spacing: Theme.s1

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2

                        GIcon {
                            name: root.cardType === "testOk" ? "check" : "error"
                            color: root.cardType === "testOk" ? Theme.success : Theme.danger
                        }

                        GText {
                            id: resultTitle
                            objectName: "resultTitle"
                            Layout.fillWidth: true
                            kind: "strong"
                            text: root.cardType === "testOk" ? qsTr("Connected to %1").arg(root.cardHost)
                                : (root.cardType === "testFailed" ? qsTr("Connection test failed") : qsTr("Couldn't save settings"))
                        }

                        GBadge {
                            objectName: "resultStale"
                            visible: root.cardStale
                            text: qsTr("Settings changed since last test")
                        }

                        GButton {
                            objectName: "resultDismiss"
                            variant: "ghost"
                            iconName: "close"
                            tip: qsTr("Dismiss this message")
                            onActivated: root.cardType = ""
                        }
                    }

                    GText {
                        objectName: "resultStatus"
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: root.cardStatus
                        wrapMode: Text.Wrap
                    }

                    GText {
                        objectName: "resultInfo"
                        Layout.fillWidth: true
                        visible: root.cardType === "testOk" && text !== ""
                        kind: "caption"
                        muted: true
                        text: {
                            var rows = FormLogic.serverInfoRows(root.cardInfo);
                            var parts = [];
                            for (var i = 0; i < rows.length; i++)
                                parts.push(rows[i].label + ": " + rows[i].value);
                            return parts.join("  ·  ");
                        }
                    }

                    GText {
                        objectName: "resultHelp"
                        Layout.fillWidth: true
                        visible: root.cardType !== "testOk"
                        kind: "caption"
                        muted: true
                        text: qsTr("Check that the address is right and the server is running, that the token is current, and for HTTPS with your own certificate authority, that its CA certificate is installed in your system's trust store (grab has no option to skip certificate checks).")
                    }
                }
            }
        }

        Rectangle {
            visible: resultCard.visible
            Layout.fillWidth: true
            implicitHeight: 1
            color: Theme.border
        }

        // ---- footer: status on the left, actions on the right
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: footerFlow.implicitHeight + 2 * Theme.s3
            color: Theme.surface

            GridLayout {
                id: footerFlow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Theme.s4
                anchors.rightMargin: Theme.s4
                columns: width < Theme.base * 44 ? 1 : 2
                columnSpacing: Theme.s2
                rowSpacing: Theme.s2

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2

                    GIcon {
                        visible: root.footerKind !== "" && root.footerText !== ""
                        name: root.footerKind === "ok" ? "check" : "error"
                        color: root.footerKind === "ok" ? Theme.success : Theme.danger
                    }

                    GText {
                        id: statusLabel
                        objectName: "statusLabel"
                        Layout.fillWidth: true
                        color: root.footerKind === "ok" ? Theme.success : (root.footerKind === "error" ? Theme.danger : Theme.textMuted)
                        text: root.footerText
                        Accessible.role: root.footerKind === "error" ? Accessible.AlertMessage : Accessible.StaticText
                        onTextChanged: root.say(statusLabel.text)
                    }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: Theme.s2

                    GButton {
                        objectName: "testNowButton"
                        visible: root.unverified && !root.testing
                        variant: "ghost"
                        text: qsTr("Test now")
                        onActivated: root.test()
                    }

                    GButton {
                        id: testButton
                        objectName: "testButton"
                        // Nothing to test on the Capture and Shortcut pages (Ctrl+Enter still works).
                        visible: root.page < 2
                        text: root.testing ? qsTr("Testing…") : qsTr("Test connection")
                        busy: root.testing
                        softDisabled: root.testBlockedReason !== ""
                        disabledReason: root.testBlockedReason
                        description: qsTr("Checks the address and token as entered, without saving. Shortcut: Ctrl+Enter.")
                        onActivated: root.test()
                        onRefused: root.test()
                    }

                    GButton {
                        id: revertButton
                        objectName: "revertButton"
                        text: qsTr("Revert")
                        softDisabled: !root.dirty
                        disabledReason: qsTr("There are no changes to revert.")
                        description: qsTr("Goes back to the saved settings.")
                        onActivated: root.revert()
                        onRefused: (reason) => root.flash(reason, "", 3000)
                    }

                    GButton {
                        id: saveButton
                        objectName: "saveButton"
                        variant: "primary"
                        text: qsTr("Save")
                        softDisabled: root.saveBlockedReason !== ""
                        disabledReason: root.saveBlockedReason
                        description: qsTr("Shortcut: Ctrl+S.")
                        onActivated: root.save()
                        onRefused: root.save()
                    }
                }
            }
        }
    }

    // ---- unsaved changes
    Dialog {
        id: guard
        objectName: "closeGuard"
        anchors.centerIn: parent
        width: Math.min(root.width - 2 * Theme.s5, Math.round(Theme.base * 32))
        modal: true
        closePolicy: Popup.CloseOnEscape
        padding: Theme.s5
        title: qsTr("Save your changes?")

        onOpened: guardSaveButton.forceActiveFocus(Qt.TabFocusReason)
        onClosed: {
            if (root.guardReturnItem !== null && !root.allowClose && root.activeFocusItem === null)
                root.guardReturnItem.forceActiveFocus(Qt.TabFocusReason);
        }

        Overlay.modal: Rectangle {
            color: Theme.scrim
        }

        background: Rectangle {
            radius: Theme.radiusCard
            color: Theme.surface
            border.width: 1
            border.color: Theme.borderStrong
        }

        header: Item {}

        contentItem: ColumnLayout {
            spacing: Theme.s3

            Accessible.role: Accessible.AlertMessage
            Accessible.name: guard.title
            Accessible.description: guardText.text

            GText {
                Layout.fillWidth: true
                kind: "title"
                text: guard.title
            }

            GText {
                id: guardText
                objectName: "guardText"
                Layout.fillWidth: true
                text: root.valid ? qsTr("You have unsaved changes. Closing without saving discards them.")
                                 : qsTr("You have unsaved changes, and some of them have problems that must be fixed before saving.")
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s2

                GButton {
                    objectName: "guardCancelButton"
                    variant: "ghost"
                    text: qsTr("Cancel")
                    description: qsTr("Keeps the window open.")
                    onActivated: guard.close()
                }

                Item {
                    Layout.fillWidth: true
                }

                GButton {
                    objectName: "guardDiscardButton"
                    text: qsTr("Discard")
                    description: qsTr("Closes without saving.")
                    onActivated: {
                        root.allowClose = true;
                        guard.close();
                        root.close();
                    }
                }

                GButton {
                    id: guardSaveButton
                    objectName: "guardSaveButton"
                    variant: "primary"
                    text: root.valid ? qsTr("Save") : qsTr("Fix problems")
                    onActivated: root.guardSave()
                }
            }
        }
    }
}
