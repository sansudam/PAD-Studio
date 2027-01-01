import QtQuick
import Drift

// Body of the ghost lane a drop would insert.
Rectangle {
    anchors.fill: parent
    radius: Theme.radiusSm
    color: Qt.lighter(Theme.panelAccent, 1.15)
    border.width: 1.5
    border.color: "#F5B942"
}
