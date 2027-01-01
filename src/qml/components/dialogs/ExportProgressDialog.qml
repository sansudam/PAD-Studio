import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Drift

// Shows live progress for a background export with Pause/Resume, Cancel,
// and a completion summary showing file location and video specifications.
ThemedDialog {
    id: root

    property url exportedFile: EditorState.lastLocalExport
    readonly property var summary: EditorState.lastExportSummary || ({})

    function formatBytes(bytes) {
        if (!bytes || bytes <= 0)
            return ""
        if (bytes < 1e6)
            return qsTr("%1 KB").arg(Math.max(1, Math.round(bytes / 1e3)))
        if (bytes < 1e9) {
            const mb = bytes / 1e6
            return qsTr("%1 MB").arg(mb < 10 ? mb.toFixed(1) : Math.round(mb))
        }
        return qsTr("%1 GB").arg((bytes / 1e9).toFixed(2))
    }

    function formatDuration(sec) {
        if (!sec || sec <= 0)
            return ""
        const total = Math.round(sec)
        const m = Math.floor(total / 60)
        const s = total % 60
        return String(m).padStart(2, "0") + ":" + String(s).padStart(2, "0")
    }

    title: !EditorState.exportInProgress ? qsTr("Export")
           : EditorState.exportPaused ? qsTr("Export paused")
           : EditorState.exportAudioOnly ? qsTr("Exporting audio") : qsTr("Exporting video")
    preferredWidth: Theme.dialogWidthMd
    showAccept: EditorState.exportInProgress
    acceptText: qsTr("Cancel export")
    acceptVariant: "destructive"
    acceptOnReturn: false
    rejectText: qsTr("Close")
    rejectVariant: "secondary"

    function openDialog() {
        open()
    }

    onAccepted: {
        if (EditorState.exportInProgress)
            EditorState.cancelExport()
    }

    contentItem: Column {
        spacing: Theme.spacingLg
        width: parent ? parent.width : 360

        LabelledProgressRing {
            width: parent.width
            value: EditorState.exportProgress
            indeterminate: EditorState.exportInProgress && EditorState.exportProgress <= 0 && !EditorState.exportPaused
        }

        ThemedLabel {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            size: "sm"
            wrapMode: Text.WordWrap
            text: !EditorState.exportInProgress
                  ? (root.summary.name ? qsTr("Export finished successfully.") : qsTr("Export stopped."))
                  : EditorState.exportPaused
                  ? qsTr("Paused — tap Resume to continue or Cancel to stop.")
                  : EditorState.exportAudioOnly
                  ? qsTr("Rendering your audio. Close to keep editing, or Pause/Cancel.")
                  : qsTr("Rendering your video. Close to keep editing, or Pause/Cancel.")
        }

        // Pause / Resume control while exporting.
        ThemedButton {
            width: parent.width
            visible: EditorState.exportInProgress
            variant: EditorState.exportPaused ? "primary" : "secondary"
            glyph: EditorState.exportPaused ? Theme.icons.play : Theme.icons.pause
            text: EditorState.exportPaused ? qsTr("Resume export") : qsTr("Pause export")
            onClicked: EditorState.togglePauseExport()
        }

        // Completion summary with file location and encoded video details.
        Rectangle {
            width: parent.width
            visible: !EditorState.exportInProgress && !!root.summary.name
            radius: Theme.radiusMd
            color: Theme.panelSecondaryBg
            border.width: 1
            border.color: Theme.panelBorder
            implicitHeight: summaryCol.implicitHeight + Theme.spacingMd * 2

            Column {
                id: summaryCol
                anchors.fill: parent
                anchors.margins: Theme.spacingMd
                spacing: Theme.spacingXs

                ThemedLabel {
                    width: parent.width
                    size: "sm"
                    text: root.summary.name || ""
                    elide: Text.ElideMiddle
                }

                ThemedLabel {
                    width: parent.width
                    size: "xs"
                    tone: "muted"
                    wrapMode: Text.WrapAnywhere
                    text: root.summary.location || ""
                }

                RowLayout {
                    width: parent.width
                    spacing: Theme.spacingMd

                    ThemedLabel {
                        size: "xs"
                        tone: "muted"
                        text: {
                            var parts = []
                            if (root.summary.resolution) parts.push(root.summary.resolution)
                            if (root.summary.fps) parts.push(root.summary.fps)
                            if (root.summary.codec) parts.push(root.summary.codec)
                            if (root.summary.colorMode) parts.push(root.summary.colorMode)
                            return parts.join(" · ")
                        }
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }

                    ThemedLabel {
                        size: "xs"
                        tone: "default"
                        text: {
                            var meta = []
                            if (root.summary.durationSeconds > 0) meta.push(root.formatDuration(root.summary.durationSeconds))
                            if (root.summary.sizeBytes > 0) meta.push(root.formatBytes(root.summary.sizeBytes))
                            return meta.join(" · ")
                        }
                    }
                }
            }
        }

        // Desktop: open file or containing folder.
        Row {
            width: parent.width
            spacing: Theme.spacingSm
            visible: !EditorState.exportInProgress && root.exportedFile.toString().length > 0

            ThemedButton {
                width: (parent.width - parent.spacing) / 2
                variant: "secondary"
                glyph: Theme.icons.play
                text: qsTr("Open file")
                onClicked: EditorState.viewFile(root.exportedFile.toString())
            }

            ThemedButton {
                width: (parent.width - parent.spacing) / 2
                variant: "secondary"
                glyph: Theme.icons.folder
                text: qsTr("Open folder")
                onClicked: EditorState.revealExport(root.exportedFile)
            }
        }

        // Android: publish to gallery and play/share.
        Row {
            width: parent.width
            spacing: Theme.androidTouchGap
            visible: !EditorState.exportInProgress && EditorState.canShareExport

            ThemedButton {
                width: (parent.width - parent.spacing) / 2
                height: Theme.androidRowHeight
                variant: "secondary"
                glyph: Theme.icons.play
                text: qsTr("Play")
                onClicked: EditorState.playLastExport()
            }

            ThemedButton {
                width: (parent.width - parent.spacing) / 2
                height: Theme.androidRowHeight
                variant: "primary"
                glyph: Theme.icons.upload
                text: qsTr("Share")
                onClicked: EditorState.shareLastExport()
            }
        }
    }
}
