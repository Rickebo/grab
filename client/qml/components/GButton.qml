pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic

// Push button. Connect to activated(), not clicked(): a soft-disabled button stays focusable
// so that its reason can be read, and emits refused(reason) instead.
Button {
    id: control

    property string variant: "default"      // default | primary | ghost
    property string iconName: ""
    property string keyHint: ""             // e.g. "Enter", drawn as a key cap
    property bool softDisabled: false
    property string disabledReason: ""
    property string description: ""
    property string tip: ""                 // tooltip, required for icon-only buttons
    property bool busy: false
    property bool selected: false           // segment buttons
    property bool onImage: false            // snip overlay palette
    property bool showKeyHint: true         // toolbars hide key caps when space is short
    property bool iconOnly: false           // hide the label (needs iconName); the name stays for assistive technology

    readonly property bool labelShown: text !== "" && !(iconOnly && iconName !== "")

    signal activated()
    signal refused(string reason)

    readonly property bool dimmed: softDisabled || !enabled
    readonly property color fg: onImage ? ((variant === "primary" && !dimmed) || selected ? "#000000" : Theme.snipText)
                                        : (variant === "primary" && !dimmed ? Theme.onAccent : Theme.text)
    readonly property color fill: {
        if (onImage) {
            if (selected || (variant === "primary" && !dimmed))
                return control.down ? "#DADADA" : (control.hovered ? "#EDEDED" : "#FFFFFF");
            if (variant === "ghost")
                return control.hovered && !dimmed ? Qt.rgba(1, 1, 1, 0.16) : "transparent";
            return Qt.rgba(1, 1, 1, control.hovered && !dimmed ? 0.22 : 0.10);
        }
        if (variant === "primary" && !dimmed)
            return control.down ? Qt.darker(Theme.accent, 1.15) : (control.hovered ? Qt.lighter(Theme.accent, 1.08) : Theme.accent);
        if (variant === "ghost")
            return control.hovered && !dimmed ? Theme.surfaceAlt : "transparent";
        return control.hovered && !dimmed ? Theme.surfaceAlt : Theme.surface;
    }

    implicitHeight: iconOnly ? 36 : Theme.controlHeight
    implicitWidth: Math.max(implicitHeight, implicitContentWidth + leftPadding + rightPadding)
    leftPadding: labelShown ? Theme.s3 : 0
    rightPadding: labelShown ? Theme.s3 : 0
    topPadding: 0
    bottomPadding: 0
    focusPolicy: Qt.StrongFocus
    hoverEnabled: true
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fsBody
    font.weight: Font.DemiBold

    onClicked: softDisabled ? refused(disabledReason) : activated()
    Keys.onReturnPressed: (event) => { if (!event.isAutoRepeat) control.click(); }
    Keys.onEnterPressed: (event) => { if (!event.isAutoRepeat) control.click(); }

    Accessible.name: text !== "" ? text : tip
    Accessible.description: softDisabled && disabledReason !== "" ? disabledReason : description

    ToolTip.visible: ToolTip.text !== "" && hovered
    ToolTip.delay: 600
    ToolTip.text: tip !== "" ? tip : (labelShown ? "" : text)

    contentItem: Item {
        implicitWidth: row.implicitWidth
        implicitHeight: row.implicitHeight
        opacity: control.dimmed ? 0.6 : 1

        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.s2

            Rectangle {
                visible: control.busy
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round(Theme.base * 0.9)
                height: width
                radius: width / 2
                color: "transparent"
                border.width: 2
                border.color: control.fg
                opacity: 0.8

                Rectangle {
                    width: parent.width / 2
                    height: parent.height / 2
                    color: control.variant === "primary" && !control.dimmed ? Theme.accent : Theme.surface
                    visible: !Theme.reducedMotion
                }

                RotationAnimator on rotation {
                    running: control.busy && control.visible && !Theme.reducedMotion
                    from: 0
                    to: 360
                    duration: 800
                    loops: Animation.Infinite
                }
            }

            GIcon {
                visible: control.iconName !== "" && !control.busy
                anchors.verticalCenter: parent.verticalCenter
                name: control.iconName
                color: control.fg
                size: control.iconOnly ? 18 : Theme.iconSize
            }

            Text {
                visible: control.labelShown
                anchors.verticalCenter: parent.verticalCenter
                text: control.text
                font: control.font
                color: control.fg
                Accessible.ignored: true
            }

            Rectangle {
                visible: control.keyHint !== "" && control.showKeyHint && control.labelShown
                anchors.verticalCenter: parent.verticalCenter
                width: hint.implicitWidth + Theme.s2
                height: hint.implicitHeight + 2
                radius: 4
                color: "transparent"
                border.width: 1
                // Only the outline is softened; the key name keeps the full text contrast.
                border.color: Qt.rgba(control.fg.r, control.fg.g, control.fg.b, 0.6)

                Text {
                    id: hint
                    anchors.centerIn: parent
                    text: control.keyHint
                    color: control.fg
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.fsCaption
                    Accessible.ignored: true
                }
            }
        }
    }

    background: Rectangle {
        radius: Theme.radiusControl
        color: control.fill
        border.width: control.variant === "ghost" || (control.onImage && control.selected) ? 0 : 1
        border.color: control.onImage ? Qt.rgba(1, 1, 1, 0.55)
                                      : (control.variant === "primary" && !control.dimmed ? Theme.accent : Theme.borderStrong)
        opacity: control.dimmed ? 0.6 : 1

        Behavior on color {
            ColorAnimation { duration: Theme.tFast }
        }

        GFocusRing {
            active: control.visualFocus
            onImage: control.onImage
        }
    }
}
