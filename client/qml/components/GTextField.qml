import QtQuick
import QtQuick.Controls.Basic

// Single-line field. `label` is the accessible name (the visible label is a separate GText);
// `help` and the current `message` form the accessible description. Never put a secret in them.
TextField {
    id: control

    property string label: ""
    property string help: ""
    property string message: ""
    property bool invalid: false
    property bool mono: true

    implicitHeight: Theme.controlHeight
    leftPadding: Theme.s3
    rightPadding: Theme.s3
    topPadding: 0
    bottomPadding: 0
    verticalAlignment: TextInput.AlignVCenter
    selectByMouse: true
    color: Theme.text
    selectionColor: Theme.accent
    selectedTextColor: Theme.onAccent
    placeholderTextColor: Theme.textMuted
    font.family: mono ? Theme.monoFamily : Theme.fontFamily
    font.pixelSize: mono ? Theme.fsMono : Theme.fsBody

    Accessible.name: label
    Accessible.description: message !== "" ? (help !== "" ? help + " " + message : message) : help

    background: Rectangle {
        radius: Theme.radiusControl
        color: control.readOnly ? Theme.surfaceAlt : Theme.surface
        border.width: 1
        border.color: control.invalid ? Theme.danger : Theme.borderStrong

        GFocusRing {
            active: control.activeFocus   // text inputs always show the ring when focused
        }
    }
}
