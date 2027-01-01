import QtQuick
import Drift

// Timeline toolbar: transport, user-arranged edit actions with a More menu, timeline
// switcher (main / composites), snap/ripple toggles, zoom controls and the overview toggle. Zoom and the
// time readout are read from and written back to the owning TimelinePanel via `panel`.
// New tracks are added from the plus button above the track headers.
Item {
    id: toolbar

    // Owning TimelinePanel; provides zoom (read/write via setZoom), zoom bounds and formatTime.
    property var panel

    height: Theme.timelineToolbarHeight

    ThemeSlot {
        slot: "TimelineToolbarBackground"
        control: toolbar
        anchors.fill: parent
        z: -1
        fallback: Component {
            Rectangle {
                anchors.fill: parent
                color: Theme.c.timelineToolbar.background
            }
        }
    }

    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Theme.c.timelineToolbar.border
    }

    TimelineToolbarActions {
        id: actions
    }

    readonly property var actionMeta: actions.actionMeta
    readonly property var layout: actions.layout

    function actionTooltip(id) {
        const meta = actionMeta[id]
        return meta.label
    }

    function triggerAction(id) {
        switch (id) {
        case "select": panel.timelineTool = ""; break
        case "cut":
            panel.timelineTool = ""
            EditorState.splitAtPlayheadForSelection()
            break
        case "slip": panel.timelineTool = panel.timelineTool === "slip" ? "" : "slip"; break
        case "trimStart": panel.timelineTool = panel.timelineTool === "trimStart" ? "" : "trimStart"; break
        case "trimEnd": panel.timelineTool = panel.timelineTool === "trimEnd" ? "" : "trimEnd"; break
        case "deleteLeft": EditorState.splitSelectedClipLeft(); break
        case "deleteRight": EditorState.splitSelectedClipRight(); break
        case "separateAudio": EditorState.separateAudioFromSelection(); break
        case "unlink": EditorState.unlinkSelectedClips(); break
        case "link": EditorState.linkSelectedClips(); break
        case "undo": EditorState.undo(); break
        case "redo": EditorState.redo(); break
        case "delete": EditorState.deleteSelectedClip(); break
        case "copy": EditorState.copySelection(); break
        case "paste": EditorState.pasteAtPlayhead(); break
        case "duplicate": EditorState.duplicateSelectedClip(); break
        case "bookmark": EditorState.toggleBookmarkAtPlayhead(); break
        case "markIn": EditorState.markWorkAreaIn(); break
        case "markOut": EditorState.markWorkAreaOut(); break
        case "loop": EditorState.toggleLoopWorkArea(); break
        case "clearWorkArea": EditorState.clearWorkArea(); break
        case "merge": EditorState.mergeSelectedClips(); break
        case "freeze": EditorState.freezeFrameAtPlayhead(); break
        case "adjustmentLayer": EditorState.addTrackAdjustmentLayer(EditorState.selectedTrack); break
        case "transformLayer": EditorState.addTransformLayerForSelection(); break
        case "camera": EditorState.addCameraTrack(); break
        case "light": EditorState.addLight(); break
        case "environment": EditorState.addEnvironment(); break
        case "saveFrame": ShellBridge.main.saveCurrentFrame(); break
        case "copyFrame": EditorState.copyCurrentFrame(); break
        }
    }

    function actionEnabled(id) {
        switch (id) {
        case "separateAudio": return EditorState.separateAudioAvailable
        case "unlink": return EditorState.unlinkAvailable
        case "link": return EditorState.linkAvailable
        case "undo": return EditorState.undoAvailable
        case "redo": return EditorState.redoAvailable
        case "delete": return EditorState.selectionCount > 0 || EditorState.selectedClip >= 0
        case "loop": return EditorState.workAreaActive
        case "clearWorkArea": return EditorState.workAreaInSeconds >= 0
                                     || EditorState.workAreaOutSeconds >= 0
        case "merge": return EditorState.mergeAvailable
        case "light":
        case "environment":
            Reactive.dependsOn(EditorState.tracksRevision)
            return EditorState.hasVisualTrack()
        case "saveFrame":
        case "copyFrame": return !EditorState.exportInProgress && !EditorState.imageExportInProgress
        }
        return true
    }

    function actionActive(id) {
        switch (id) {
        case "select": return panel.timelineTool === ""
        case "cut": return false
        case "slip": return panel.timelineTool === "slip"
        case "trimStart": return panel.timelineTool === "trimStart"
        case "trimEnd": return panel.timelineTool === "trimEnd"
        case "markIn": return EditorState.workAreaInSeconds >= 0
        case "markOut": return EditorState.workAreaOutSeconds >= 0
        case "loop": return EditorState.loopWorkAreaEnabled
        }
        return false
    }

    // Keep Link / Unlink always visible right on the toolbar (disabled when not applicable)
    // so users can easily link or unlink separated Video and Audio layers anytime.
    function actionShownOnToolbar(id) {
        if (id === "separator")
            return true
        if (id === "separateAudio")
            return EditorState.separateAudioAvailable
        return true
    }

    // A separator only divides something: not at either end, and not next to another one
    // (which happens when the buttons between them are all contextually hidden).
    function separatorNeeded(list, i, shown) {
        var before = false
        for (var b = i - 1; b >= 0 && list[b] !== "separator"; b--) {
            if (shown(list[b])) { before = true; break }
        }
        if (!before)
            return false
        for (var a = i + 1; a < list.length; a++) {
            if (list[a] === "separator")
                return false
            if (shown(list[a]))
                return true
        }
        return false
    }


    TimelineToolbarHairline { }

    Flickable {
        id: leftFlick
        anchors.left: parent.left
        anchors.leftMargin: Theme.spacingMd
        anchors.verticalCenter: parent.verticalCenter
        height: toolbar.height
        // Always reserves space for the pinned overflow button and rightControls so
        // no button is ever sliced in half or overlaps rightControls.
        width: Math.max(0, toolbar.width - rightControls.width - overflowButton.width - Theme.spacingMd * 3 - 8)
        contentWidth: leftControls.implicitWidth
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentWidth > width
        clip: true

        Row {
            id: leftControls
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3

            ThemedButton {
                variant: "primary"
                glyph: Theme.icons.plus
                text: qsTr("Import media")
                tooltip: qsTr("Add video or audio files directly to the timeline at the playhead")
                tooltipActionId: "importMedia"
                height: Math.min(Theme.controlHeightSm, toolbar.height - Theme.spacingXs * 2)
                topPadding: Theme.spacingXs
                bottomPadding: Theme.spacingXs
                enabled: !MediaImport.importing
                onClicked: toolbar.panel.importMediaDirectlyToTimeline()
            }

            TimelineToolbarSeparator { }

            TimelineToolbarToolButton {
                neonColor: "#34D399"
                glyph: EditorState.playing ? Theme.icons.pause : Theme.icons.play
                tooltip: EditorState.playing ? qsTr("Pause") : qsTr("Play")
                onClicked: EditorState.togglePlayback()
            }

            TimelineToolbarTimecode {
                panel: toolbar.panel
            }

            TimelineToolbarSeparator { }

            Repeater {
                model: toolbar.layout.toolbar
                delegate: TimelineToolbarActionSlot {
                    host: toolbar
                }
            }
        }
    }

    TimelineToolbarOverflowButton {
        id: overflowButton
        host: toolbar
        anchors.left: leftFlick.right
        anchors.leftMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        onCustomizeRequested: customizeDialog.open()
    }

    TimelineToolbarCustomizeDialog {
        id: customizeDialog
    }

    Row {
        id: rightControls
        anchors.right: parent.right
        anchors.rightMargin: Theme.spacingMd
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        TimelineToolbarToolButton {
            neonColor: "#818CF8"
            glyph: Theme.icons.option
            tooltip: qsTr("Allow clip overlap")
            tooltipBody: qsTr("Let clips sit on top of each other on one track instead of pushing apart.")
            tooltipActionId: "toggleOverlap"
            active: EditorState.allowClipOverlap
            onClicked: EditorState.allowClipOverlap = !EditorState.allowClipOverlap
        }
        TimelineToolbarToolButton {
            neonColor: "#A3E635"
            glyph: Theme.icons.locateFixed
            tooltip: qsTr("Auto-select")
            tooltipBody: qsTr("Selects the clip under the playhead as you move it, so the inspector follows.")
            tooltipIllustration: Component { AutoSelectIllustration { } }
            tooltipActionId: "toggleAutoSelect"
            active: EditorState.preferences.autoSelectUnderPlayhead
            onClicked: EditorState.preferences.autoSelectUnderPlayhead = !EditorState.preferences.autoSelectUnderPlayhead
        }

        TimelineToolbarSeparator { }

        // Keep the magnetic tools next to zoom, where CapCut users expect them.
        TimelineToolbarToolButton {
            neonColor: "#F5B942"
            glyph: Theme.icons.magnet
            tooltip: qsTr("Snapping")
            tooltipBody: qsTr("Clips and the playhead snap to neighbouring edges so cuts line up exactly.")
            tooltipIllustration: Component { SnappingIllustration { } }
            tooltipActionId: "toggleSnapping"
            active: EditorState.snapEnabled
            onClicked: EditorState.snapEnabled = !EditorState.snapEnabled
        }
        TimelineToolbarToolButton {
            neonColor: "#F472B6"
            glyph: Theme.icons.foldHorizontal
            tooltip: qsTr("Ripple editing")
            tooltipBody: qsTr("When you trim or delete, later clips shift to close or open the gap.")
            tooltipIllustration: Component { RippleIllustration { } }
            tooltipActionId: "toggleRipple"
            active: EditorState.rippleEnabled
            onClicked: EditorState.rippleEnabled = !EditorState.rippleEnabled
        }

        TimelineToolbarZoomControl {
            host: toolbar
        }

        TimelineToolbarSeparator { }

        TimelineToolbarToolButton {
            neonColor: "#34D399"
            glyph: Theme.icons.slidersVertical
            tooltip: qsTr("Toggle audio mixer strip")
            tooltipActionId: "toggleMixerStrip"
            active: EditorState.preferences.audioMixerVisible
            onClicked: EditorState.preferences.audioMixerVisible = !EditorState.preferences.audioMixerVisible
        }

        TimelineToolbarToolButton {
            neonColor: "#C084FC"
            glyph: Theme.icons.spline
            tooltip: qsTr("Toggle keyframe strip")
            tooltipActionId: "toggleKeyframeStrip"
            active: EditorState.preferences.keyframeStripVisible
            onClicked: EditorState.preferences.keyframeStripVisible = !EditorState.preferences.keyframeStripVisible
        }

        TimelineToolbarToolButton {
            neonColor: "#2DD4BF"
            glyph: Theme.icons.panelTop
            tooltip: qsTr("Timeline overview — a minimap of the whole project; click or drag it to jump the view")
            tooltipActionId: "toggleOverview"
            active: EditorState.preferences.timelineOverviewVisible
            onClicked: EditorState.preferences.timelineOverviewVisible = !EditorState.preferences.timelineOverviewVisible
        }
    }
}
