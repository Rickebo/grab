import QtQuick

// Inline message: icon plus text, never color alone. kind: info | warning | error | success.
// With framed = false it is a compact field message (no surface, caption size).
Rectangle {
    id: control

    property string kind: "info"
    property string text: ""
    property string iconName: ""
    property bool framed: true
    readonly property color tone: kind === "error" ? Theme.danger
                                : kind === "warning" ? Theme.warning
                                : kind === "success" ? Theme.success : Theme.accent

    implicitWidth: 320
    implicitHeight: label.implicitHeight + (framed ? 2 * Theme.s3 : 0)
    radius: Theme.radiusControl
    color: framed ? Theme.surface : "transparent"
    border.width: framed ? 1 : 0
    border.color: Theme.border

    Accessible.role: kind === "error" ? Accessible.AlertMessage : Accessible.StaticText
    Accessible.name: text

    Rectangle {
        visible: control.framed
        width: 3
        height: parent.height - 2
        x: 1
        y: 1
        color: control.tone
    }

    GIcon {
        id: icon
        x: control.framed ? Theme.s4 : 0
        y: control.framed ? Theme.s3 + 1 : 1
        size: control.framed ? Theme.iconSize : Theme.fsCaption + 2
        name: control.iconName !== "" ? control.iconName
            : control.kind === "error" ? "error"
            : control.kind === "warning" ? "warning"
            : control.kind === "success" ? "check" : "info"
        color: control.kind === "info" && !control.framed ? Theme.textMuted : control.tone
    }

    GText {
        id: label
        anchors.left: icon.right
        anchors.leftMargin: Theme.s2
        anchors.right: parent.right
        anchors.rightMargin: control.framed ? Theme.s4 : 0
        y: control.framed ? Theme.s3 : 0
        kind: control.framed ? "body" : "caption"
        color: control.framed ? Theme.text : (control.kind === "info" ? Theme.textMuted : control.tone)
        text: control.text
        Accessible.ignored: true
    }
}
