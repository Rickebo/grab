import QtQuick
import "../.."
import "../fixtures"

// Dev preview: `qml client/qml/tests/preview/SnipPreview.qml`
// Optional arguments after `--`: success | copyFailed | error | errorThenSuccess
Item {
    id: preview

    readonly property string outcome: {
        var known = ["success", "copyFailed", "error", "errorThenSuccess"];
        var args = Qt.application.arguments;
        for (var i = 0; i < args.length; i++) {
            if (known.indexOf(args[i]) >= 0)
                return args[i];
        }
        return "errorThenSuccess";
    }

    SnipFixture {
        id: fixture
        imageUrl: Qt.resolvedUrl("../fixtures/frame.png")
        imageWidth: 1280
        imageHeight: 800
        autoOutcome: preview.outcome
        // Core closes the window on cancel and about 1.5 s after a copied success.
        onClosed: snip.close()
        onCopiedChanged: if (copied && statusKind === "success") closeTimer.start()
        onStatusKindChanged: if (copied && statusKind === "success") closeTimer.start()
    }

    Timer {
        id: closeTimer
        interval: 1500
        onTriggered: snip.close()
    }

    SnipWindow {
        id: snip
        controller: fixture
        width: 1280
        height: 800
        visible: true
        onClosing: Qt.quit()
    }
}
