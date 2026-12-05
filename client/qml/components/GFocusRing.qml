import QtQuick

// Focus ring: 2 px in the focus color with a 2 px gap (3 px in high contrast). Place it inside
// the control it decorates. The snip variant (onImage) is white with a black outer stroke so
// that it holds over any screenshot.
Item {
    id: ring

    property bool active: false
    property real radius: Theme.radiusControl
    property bool onImage: false
    readonly property int gap: 2

    anchors.fill: parent
    anchors.margins: -(gap + Theme.focusWidth)
    visible: active
    Accessible.ignored: true

    Rectangle {
        anchors.fill: parent
        anchors.margins: -2
        visible: ring.onImage
        color: "transparent"
        radius: ring.radius + ring.gap + Theme.focusWidth + 2
        border.width: 2
        border.color: "#000000"
    }

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        radius: ring.radius + ring.gap + Theme.focusWidth
        border.width: Theme.focusWidth
        border.color: ring.onImage ? "#FFFFFF" : Theme.focusColor
    }
}
