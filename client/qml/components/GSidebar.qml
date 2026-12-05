pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic

// Vertical page list. One tab stop; Up/Down (Home/End) change the page.
// model: [{ title, icon, dirty }]
Control {
    id: control

    property var model: []
    property int currentIndex: 0
    signal picked(int index)

    function step(delta: int) {
        var n = model.length;
        if (n > 0)
            picked((currentIndex + delta + n) % n);
    }

    implicitWidth: Math.round(Theme.base * 13)
    padding: Theme.s2
    topPadding: Theme.s3
    focusPolicy: Qt.StrongFocus

    Keys.onUpPressed: step(-1)
    Keys.onDownPressed: step(1)
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Home) {
            control.picked(0);
            event.accepted = true;
        } else if (event.key === Qt.Key_End) {
            control.picked(control.model.length - 1);
            event.accepted = true;
        }
    }

    Accessible.role: Accessible.PageTabList
    Accessible.name: qsTr("Settings pages")

    contentItem: Column {
        spacing: 2

        Repeater {
            model: control.model

            delegate: Rectangle {
                id: item

                required property int index
                required property var modelData
                readonly property bool current: index === control.currentIndex

                objectName: "sidebarItem" + index
                width: parent.width
                height: Math.max(Theme.controlHeight, title.implicitHeight + Theme.s3)
                radius: Theme.radiusControl
                color: current ? Theme.surface : (hover.hovered ? Theme.surfaceAlt : "transparent")
                border.width: current ? 1 : 0
                border.color: Theme.border

                Accessible.role: Accessible.PageTab
                Accessible.name: item.modelData.dirty ? qsTr("%1, unsaved changes").arg(item.modelData.title) : item.modelData.title
                Accessible.selected: current
                Accessible.focusable: true
                Accessible.onPressAction: control.picked(index)

                Rectangle {
                    visible: item.current
                    width: 3
                    height: parent.height - 8
                    y: 4
                    radius: 1.5
                    color: Theme.accent
                }

                GIcon {
                    id: glyph
                    x: Theme.s3
                    anchors.verticalCenter: parent.verticalCenter
                    name: item.modelData.icon
                }

                GText {
                    id: title
                    anchors.left: glyph.right
                    anchors.leftMargin: Theme.s2
                    anchors.right: dot.left
                    anchors.rightMargin: Theme.s1
                    anchors.verticalCenter: parent.verticalCenter
                    kind: item.current ? "strong" : "body"
                    text: item.modelData.title
                    Accessible.ignored: true
                }

                Rectangle {
                    id: dot
                    objectName: "sidebarDot" + item.index
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.s3
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8
                    height: 8
                    radius: 4
                    color: Theme.accent
                    visible: item.modelData.dirty === true
                }

                HoverHandler {
                    id: hover
                }

                TapHandler {
                    onTapped: {
                        control.forceActiveFocus(Qt.MouseFocusReason);
                        control.picked(item.index);
                    }
                }

                GFocusRing {
                    active: item.current && control.visualFocus
                    anchors.margins: -1
                }
            }
        }
    }

    background: Item {}
}
