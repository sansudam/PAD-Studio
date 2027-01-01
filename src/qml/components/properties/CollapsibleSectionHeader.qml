import QtQuick
import Drift

Item {
    property string title: ""
    property string tooltip: ""
    property bool collapsible: true
    property bool expanded: true
    property bool showSwitch: false
    property bool switchChecked: false
    property string switchTooltip: ""
    property bool showSeparator: true
    property bool compact: false
    property string searchId: ""
    property color accentColor: "transparent"
    readonly property color resolvedNeon: {
        if (accentColor.a > 0)
            return accentColor
        const palette = ["#F5B942", "#60A5FA", "#34D399", "#C084FC", "#F472B6",
                         "#22D3EE", "#FB923C", "#A3E635", "#2DD4BF", "#818CF8", "#FBBF24"]
        let h = 0
        for (let i = 0; i < title.length; ++i)
            h = (h * 31 + title.charCodeAt(i)) | 0
        return palette[Math.abs(h) % palette.length]
    }
    readonly property bool hasAccent: true
    signal expandToggled()
    signal switchToggled(bool checked)
    id: root
    width: parent.width

    Component.onCompleted: {
        if (root.searchId !== "")
            ShellBridge.registerAnchor(root.searchId, root)
    }
    Component.onDestruction: {
        if (root.searchId !== "")
            ShellBridge.unregisterAnchor(root.searchId, root)
    }

    ThemeSlot {
        anchors.fill: parent
        z: -1
        slot: "CollapsibleSectionHeaderBackground"
        control: root
        fallback: Component {
            Rectangle {
                anchors.fill: parent
                radius: Theme.radiusSm
                color: root.expanded ? Qt.lighter(Theme.panelAccent, 1.25) : Theme.panelAccent
                border.width: 1
                border.color: root.expanded ? Qt.lighter(Theme.panelBorder, 1.75)
                                            : Qt.lighter(Theme.panelBorder, 1.25)
            }
        }
    }
    height: root.compact ? 28
                         : Math.max(Theme.controlHeightSm,
                                    titleLabel.implicitHeight,
                                    root.showSwitch ? 20 : 0) + Theme.spacingMd

    Row {
        id: titleRow
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.right: root.showSwitch ? switchControl.left : parent.right
        anchors.rightMargin: root.showSwitch ? Theme.spacingSm : 8
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: 0
        spacing: root.compact ? 4 : Theme.spacingSm

        Item {
            width: root.collapsible ? 14 : 0
            height: 14
            visible: root.collapsible
            anchors.verticalCenter: parent.verticalCenter

            IconGlyph {
                anchors.centerIn: parent
                glyph: root.expanded ? Theme.icons.chevronDown : Theme.icons.chevronRight
                iconSize: 12
                iconColor: root.resolvedNeon
            }
        }

        Text {
            id: titleLabel
            width: Math.max(0, titleRow.width - (root.collapsible ? 14 + titleRow.spacing : 0))
            text: root.title
            elide: Text.ElideRight
            color: Qt.lighter(root.resolvedNeon, 1.2)
            font.family: Theme.fontFamily
            font.pixelSize: root.compact ? Theme.fontSizeXs : Theme.fontSizeSm
            font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter

            HoverHandler { id: titleHover }
            ThemedToolTip {
                text: root.tooltip
                visible: root.tooltip.length > 0 && titleHover.hovered
            }
        }
    }

    MouseArea {
        anchors.fill: titleRow
        enabled: root.collapsible
        cursorShape: root.collapsible ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            root.expandToggled()
            Haptics.detent()
        }
    }

    ThemedSwitch {
        id: switchControl
        anchors.right: parent.right
        anchors.verticalCenter: titleRow.verticalCenter
        visible: root.showSwitch
        checked: root.switchChecked
        tooltip: root.switchTooltip
        // Title already names the feature; keep only the track visible.
        text: ""
        width: 36
        clip: true
        onToggled: root.switchToggled(checked)
    }
}
