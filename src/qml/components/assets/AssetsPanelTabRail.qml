import QtQuick
import Drift

// Tab navigation strip for AssetsPanel. Supports horizontal top bar (default on desktop/tablet
// to save horizontal workspace) and legacy vertical rail. Smoothly scrolls when overflowing.
// Hidden in sheetMode — AndroidBottomRail drives showTab() instead.
ScrollStrip {
    id: root

    property bool sheetMode: false
    property bool horizontal: false
    property int activeTab: 0
    property int tabCount: 0
    property var tabLabels: ({})
    property var tabHints: ({})
    property var tabIcons: []
    property var tabs: null

    signal tabSelected(int index)

    property real railWidth: Theme.tabRailWidth
    property real cellWidth: Theme.tabRailWidth
    property real railHeight: Theme.touchInput ? 42 : 36
    readonly property int columns: Math.max(1, Math.floor(railWidth / cellWidth))

    width: sheetMode ? 0 : (horizontal ? (parent ? parent.width : 0) : railWidth)
    height: sheetMode ? 0 : (horizontal ? railHeight : (parent ? parent.height : 0))
    visible: !sheetMode
    vertical: !horizontal
    padding: horizontal ? Theme.spacingXs : 0

    Accessible.role: Accessible.PageTabList

    function step(delta) {
        const next = root.activeTab + delta
        if (next >= 0 && next < root.tabCount)
            root.tabSelected(next)
        else if ((root.horizontal || root.columns === 1) && Math.abs(delta) === 1)
            root.tabSelected((next + root.tabCount) % root.tabCount)
    }

    function revealActive() {
        const item = root.horizontal ? horizRepeater.itemAt(root.activeTab)
                                     : vertRepeater.itemAt(root.activeTab)
        if (!item)
            return
        if (root.horizontal) {
            root.ensureVisible(item.x, item.width)
            return
        }
        const top = tabRailFlow.y + item.y
        const bottom = top + item.height
        if (top < root._pos)
            root.scrollTo(top - Theme.spacingSm)
        else if (bottom > root._pos + root.height)
            root.scrollTo(bottom - root.height + Theme.spacingSm)
    }

    onActiveTabChanged: Qt.callLater(revealActive)

    Keys.onLeftPressed: function(event) {
        root.step(-1)
        event.accepted = true
    }
    Keys.onRightPressed: function(event) {
        root.step(1)
        event.accepted = true
    }
    Keys.onUpPressed: function(event) {
        root.step(root.horizontal || root.columns === 1 ? -1 : -root.columns)
        event.accepted = true
    }
    Keys.onDownPressed: function(event) {
        root.step(root.horizontal || root.columns === 1 ? 1 : root.columns)
        event.accepted = true
    }

    // Horizontal top tab bar layout
    Row {
        id: tabRailRow
        visible: root.horizontal
        height: root.height
        spacing: 6

        Repeater {
            id: horizRepeater
            model: root.horizontal ? root.tabs : null
            delegate: AssetsPanelTabButton {
                horizontal: true
                height: tabRailRow.height
                showSeparator: true
                activeTab: root.activeTab
                tabLabels: root.tabLabels
                tabHints: root.tabHints
                tabIcons: root.tabIcons
                onTabSelected: (index) => root.tabSelected(index)
            }
        }
    }

    // Vertical rail fallback layout
    Flow {
        id: tabRailFlow
        visible: !root.horizontal
        y: Theme.spacingSm
        width: parent.width
        spacing: 0

        Repeater {
            id: vertRepeater
            model: root.horizontal ? null : root.tabs
            delegate: AssetsPanelTabButton {
                horizontal: false
                width: tabRailFlow.width / root.columns
                bottomPadding: Theme.spacingXs
                showSeparator: root.columns === 1
                activeTab: root.activeTab
                tabLabels: root.tabLabels
                tabHints: root.tabHints
                tabIcons: root.tabIcons
                onTabSelected: (index) => root.tabSelected(index)
            }
        }
    }
}
