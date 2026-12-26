import QtQuick

// Fixture controller for SnipWindow: the agreed contract (design/requirements.md section 3.1)
// plus call recording. Tests drive the outcome with the finish*() helpers; previews set
// `autoOutcome` so that an upload plays out on a timer.
QtObject {
    id: fixture

    // ---- contract
    property url imageUrl: ""
    property int imageWidth: 1920
    property int imageHeight: 1080
    property bool busy: false
    property string status: ""
    property string statusKind: "idle"
    property real progress: -1
    property string resultUrl: ""
    property bool copied: false
    property var capabilities: ({ region: true, fullDisplay: true, activeWindow: false, windowPick: false, coveredWindows: false })

    signal closed()

    function confirm(x, y, width, height, displayWidth, displayHeight) {
        confirmCount++;
        lastConfirm = [x, y, width, height, displayWidth, displayHeight];
        confirmArgs = confirmArgs.concat([lastConfirm]);
        startUpload();
    }

    property var imageCopied: null
    function copyImage(x, y, w, h) {
        imageCopied = [x, y, w, h];
        return true;
    }

    function confirmFull() {
        confirmFullCount++;
        startUpload();
    }

    function cancel() {
        cancelCount++;
        if (busy) {
            timer.stop();
            busy = false;
            statusKind = "idle";
            status = "Upload canceled.";
            progress = -1;
        } else {
            closeRequests++;
            closed();
        }
    }

    function retryCopy() {
        retryCopyCount++;
        if (resultUrl === "")
            return;
        copied = copyRetrySucceeds;
        status = copied ? "Link copied." : "Copy the link below.";
    }

    // ---- recording
    property int confirmCount: 0
    property int confirmFullCount: 0
    property int cancelCount: 0
    property int closeRequests: 0
    property int retryCopyCount: 0
    property var lastConfirm: null
    property var confirmArgs: []

    // ---- outcome control
    property bool copyRetrySucceeds: true
    property string autoOutcome: ""        // "" (manual) | success | copyFailed | error | errorThenSuccess
    property int autoDurationMs: 1500
    property bool autoDeterminate: true
    property int attempts: 0
    property real startedAt: 0

    function startUpload() {
        attempts++;
        busy = true;
        statusKind = "uploading";
        status = "Uploading…";
        progress = autoOutcome !== "" && autoDeterminate ? 0 : -1;
        resultUrl = "";
        copied = false;
        if (autoOutcome !== "") {
            startedAt = Date.now();
            timer.start();
        }
    }

    function finishSuccess(linkCopied) {
        timer.stop();
        busy = false;
        progress = 1;
        resultUrl = "https://grab.home.lan/s/7Hq2mZ.png";
        copied = linkCopied;
        status = linkCopied ? "Link copied." : "Copy the link below.";
        statusKind = "success";
    }

    function finishError(text) {
        timer.stop();
        busy = false;
        progress = -1;
        status = text;
        statusKind = "error";
    }

    function reset() {
        timer.stop();
        busy = false;
        status = "";
        statusKind = "idle";
        progress = -1;
        resultUrl = "";
        copied = false;
        confirmCount = 0;
        confirmFullCount = 0;
        cancelCount = 0;
        closeRequests = 0;
        retryCopyCount = 0;
        lastConfirm = null;
        confirmArgs = [];
        attempts = 0;
    }

    property Timer timer: Timer {
        interval: 100
        repeat: true
        onTriggered: {
            var f = (Date.now() - fixture.startedAt) / fixture.autoDurationMs;
            if (f < 1) {
                if (fixture.autoDeterminate)
                    fixture.progress = f;
                return;
            }
            if (fixture.autoOutcome === "error" || (fixture.autoOutcome === "errorThenSuccess" && fixture.attempts === 1))
                fixture.finishError("The server rejected the upload token. Check it in grab settings.");
            else
                fixture.finishSuccess(fixture.autoOutcome !== "copyFailed");
        }
    }
}
