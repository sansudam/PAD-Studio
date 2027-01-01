import QtQuick
import Drift

// Playhead and duration readout on the toolbar, styled as a separated neon gold pill.
Rectangle {
    id: box
    property var panel

    readonly property color neonColor: "#F5B942"

    anchors.verticalCenter: parent.verticalCenter
    width: tcText.implicitWidth + 14
    height: 26
    radius: Theme.radiusSm
    color: Theme.panelAccent
    border.width: 1
    border.color: Qt.lighter(Theme.panelBorder, 1.25)

    Text {
        id: tcText
        anchors.centerIn: parent
        text: box.panel.formatTime(EditorState.playheadSeconds) + " / " + box.panel.formatTime(EditorState.durationSeconds)
        color: Qt.lighter(box.neonColor, 1.25)
        font.family: Theme.monoFontFamily
        font.pixelSize: Theme.fontSizeXs
        font.weight: Font.Medium
    }
}
