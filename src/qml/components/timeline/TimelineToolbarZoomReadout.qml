import QtQuick
import Drift

// Numeric zoom level inside a separated neon cyan pill; click to return to 1×.
Rectangle {
    id: readout

    property var panel
    readonly property color neonColor: "#22D3EE"

    anchors.verticalCenter: parent.verticalCenter
    width: 48
    height: 26
    radius: Theme.radiusSm
    color: zoomLabelMouse.containsMouse ? Qt.lighter(Theme.panelAccent, 1.25)
                                        : Theme.panelAccent
    border.width: 1
    border.color: zoomLabelMouse.containsMouse ? Qt.lighter(Theme.panelBorder, 1.65)
                                               : Qt.lighter(Theme.panelBorder, 1.25)

    Text {
        anchors.centerIn: parent
        text: readout.panel.zoom.toFixed(2) + "×"
        color: Qt.lighter(readout.neonColor, 1.25)
        font.family: Theme.monoFontFamily
        font.pixelSize: Theme.fontSizeTick
        font.weight: Font.Medium
        horizontalAlignment: Text.AlignHCenter
    }

    ThemedToolTip {
        text: qsTr("Zoom level — click to reset to 1×. Ctrl+wheel over the timeline also zooms.")
        visible: zoomLabelMouse.containsMouse
    }

    MouseArea {
        id: zoomLabelMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: readout.panel.setZoom(1.0)
    }
}
