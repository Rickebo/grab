import QtQuick
import "../.."
import "../fixtures"

// Dev preview: `qml client/qml/tests/preview/SettingsPreview.qml`
// Optional arguments after `--`: empty (first run), auth, tls, okNoInfo, savefail
Item {
    id: preview

    function arg(name: string): bool {
        return Qt.application.arguments.indexOf(name) >= 0;
    }

    SettingsFixture {
        id: fixture
        serverUrl: preview.arg("empty") ? "" : "https://grab.home.lan:8443"
        token: preview.arg("empty") ? "" : "5f0c7a1e9b3d4c6a8e2f1b0d7c9a3e5f"
        autoTest: preview.arg("auth") ? "auth" : (preview.arg("tls") ? "tls" : (preview.arg("okNoInfo") ? "okNoInfo" : "ok"))
        saveFails: preview.arg("savefail")
    }

    SettingsWindow {
        controller: fixture
        visible: true
        onClosing: (close) => { if (close.accepted) Qt.callLater(Qt.quit); }
    }
}
