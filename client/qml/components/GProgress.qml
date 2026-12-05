import QtQuick

// Progress bar. value 0..1 is determinate; a negative value is indeterminate (a moving
// segment, or a static full-width bar with reduced motion).
Item {
    id: control

    property real value: -1
    property string label: ""
    property color trackColor: Qt.rgba(1, 1, 1, 0.25)
    property color barColor: "#FFFFFF"
    readonly property bool indeterminate: value < 0

    implicitWidth: 240
    implicitHeight: 6

    Accessible.role: Accessible.ProgressBar
    Accessible.name: label

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: control.trackColor
        clip: true

        Rectangle {
            id: bar
            height: parent.height
            radius: height / 2
            color: control.barColor
            opacity: control.indeterminate && Theme.reducedMotion ? 0.45 : 1
            width: control.indeterminate ? (Theme.reducedMotion ? parent.width : parent.width * 0.35)
                                         : parent.width * Math.max(0, Math.min(1, control.value))

            SequentialAnimation on x {
                running: control.indeterminate && control.visible && !Theme.reducedMotion
                loops: Animation.Infinite
                onRunningChanged: if (!running) bar.x = 0

                NumberAnimation { from: 0; to: control.width * 0.65; duration: 1200; easing.type: Easing.InOutQuad }
                NumberAnimation { from: control.width * 0.65; to: 0; duration: 1200; easing.type: Easing.InOutQuad }
            }
        }
    }
}
