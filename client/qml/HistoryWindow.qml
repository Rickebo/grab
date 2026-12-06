import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "components"

ApplicationWindow {
    id: root
    required property QtObject controller

    width: 720
    height: 520
    minimumWidth: 420
    minimumHeight: 320
    title: qsTr("grab — Uploads")
    color: Theme.bg

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s4
        spacing: Theme.s3

        RowLayout {
            Layout.fillWidth: true

            GText {
                Layout.fillWidth: true
                kind: "heading"
                text: qsTr("Uploads")
            }
            GButton {
                text: qsTr("Refresh")
                enabled: !root.controller.busy
                onActivated: root.controller.refresh()
            }
            GButton {
                text: qsTr("Settings")
                onActivated: root.controller.openSettings()
            }
        }

        GText {
            Layout.fillWidth: true
            visible: text !== ""
            text: root.controller.busy ? qsTr("Contacting server…") : root.controller.message
            Accessible.role: Accessible.AlertMessage
        }

        GText {
            Layout.fillWidth: true
            visible: !root.controller.busy && !root.controller.message && uploads.count === 0
            text: qsTr("No active shares yet.")
            muted: true
        }

        ListView {
            id: uploads
            objectName: "uploadsList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: root.controller.items
            spacing: Theme.s2
            ScrollBar.vertical: ScrollBar {}
            delegate: Rectangle {
                id: row
                required property var modelData
                width: ListView.view.width - Theme.s3
                height: contents.implicitHeight + 2 * Theme.s3
                color: Theme.surface
                border.color: Theme.border
                radius: Theme.radiusCard

                GridLayout {
                    id: contents
                    anchors.fill: parent
                    anchors.margins: Theme.s3
                    columns: width < Theme.base * 44 ? 1 : 2
                    columnSpacing: Theme.s3
                    rowSpacing: Theme.s2

                    ColumnLayout {
                        Layout.fillWidth: true
                        GText {
                            Layout.fillWidth: true
                            kind: "strong"
                            text: row.modelData.name
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            wrapMode: Text.WrapAnywhere
                        }
                        GText {
                            Layout.fillWidth: true
                            kind: "caption"
                            muted: true
                            text: qsTr("Expires %1").arg(row.modelData.expires)
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        Layout.maximumWidth: contents.columns === 1 ? Infinity : implicitWidth
                        spacing: Theme.s2

                        GButton {
                            text: qsTr("Open")
                            onActivated: Qt.openUrlExternally(row.modelData.url)
                        }
                        GButton {
                            text: qsTr("Copy link")
                            onActivated: root.controller.copy(row.modelData.url)
                        }
                        GButton {
                            objectName: "deleteShareButton"
                            text: qsTr("Delete")
                            enabled: !root.controller.busy
                            onActivated: {
                                confirmDelete.entry = row.modelData;
                                confirmDelete.open();
                            }
                        }
                    }
                }
            }
        }

        GButton {
            Layout.alignment: Qt.AlignHCenter
            visible: root.controller.more
            enabled: !root.controller.busy
            text: qsTr("Load older shares")
            onActivated: root.controller.loadMore()
        }
    }

    Dialog {
        id: confirmDelete
        objectName: "confirmDelete"
        property var entry
        anchors.centerIn: parent
        width: Math.min(root.width - 2 * Theme.s4, 420)
        modal: true
        title: qsTr("Delete share?")
        standardButtons: Dialog.Yes | Dialog.Cancel
        contentItem: GText {
            text: confirmDelete.entry ? qsTr("Delete “%1” and revoke its public link?").arg(confirmDelete.entry.name) : ""
            wrapMode: Text.WrapAnywhere
        }
        onAccepted: root.controller.remove(entry.id)
    }
}
