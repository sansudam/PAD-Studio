import QtQuick
import Drift

// One tab button in the assets panel navigation bar (horizontal top bar or vertical rail).
Item {
    id: root

    required property int index
    required property var model

    property int activeTab: 0
    property var tabLabels: ({})
    property var tabHints: ({})
    property var tabIcons: []
    property bool showSeparator: true
    property bool horizontal: false
    property real bottomPadding: 0

    signal tabSelected(int index)

    readonly property bool isActive: root.activeTab === root.index
    readonly property string labelText: root.tabLabels[root.model.tabId] ?? ""
    readonly property bool showLabel: EditorState.preferences.showRailLabels

    width: horizontal ? horizRow.implicitWidth + (showSeparator && model.separatorAfter ? 9 : 0)
                      : (parent ? parent.width : 0)
    height: horizontal ? (parent ? parent.height : 38)
                       : (vertSlot.implicitHeight + bottomPadding)
    implicitWidth: width
    implicitHeight: height

    function tabAccentColor(tabId) {
        switch (tabId) {
        case "media":       return "#F5B942" // gold / amber
        case "text":        return "#60A5FA" // sky blue
        case "subtitles":   return "#2DD4BF" // teal
        case "captions":    return "#C084FC" // purple
        case "speech":      return "#34D399" // emerald
        case "stickers":    return "#F472B6" // rose pink
        case "shapes":      return "#FB923C" // orange
        case "generators":  return "#22D3EE" // cyan
        case "scenes3d":    return "#818CF8" // indigo
        case "masks":       return "#A3E635" // lime
        case "scenes":      return "#94A3B8" // slate blue
        case "effects":     return "#A78BFA" // lavender
        case "templates":   return "#F87171" // coral
        case "transitions": return "#38BDF8" // cerulean
        case "sounds":      return "#FBBF24" // amber
        default:            return Theme.accent
        }
    }

    readonly property color tabColor: tabAccentColor(root.model.tabId)

    // --- Horizontal top tab layout (tablet / wide panels) ---
    Item {
        id: horizContainer
        visible: root.horizontal
        anchors.fill: parent

        Row {
            id: horizRow
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            height: parent.height
            spacing: 0

            Rectangle {
                id: horizBtn
                anchors.verticalCenter: parent.verticalCenter
                width: contentRow.implicitWidth + Theme.spacingMd * 2
                height: Math.max(24, parent.height - 10)
                radius: Theme.radiusSm
                color: root.isActive
                       ? Qt.lighter(Theme.panelAccent, 1.45)
                       : (horizArea.containsMouse
                          ? Qt.lighter(Theme.panelAccent, 1.25)
                          : Theme.panelAccent)
                border.width: root.isActive ? 1.5 : 1
                border.color: root.isActive
                              ? Qt.lighter(Theme.panelBorder, 2.2)
                              : (horizArea.containsMouse
                                 ? Qt.lighter(Theme.panelBorder, 1.65)
                                 : Qt.lighter(Theme.panelBorder, 1.25))

                Row {
                    id: contentRow
                    anchors.centerIn: parent
                    spacing: Theme.spacingXs

                    IconGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: root.tabIcons[root.model.icon]
                        iconSize: Theme.iconSizeSm
                        iconColor: Qt.lighter(root.tabColor, root.isActive ? 1.15 : 1.05)
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.showLabel
                        text: root.labelText
                        color: root.isActive ? Qt.lighter(root.tabColor, 1.25)
                                             : Qt.lighter(root.tabColor, 1.15)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeXs
                        font.weight: root.isActive ? Font.DemiBold : Font.Medium
                    }
                }

                MouseArea {
                    id: horizArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.tabSelected(root.index)
                }

                ThemedToolTip {
                    visible: horizArea.containsMouse && !root.showLabel
                    text: root.labelText
                }

                Accessible.role: Accessible.PageTab
                Accessible.name: root.labelText
                Accessible.checked: root.isActive
                Accessible.onPressAction: root.tabSelected(root.index)
            }
        }

        // Subtle vertical group separator between logical category groups.
        Rectangle {
            visible: root.showSeparator && root.model.separatorAfter
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.c.assetsPanelTabButton.separatorThickness
            height: 16
            radius: Theme.c.assetsPanelTabButton.separatorRadius
            color: Theme.c.assetsPanelTabButton.separator
            opacity: Theme.c.assetsPanelTabButton.separatorOpacity
        }
    }

    // --- Vertical rail layout (legacy / fallback) ---
    ThemeSlot {
        id: vertSlot
        visible: !root.horizontal
        width: root.width
        slot: "AssetsPanelTabButton"
        control: root
        fallback: Component {
            Column {
                width: root.width
                spacing: 0

                IconButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    glyph: root.tabIcons[root.model.icon]
                    variant: "ghost"
                    tooltip: root.labelText
                    tooltipBody: root.tabHints[root.model.tabId] ?? ""
                    active: root.isActive
                    onClicked: root.tabSelected(root.index)

                    Accessible.role: Accessible.PageTab
                    Accessible.name: root.labelText
                    Accessible.checked: root.isActive
                }

                Text {
                    width: parent.width - Theme.spacingXs * 2
                    x: Theme.spacingXs
                    visible: root.showLabel
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: root.labelText
                    color: root.isActive ? Theme.c.assetsPanelTabButton.labelActive
                                         : Theme.c.assetsPanelTabButton.label
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeXs
                    font.weight: root.isActive ? Font.Medium : Font.Normal

                    TapHandler { onTapped: root.tabSelected(root.index) }
                }

                Item {
                    visible: root.showSeparator && root.model.separatorAfter
                    width: parent.width
                    height: visible ? Theme.spacingLg + Theme.c.assetsPanelTabButton.separatorThickness : 0

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.iconSizeSm
                        height: Theme.c.assetsPanelTabButton.separatorThickness
                        radius: Theme.c.assetsPanelTabButton.separatorRadius
                        color: Theme.c.assetsPanelTabButton.separator
                        opacity: Theme.c.assetsPanelTabButton.separatorOpacity
                    }
                }
            }
        }
    }
}
