pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import Drift

// A leaf of the layout: one panel filling the slot, or several behind a tab strip. Panels
// are only ever re-parented in and out of `body`, never owned by it.
Item {
    id: root

    property var node: ({})
    property var pool: null
    property int activeIndex: node.active ?? 0

    readonly property var entries: root.node.panels ?? []
    readonly property bool fullscreen: (ShellBridge.main?.previewFullscreen ?? false)
                                       && root.Window.window === ShellBridge.main?.fullscreenWindow
    readonly property bool tabbed: root.entries.length > 1 && !root.fullscreen

    anchors.fill: parent

    function place() {
        for (let i = 0; i < root.entries.length; ++i) {
            const entry = root.entries[i]
            const panel = root.pool.panel(entry.type)
            panel.parent = body
            panel.anchors.fill = body
            if (entry.tab && "tab" in panel)
                panel.tab = entry.tab
        }
        root.applyActive()
    }

    function applyActive() {
        for (let i = 0; i < root.entries.length; ++i) {
            const type = root.entries[i].type
            root.pool.panel(type).visible = root.fullscreen ? type === "preview"
                                                            : i === root.activeIndex
        }
    }

    function activate(type) {
        for (let i = 0; i < root.entries.length; ++i) {
            if (root.entries[i].type === type) {
                root.activeIndex = i
                return
            }
        }
    }

    onActiveIndexChanged: applyActive()
    onFullscreenChanged: applyActive()
    Component.onCompleted: place()

    readonly property bool hasPropertiesSibling: {
        for (let i = 0; i < root.entries.length; ++i) {
            if (root.entries[i].type === "properties")
                return true
        }
        return false
    }

    function tabDisplayLabel(type) {
        const raw = root.pool.label(type)
        if (root.hasPropertiesSibling && type.indexOf("properties.") === 0)
            return raw.replace(/\s*·\s*.*$/, "")
        return raw
    }

    function tabNeonColor(type) {
        if (type === "color") return "#F472B6"
        if (type === "looks") return "#C084FC"
        if (type === "effects") return "#A78BFA"
        if (type === "properties" || type.indexOf("properties.") === 0) return "#60A5FA"
        if (type === "scopes") return "#34D399"
        if (type === "assets") return "#F5B942"
        if (type === "preview") return "#22D3EE"
        if (type.indexOf("audio") >= 0) return "#38BDF8"
        if (type.indexOf("scene") >= 0 || type.indexOf("3d") >= 0) return "#818CF8"
        const palette = ["#F5B942", "#60A5FA", "#34D399", "#C084FC", "#F472B6", "#22D3EE", "#FB923C"]
        let h = 0
        for (let i = 0; i < type.length; ++i)
            h = (h * 31 + type.charCodeAt(i)) | 0
        return palette[Math.abs(h) % palette.length]
    }

    // Scrolls rather than running past the slot when the tabs outgrow it.
    Rectangle {
        id: tabStrip
        visible: root.tabbed
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: root.tabbed ? 34 : 0
        color: Theme.c.propertiesPanel.background

        Flickable {
            anchors.fill: parent
            anchors.bottomMargin: 1
            contentWidth: tabRow.width
            contentHeight: height
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Row {
                id: tabRow
                x: 4
                height: tabStrip.height - 1
                width: Math.max(tabStrip.width - 8, implicitWidth)
                spacing: 4

                Repeater {
                    model: root.entries
                    delegate: Item {
                        id: slotTab
                        required property var modelData
                        required property int index
                        readonly property bool isActive: index === root.activeIndex
                        readonly property color neonColor: root.tabNeonColor(modelData.type)
                        readonly property real evenWidth: Math.floor((tabStrip.width - 8 - 4 * Math.max(0, root.entries.length - 1)) / Math.max(1, root.entries.length))
                        width: Math.max(slotTabLabel.implicitWidth + 16, evenWidth)
                        height: tabRow.height

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 4
                            anchors.bottomMargin: 4
                            radius: Theme.radiusSm
                            color: slotTab.isActive
                                   ? Qt.lighter(Theme.panelAccent, 1.45)
                                   : (slotTabMouse.containsMouse
                                      ? Qt.lighter(Theme.panelAccent, 1.25)
                                      : Theme.panelAccent)
                            border.width: slotTab.isActive ? 1.5 : 1
                            border.color: slotTab.isActive
                                          ? Qt.lighter(Theme.panelBorder, 2.2)
                                          : (slotTabMouse.containsMouse
                                             ? Qt.lighter(Theme.panelBorder, 1.65)
                                             : Qt.lighter(Theme.panelBorder, 1.25))
                        }

                        Text {
                            id: slotTabLabel
                            anchors.centerIn: parent
                            text: root.tabDisplayLabel(slotTab.modelData.type)
                            color: slotTab.isActive
                                   ? Qt.lighter(slotTab.neonColor, 1.25)
                                   : Qt.lighter(slotTab.neonColor, 1.15)
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeXs
                            font.weight: slotTab.isActive ? Font.DemiBold : Font.Medium
                            elide: Text.ElideRight
                        }

                        MouseArea {
                            id: slotTabMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.activeIndex = slotTab.index
                        }
                    }
                }
            }
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: Theme.c.propertiesPanel.border
        }
    }

    Item {
        id: body
        clip: true
        anchors.top: tabStrip.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
    }
}
