import QtQuick
import Drift

// Full-height ghost lane where a drop would insert a new track, with the clip that would land in it.
Item {
    id: newTrackIndicator

    property var panel
    // Not also gated on the drag being active: dropCreatesNewTrack
    // is only ever set during one, and is cleared on exit, drop
    // and abandon — an extra condition here is one more way for
    // the ghost to silently not appear.
    visible: panel.dropCreatesNewTrack
    readonly property real laneHeight: panel.dropGhostSpacerHeight > 0 ? Math.min(34, panel.dropGhostSpacerHeight) : 28
    readonly property real boundaryY: Theme.timelineRulerHeight + Theme.timelineBookmarkRowHeight
                                      + panel.rawTrackBoundaryY(panel.dropNewTrackIndex)
    x: 0
    // When inserting above the Main Track (index 0), anchor the ghost lane's bottom edge flush
    // against the Main Track's top edge so the Main Track stays pinned at its exact screen Y.
    y: panel.dropNewTrackIndex === 0
       ? Math.max(0, boundaryY - laneHeight)
       : boundaryY - laneHeight / 2
    width: parent.width
    height: laneHeight
    z: 240

    TimelineNewTrackGhostLane { }

    TimelineNewTrackGhostClip {
        panel: newTrackIndicator.panel
    }

    Text {
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        text: qsTr("New Layer – Drop Here")
        color: Qt.lighter("#F5B942", 1.25)
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeXs
        font.weight: Font.DemiBold
    }
}
