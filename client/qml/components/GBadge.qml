import QtQuick

// Small outlined pill: "Coming later", "Live", "Default".
Rectangle {
    id: control

    property string text: ""
    property color tone: Theme.textMuted
    property color outline: Theme.borderStrong

    implicitWidth: label.implicitWidth + 2 * Theme.s2
    implicitHeight: label.implicitHeight + 4
    radius: height / 2
    color: "transparent"
    border.width: 1
    border.color: outline

    Accessible.role: Accessible.StaticText
    Accessible.name: text

    Text {
        id: label
        anchors.centerIn: parent
        text: control.text
        color: control.tone
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fsCaption
        Accessible.ignored: true
    }
}
