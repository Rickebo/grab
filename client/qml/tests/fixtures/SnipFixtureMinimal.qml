import QtQuick

// Only the members from the first handoff (core.md): no statusKind, progress, resultUrl,
// copied, capabilities, confirmFull or retryCopy. SnipWindow must still work as a region
// selector with this controller.
QtObject {
    property url imageUrl: ""
    property int imageWidth: 1920
    property int imageHeight: 1080
    property bool busy: false
    property string status: ""

    property int confirmCount: 0
    property int cancelCount: 0
    property var lastConfirm: null

    function confirm(x, y, width, height, displayWidth, displayHeight) {
        confirmCount++;
        lastConfirm = [x, y, width, height, displayWidth, displayHeight];
        busy = true;
    }

    function cancel() {
        cancelCount++;
        busy = false;
    }
}
