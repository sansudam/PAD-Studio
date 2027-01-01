import QtQuick
import Drift

// Zoom out, slider, numeric readout, zoom in, and fit.
Row {
    id: zoomControl

    property var host

    spacing: 4

    TimelineToolbarToolButton {
        neonColor: "#38BDF8"
        glyph: Theme.icons.zoomOut
        tooltip: qsTr("Zoom out")
        onClicked: zoomControl.host.panel.setZoom(zoomControl.host.panel.zoom / 1.5)
    }
    TimelineToolbarZoomSlider {
        panel: zoomControl.host.panel
    }
    TimelineToolbarZoomReadout {
        panel: zoomControl.host.panel
    }
    TimelineToolbarToolButton {
        neonColor: "#60A5FA"
        glyph: Theme.icons.zoomIn
        tooltip: qsTr("Zoom in")
        onClicked: zoomControl.host.panel.setZoom(zoomControl.host.panel.zoom * 1.5)
    }
    TimelineToolbarToolButton {
        neonColor: "#22D3EE"
        glyph: Theme.icons.zoomFit
        tooltip: qsTr("Fit timeline in view")
        onClicked: zoomControl.host.panel.fitZoom()
    }
}
