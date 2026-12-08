import QtQuick
import org.kde.layershell 1.0 as LayerShell

QtObject {
    required property Window overlay

    Component.onCompleted: {
        const layer = overlay.LayerShell.Window;
        // KWin excludes utility surfaces from its normal window opening and closing effects.
        layer.scope = "utility";
        layer.layer = LayerShell.Window.LayerOverlay;
        layer.anchors = LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom
            | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight;
        layer.exclusionZone = -1;
        layer.keyboardInteractivity = LayerShell.Window.KeyboardInteractivityOnDemand;
    }
}
