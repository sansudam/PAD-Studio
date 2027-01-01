import QtQuick
import Drift

// One toolbar cell: a hairline separator, or the button for one edit action.
Item {
    id: slot

    property var host
    required property string modelData
    required property int index
    readonly property bool isSeparator: modelData === "separator"

    visible: isSeparator
             ? host.separatorNeeded(host.layout.toolbar, index, host.actionShownOnToolbar)
             : host.actionShownOnToolbar(modelData)
    width: isSeparator ? Theme.c.timelineToolbarActionSlot.borderWidth : actionButton.width
    height: isSeparator ? Theme.spacing3xl : actionButton.height
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined

    Rectangle {
        visible: slot.isSeparator
        anchors.fill: parent
        color: Theme.c.timelineToolbarActionSlot.foreground
    }

    function actionNeonColor(id) {
        switch (id) {
        case "select":          return "#F5B942" // gold
        case "cut":             return "#F472B6" // rose pink
        case "delete":          return "#F87171" // coral red
        case "undo":            return "#60A5FA" // sky blue
        case "redo":            return "#38BDF8" // cerulean
        case "slip":            return "#2DD4BF" // teal
        case "trimStart":
        case "deleteLeft":      return "#FB923C" // orange
        case "trimEnd":
        case "deleteRight":     return "#FBBF24" // amber
        case "separateAudio":   return "#34D399" // emerald
        case "unlink":
        case "link":            return "#C084FC" // purple
        case "saveFrame":       return "#22D3EE" // cyan
        case "copyFrame":       return "#818CF8" // indigo
        case "bookmark":        return "#FACC15" // yellow
        case "markIn":
        case "markOut":
        case "loop":            return "#A3E635" // lime
        default:                return "#94A3B8" // slate
        }
    }

    TimelineToolbarToolButton {
        id: actionButton
        visible: !slot.isSeparator
        neonColor: slot.actionNeonColor(slot.modelData)
        glyph: slot.isSeparator ? "" : slot.host.actionMeta[slot.modelData].glyph
        tooltip: slot.isSeparator ? "" : slot.host.actionTooltip(slot.modelData)
        tooltipIllustration: slot.isSeparator ? null : (slot.host.actionMeta[slot.modelData].illustration ?? null)
        tooltipBody: slot.isSeparator ? "" : (slot.host.actionMeta[slot.modelData].body ?? "")
        tooltipActionId: slot.isSeparator ? "" : (slot.host.actionMeta[slot.modelData].shortcut ?? "")
        active: slot.host.actionActive(slot.modelData)
        enabled: slot.host.actionEnabled(slot.modelData)
        onClicked: slot.host.triggerAction(slot.modelData)
    }
}
