import QtQuick
import QtQuick.Layouts
import Drift

// The strip under the preview that is always there: timecode, transport and fullscreen. Everything
// else lives in the preview's OSD. A RowLayout keeps Play centred while the side groups compress
// instead of colliding at narrow widths.
Item {
    id: bar

    property int projectFps: 30
    property real currentSeconds: 0
    property real durationSeconds: 0
    property bool fullscreen: false
    // Formats seconds as the panel's timecode.
    property var formatTimecode: function (seconds) { return "" }
    signal fullscreenRequested()

    readonly property real rowHeight: fullscreen ? Math.min(34, Theme.iconButtonSize) : 28
    readonly property real pad: fullscreen ? 4 : 2
    readonly property real wideMargin: Theme.spacingSm
    readonly property real compactMargin: 4
    readonly property real marginX: twoRow ? compactMargin : wideMargin
    readonly property real minTransportBtn: 22
    readonly property real fullTransportWidth: rowHeight * 8 + 2 * 7
    readonly property real singleRowMinNeeded: timecodeItem.implicitWidth + (minTransportBtn * 8 + 7)
                                               + tailRow.implicitWidth + compactMargin * 2 + 16
    // Keep everything on ONE compact horizontal row unless the panel is genuinely ultra-narrow.
    readonly property bool twoRow: width < Math.max(320, singleRowMinNeeded)
    readonly property real availTransportW: twoRow
                                            ? Math.max(120, width - marginX * 2)
                                            : Math.max(120, width - timecodeItem.implicitWidth - tailRow.implicitWidth - marginX * 2 - 16)
    readonly property real transportSpacing: availTransportW < fullTransportWidth ? 1 : 2
    readonly property real transportBtnSize: availTransportW < fullTransportWidth
                                             ? Math.max(minTransportBtn, Math.min(rowHeight, Math.floor((availTransportW - transportSpacing * 7) / 8)))
                                             : rowHeight

    implicitHeight: twoRow ? (rowHeight * 2 + pad * 2 + 2) : (rowHeight + pad * 2)

    ThemeSlot {
        anchors.fill: parent
        z: -1
        slot: "PreviewTransportBarBackground"
        control: bar
        fallback: Component {
            Rectangle {
                anchors.fill: parent
                color: Theme.c.previewTransportBar.background
            }
        }
    }

    PreviewTransportTimecode {
        id: timecodeItem
        anchors.left: parent.left
        anchors.leftMargin: bar.marginX
        y: bar.twoRow ? bar.pad + (bar.rowHeight - height) / 2
                      : (bar.height - height) / 2
        projectFps: bar.projectFps
        currentSeconds: bar.currentSeconds
        durationSeconds: bar.durationSeconds
        formatTimecode: bar.formatTimecode
    }

    Row {
        id: tailRow
        anchors.right: parent.right
        anchors.rightMargin: bar.marginX
        y: bar.twoRow ? bar.pad + (bar.rowHeight - height) / 2
                      : (bar.height - height) / 2
        spacing: bar.twoRow ? 2 : 2

        IconButton {
            id: overlayToggleButton
            anchors.verticalCenter: parent.verticalCenter
            buttonSize: bar.rowHeight
            glyph: EditorState.preview.transformOverlayVisible ? Theme.icons.eye : Theme.icons.eyeOff
            variant: "text"
            tooltip: EditorState.preview.transformOverlayVisible
                     ? qsTr("Hide transform overlay")
                     : qsTr("Show transform overlay")
            active: EditorState.preview.transformOverlayVisible
            onClicked: EditorState.preview.transformOverlayVisible = !EditorState.preview.transformOverlayVisible
        }

        PreviewTransportFullscreenButton {
            anchors.verticalCenter: parent.verticalCenter
            buttonSize: bar.rowHeight
            fullscreen: bar.fullscreen
            onFullscreenRequested: bar.fullscreenRequested()
        }
    }

    Row {
        id: transportRow
        x: {
            if (bar.twoRow)
                return Math.round((bar.width - width) / 2)
            const leftEdge = timecodeItem.x + timecodeItem.width + 6
            const rightEdge = tailRow.x - 6 - width
            const ideal = Math.round((bar.width - width) / 2)
            return Math.max(leftEdge, Math.min(ideal, rightEdge))
        }
        y: bar.twoRow ? bar.pad + bar.rowHeight + 2 + (bar.rowHeight - height) / 2
                      : (bar.height - height) / 2
        spacing: bar.transportSpacing

        PreviewTransportGoToStartButton {
            buttonSize: bar.transportBtnSize
            shortcutTip: qsTr("Go to start")
            shortcutActionId: "goToStart"
        }
        PreviewTransportRewindButton {
            buttonSize: bar.transportBtnSize
        }
        PreviewTransportStepBackButton {
            buttonSize: bar.transportBtnSize
            shortcutTip: qsTr("Previous frame")
            shortcutActionId: "stepBack"
        }
        PreviewTransportPlayButton {
            buttonSize: bar.transportBtnSize
        }
        PreviewTransportStepForwardButton {
            buttonSize: bar.transportBtnSize
            shortcutTip: qsTr("Next frame")
            shortcutActionId: "stepForward"
        }
        PreviewTransportLoopButton {
            buttonSize: bar.transportBtnSize
        }
        PreviewTransportFastForwardButton {
            buttonSize: bar.transportBtnSize
        }
        PreviewTransportGoToEndButton {
            buttonSize: bar.transportBtnSize
            shortcutTip: qsTr("Go to end")
            shortcutActionId: "goToEnd"
        }
    }
}
