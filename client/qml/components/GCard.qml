import QtQuick
import QtQuick.Layouts

// Bordered surface with padded column content.
Rectangle {
    id: control

    default property alias content: column.data
    property int padding: Theme.s4
    property color outline: Theme.border
    property alias spacing: column.spacing

    implicitWidth: column.implicitWidth + 2 * padding
    implicitHeight: column.implicitHeight + 2 * padding
    radius: Theme.radiusCard
    color: Theme.surface
    border.width: 1
    border.color: outline

    ColumnLayout {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: control.padding
        spacing: Theme.s2
    }
}
