import QtQuick
import QtQuick.Shapes

// grab's own icon set, drawn on a 16 px grid with 1.5 px round strokes. Decorative: the
// meaning is always carried by adjacent text.
Item {
    id: control

    property string name: ""
    property color color: Theme.text
    property real size: Theme.iconSize

    readonly property string circle: "M1.8 8a6.2 6.2 0 1 0 12.4 0a6.2 6.2 0 1 0 -12.4 0 "
    readonly property string eyeOutline: "M1.5 8S4 3.5 8 3.5 14.5 8 14.5 8 12 12.5 8 12.5 1.5 8 1.5 8z "
    readonly property var paths: ({
        "check": "M3 8.5l3.2 3.2L13 4.8",
        "warning": "M8 2.2l6.3 11.3H1.7z M8 6.5v3.2 M8 11.6v.4",
        "error": control.circle + "M5.7 5.7l4.6 4.6 M10.3 5.7l-4.6 4.6",
        "info": control.circle + "M8 7.2v4 M8 4.6v.4",
        "copy": "M7 5.5h5A1.5 1.5 0 0 1 13.5 7v5A1.5 1.5 0 0 1 12 13.5H7A1.5 1.5 0 0 1 5.5 12V7A1.5 1.5 0 0 1 7 5.5z "
                + "M10.5 3.9A1.5 1.5 0 0 0 9 2.5H4A1.5 1.5 0 0 0 2.5 4v5A1.5 1.5 0 0 0 3.9 10.5",
        "open": "M9 2.5h4.5V7 M13.2 2.8L7.5 8.5 M11.5 9.5v3a1 1 0 0 1-1 1h-7a1 1 0 0 1-1-1v-7a1 1 0 0 1 1-1h3",
        "settings": "M2 4.5h7 M12.5 4.5H14 M2 11.5h1.5 M7 11.5h7 M8.9 4.5a1.8 1.8 0 1 0 3.6 0a1.8 1.8 0 1 0 -3.6 0 "
                    + "M3.5 11.5a1.8 1.8 0 1 0 3.6 0a1.8 1.8 0 1 0 -3.6 0",
        "close": "M3.5 3.5l9 9 M12.5 3.5l-9 9",
        "retry": "M13 8a5 5 0 1 1-1.6-3.7 M13.2 2.2v3h-3",
        "folder": "M1.8 12.5v-9h4.4l1.5 1.8h6.5v7.2z",
        "archive": "M1.8 2.5h12.4v3.2H1.8z M2.8 5.7v7.8h10.4V5.7 M6.3 8.4h3.4",
        "eye": control.eyeOutline + "M6 8a2 2 0 1 0 4 0a2 2 0 1 0 -4 0",
        "eye-off": control.eyeOutline + "M2.5 13.5l11-11",
        "region": "M2 5V2.5h2.5 M11.5 2.5H14V5 M14 11v2.5h-2.5 M4.5 13.5H2V11 M7 2.5h2 M7 13.5h2 M2 7v2 M14 7v2",
        "monitor": "M1.8 2.5h12.4V11H1.8z M5.5 13.8h5 M8 11v2.8",
        "window": "M1.8 2.5h12.4v11H1.8z M1.8 5.8h12.4",
        "link": "M6.8 9.2a3 3 0 0 0 4.2 0l2-2a3 3 0 0 0-4.2-4.2l-.8.8 M9.2 6.8a3 3 0 0 0-4.2 0l-2 2a3 3 0 0 0 4.2 4.2l.8-.8",
        "clock": control.circle + "M8 4.5V8l2.4 1.6",
        "lock": "M3 7h10v6.8H3z M5.2 7V5a2.8 2.8 0 0 1 5.6 0v2",
        "upload": "M8 10.5V2.5 M4.8 5.5L8 2.3l3.2 3.2 M2.5 10.5v2a1 1 0 0 0 1 1h9a1 1 0 0 0 1-1v-2",
        "size": "M2.5 13.5v-11 M2.5 13.5h11 M5.5 10.5l6-6 M8.5 4.5h3v3",
        "keyboard": "M1.5 4h13v8.5h-13z M4 6.8h.5 M6.5 6.8H7 M9 6.8h.5 M11.5 6.8h.5 M5 9.8h6"
    })

    implicitWidth: size
    implicitHeight: size
    Accessible.ignored: true

    Shape {
        width: 16
        height: 16
        scale: control.size / 16
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        visible: control.name !== ""

        ShapePath {
            strokeColor: control.color
            strokeWidth: 1.5
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathSvg {
                path: control.paths[control.name] !== undefined ? control.paths[control.name] : ""
            }
        }
    }
}
