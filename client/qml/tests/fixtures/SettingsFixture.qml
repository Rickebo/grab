import QtQuick

// Fixture controller for SettingsWindow: the agreed contract (design/requirements.md section
// 3.1) plus call recording. testConnection() is asynchronous (finish it with finishTest(), or
// set autoTest for previews); save() is synchronous, as in core.
QtObject {
    id: fixture

    // ---- contract
    property string provider: "http"
    property var remote: ({})
    property string captureMode: "region"
    property bool windowCaptureAvailable: false
    property bool doubleClickConfirms: false
    property bool showMagnifier: true
    property string serverUrl: ""
    property string token: ""
    property string archiveFormat: "zip"
    property int retentionDays: 0
    property string status: ""
    property string statusKind: "idle"
    property bool busy: false
    property var serverInfo: ({})
    readonly property string shortcutCommand: "grab snip"

    function testConnection() {
        testCount++;
        calls = calls.concat(["testConnection"]);
        serverInfo = ({});
        busy = true;
        status = "Testing connection…";
        statusKind = "testing";
        if (autoTest !== "")
            timer.start();
    }

    function save() {
        saveCount++;
        calls = calls.concat(["save"]);
        if (saveFails) {
            status = "Could not save settings: permission denied.";
            statusKind = "error";
            return;
        }
        saved = ({ serverUrl: serverUrl, token: token, archiveFormat: archiveFormat, retentionDays: retentionDays, provider: provider, remote: remote });
        status = "Settings saved.";
        statusKind = "success";
    }

    // ---- recording: every write to a writable property, in order
    property var calls: []
    property int writeCount: 0
    property int testCount: 0
    property int saveCount: 0
    property var saved: null

    onServerUrlChanged: noteWrite("serverUrl")
    onTokenChanged: noteWrite("token")
    onArchiveFormatChanged: noteWrite("archiveFormat")
    onRetentionDaysChanged: noteWrite("retentionDays")

    function noteWrite(name) {
        writeCount++;
        calls = calls.concat(["set " + name]);
    }

    // ---- outcome control
    property bool saveFails: false
    property string autoTest: ""           // "" (manual) | ok | okNoInfo | auth | tls
    readonly property var fullInfo: ({ maxRetentionDays: 365, defaultRetentionDays: 30, maxUploadBytes: 536870912 })

    function finishTest(ok, info, text) {
        timer.stop();
        busy = false;
        if (ok) {
            serverInfo = info !== undefined && info !== null ? info : fullInfo;
            status = text !== undefined ? text : "Connected to the server.";
            statusKind = "success";
        } else {
            serverInfo = ({});
            status = text !== undefined ? text : "The server rejected the upload token. Check it in grab settings.";
            statusKind = "error";
        }
    }

    function resetRecording() {
        calls = [];
        writeCount = 0;
        testCount = 0;
        saveCount = 0;
    }

    property Timer timer: Timer {
        interval: 900
        onTriggered: {
            if (fixture.autoTest === "ok")
                fixture.finishTest(true, fixture.fullInfo);
            else if (fixture.autoTest === "okNoInfo")
                fixture.finishTest(true, ({}));
            else if (fixture.autoTest === "tls")
                fixture.finishTest(false, null, "TLS handshake failed: the server's certificate is self-signed or its issuer is not trusted.");
            else
                fixture.finishTest(false);
        }
    }
}
