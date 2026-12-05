pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic

// Editable integer spin box. textFromValue / valueFromText are supplied by the caller.
SpinBox {
    id: control

    property string label: ""
    property string help: ""

    implicitHeight: Theme.controlHeight
    implicitWidth: Math.round(Theme.base * 14)
    editable: true
    leftPadding: Theme.s3
    rightPadding: 2 * Theme.controlHeight
    topPadding: 0
    bottomPadding: 0
    font.family: Theme.monoFamily
    font.pixelSize: Theme.fsMono
    validator: RegularExpressionValidator { regularExpression: /[0-9A-Za-z ()]{0,40}/ }

    Accessible.name: label
    Accessible.description: help

    contentItem: TextInput {
        // Not displayText: that only refreshes when the value changes, and the text here also
        // depends on what textFromValue reads (the server default).
        text: control.textFromValue(control.value, control.locale)
        font: control.font
        color: Theme.text
        selectionColor: Theme.accent
        selectedTextColor: Theme.onAccent
        verticalAlignment: TextInput.AlignVCenter
        readOnly: !control.editable
        validator: control.validator
        inputMethodHints: Qt.ImhDigitsOnly
        selectByMouse: true
        clip: true
        Accessible.ignored: true
        onActiveFocusChanged: if (activeFocus) selectAll()
    }

    up.indicator: Rectangle {
        x: control.width - width
        width: Theme.controlHeight
        height: control.height
        radius: Theme.radiusControl
        color: control.up.pressed || control.up.hovered ? Theme.surfaceAlt : Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
        opacity: control.value < control.to ? 1 : 0.5

        Text {
            anchors.centerIn: parent
            text: "+"
            color: Theme.text
            font.pixelSize: Theme.fsTitle
            Accessible.ignored: true
        }
    }

    down.indicator: Rectangle {
        x: control.width - 2 * width + 1
        width: Theme.controlHeight
        height: control.height
        color: control.down.pressed || control.down.hovered ? Theme.surfaceAlt : Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
        opacity: control.value > control.from ? 1 : 0.5

        Text {
            anchors.centerIn: parent
            text: "−"
            color: Theme.text
            font.pixelSize: Theme.fsTitle
            Accessible.ignored: true
        }
    }

    background: Rectangle {
        radius: Theme.radiusControl
        color: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong

        GFocusRing {
            active: control.activeFocus
        }
    }
}
