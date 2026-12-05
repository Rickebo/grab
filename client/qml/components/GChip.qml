import QtQuick
import QtQuick.Controls.Basic

// Choice chip: one of an exclusive set (the caller sets `checked` and reacts to chosen()).
AbstractButton {
    id: control

    property string description: ""
    signal chosen()

    implicitHeight: Theme.controlHeight
    implicitWidth: row.implicitWidth + 2 * Theme.s3
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fsBody
    font.weight: checked ? Font.DemiBold : Font.Normal

    onClicked: chosen()
    Keys.onReturnPressed: control.click()
    Keys.onEnterPressed: control.click()

    Accessible.role: Accessible.RadioButton
    Accessible.name: text
    Accessible.description: description
    Accessible.checkable: true
    Accessible.checked: checked

    contentItem: Item {
        opacity: control.enabled ? 1 : 0.5

        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.s1

            GIcon {
                visible: control.checked
                anchors.verticalCenter: parent.verticalCenter
                name: "check"
                color: Theme.onAccent
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: control.text
                font: control.font
                color: control.checked ? Theme.onAccent : Theme.text
                Accessible.ignored: true
            }
        }
    }

    background: Rectangle {
        radius: height / 2
        color: control.checked ? Theme.accent : (control.hovered && control.enabled ? Theme.surfaceAlt : Theme.surface)
        border.width: 1
        border.color: control.checked ? Theme.accent : Theme.borderStrong
        opacity: control.enabled ? 1 : 0.5

        GFocusRing {
            active: control.visualFocus
            radius: control.height / 2
        }
    }
}
