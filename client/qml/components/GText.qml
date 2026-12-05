import QtQuick

// Text with the theme's type scale. kind: caption | body | strong | title | heading | mono.
Text {
    id: control

    property string kind: "body"
    property bool muted: false

    color: muted ? Theme.textMuted : Theme.text
    font.family: kind === "mono" ? Theme.monoFamily : Theme.fontFamily
    font.pixelSize: kind === "caption" ? Theme.fsCaption
                  : kind === "title" ? Theme.fsTitle
                  : kind === "heading" ? Theme.fsHeading
                  : kind === "mono" ? Theme.fsMono : Theme.fsBody
    font.weight: kind === "strong" || kind === "title" || kind === "heading" ? Font.DemiBold : Font.Normal
    wrapMode: Text.Wrap
    textFormat: Text.PlainText
    lineHeight: kind === "heading" ? 1.1 : 1.15

    Accessible.role: kind === "title" || kind === "heading" ? Accessible.Heading : Accessible.StaticText
    Accessible.name: text
}
