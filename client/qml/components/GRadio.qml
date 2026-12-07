import QtQuick
import QtQuick.Controls.Basic

// Radio button drawn as a card with a title, optional badge and a description.
RadioButton {
    id: control

    property string description: ""
    property string badge: ""

    implicitHeight: Math.max(Theme.controlHeight, body.implicitHeight + 2 * Theme.s3)
    leftPadding: Theme.s4
    rightPadding: Theme.s4
    topPadding: Theme.s3
    bottomPadding: Theme.s3
    focusPolicy: Qt.StrongFocus
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fsBody

    Accessible.name: text
    Accessible.description: description
    Accessible.onToggleAction: control.click()

    indicator: Rectangle {
        x: control.leftPadding
        y: control.topPadding + 2
        width: Math.round(Theme.base * 1.15)
        height: width
        radius: width / 2
        color: Theme.surface
        border.width: control.checked ? 2 : 1
        border.color: control.checked ? Theme.accent : Theme.borderStrong

        Rectangle {
            anchors.centerIn: parent
            width: parent.width * 0.45
            height: width
            radius: width / 2
            color: Theme.accent
            visible: control.checked
        }
    }

    contentItem: Column {
        id: body
        leftPadding: control.indicator.width + Theme.s3
        spacing: 2

        Row {
            spacing: Theme.s2

            GText {
                kind: "strong"
                text: control.text
                Accessible.ignored: true
            }

            GBadge {
                visible: control.badge !== ""
                text: control.badge
            }
        }

        GText {
            width: body.width - body.leftPadding
            kind: "caption"
            muted: true
            text: control.description
            visible: text !== ""
            Accessible.ignored: true
        }
    }

    background: Rectangle {
        radius: Theme.radiusControl
        color: Theme.surface
        border.width: control.checked ? 2 : 1
        border.color: control.checked ? Theme.accent : Theme.borderStrong

        GFocusRing {
            active: control.visualFocus
        }
    }
}
