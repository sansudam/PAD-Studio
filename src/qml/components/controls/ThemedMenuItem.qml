pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Drift

// Themed entry for ThemedContextMenu.
//
// A Menu's `delegate` is only applied to Action-based items, not to MenuItems
// declared inline as menu children — those fall back to the Basic style, whose
// default text colour is near-invisible against the dark menu background. Using
// this component gives inline entries the themed contentItem/background directly.
MenuItem {
    id: root

    // Group label for a menu that mixes several settings (the header's Settings
    // menu). Not an entry: it never highlights and never takes a click.
    property bool sectionHeader: false
    // Action id whose live binding is shown right-aligned and muted.
    property string shortcutId: ""
    readonly property color resolvedNeon: {
        const palette = ["#F5B942", "#60A5FA", "#34D399", "#C084FC", "#F472B6",
                         "#22D3EE", "#FB923C", "#A3E635", "#2DD4BF", "#818CF8", "#FBBF24"]
        let h = 0
        for (let i = 0; i < text.length; ++i)
            h = (h * 31 + text.charCodeAt(i)) | 0
        return palette[Math.abs(h) % palette.length]
    }
    readonly property string _shortcutText: shortcutId.length > 0
        ? (Reactive.dependsOn(EditorState.keymap.chords),
           Theme.shortcutDisplay(EditorState.shortcutFor(shortcutId))) : ""
    enabled: !sectionHeader

    // A section header is a label, not a target: giving it the MenuItem role would have
    // assistive tooling and uiautomator offer it as something to activate.
    Accessible.role: sectionHeader ? Accessible.StaticText : Accessible.MenuItem
    Accessible.name: root.text

    // A Menu lays entries out in a ListView, which still reserves a row for a
    // hidden item, so conditional entries left blank gaps behind.
    implicitHeight: visible ? (sectionHeader ? Theme.controlHeightSm
                                             : Theme.controlHeightSm + Theme.spacingSm)
                            : 0
    height: implicitHeight
    hoverEnabled: true

    contentItem: Item {
        implicitWidth: row.implicitWidth + (shortcutLabel.visible ? shortcutLabel.implicitWidth + Theme.spacingLg * 2 : 0)
        implicitHeight: row.implicitHeight

        Row {
            id: row
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.spacingLg
            leftPadding: Theme.spacingLg
            rightPadding: Theme.spacingLg

            IconGlyph {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.icon.name.length > 0
                width: visible ? implicitWidth : 0
                glyph: root.icon.name
                iconSize: Theme.iconSizeMd
                iconColor: root.enabled ? root.resolvedNeon
                                        : Theme.c.themedMenuItem.foregroundDisabled
                opacity: root.enabled ? 1 : 0.45
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.text
                color: root.sectionHeader ? Qt.lighter("#F5B942", 1.15)
                                          : Qt.lighter(root.resolvedNeon, root.highlighted ? 1.25 : 1.15)
                // A header is dimmer by design, so it must not also take the disabled dimming.
                opacity: root.sectionHeader || root.enabled ? 1 : 0.45
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
                font.weight: root.sectionHeader ? Font.DemiBold : (root.highlighted ? Font.DemiBold : Font.Medium)
                elide: Text.ElideRight
            }
        }

        Text {
            id: shortcutLabel
            visible: root._shortcutText.length > 0
            anchors.right: parent.right
            anchors.rightMargin: Theme.spacingLg
            anchors.verticalCenter: parent.verticalCenter
            text: root._shortcutText
            color: Theme.c.themedMenuItem.shortcutForeground
            opacity: root.enabled ? 1 : 0.5
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeXs
        }
    }

    // The Basic style's submenu arrow is drawn in its own dark-on-dark colour.
    arrow: IconGlyph {
        x: root.width - width - Theme.spacingLg
        anchors.verticalCenter: parent.verticalCenter
        visible: root.subMenu !== null
        glyph: Theme.icons.chevronRight
        iconSize: Theme.iconSizeMd
        iconColor: root.resolvedNeon
    }

    background: ThemeSlot {
        slot: "ThemedMenuItemBackground"
        control: root
        fallback: Component {
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: root.sectionHeader ? 0 : 3
                anchors.rightMargin: root.sectionHeader ? 0 : 3
                anchors.topMargin: root.sectionHeader ? 0 : 1
                anchors.bottomMargin: root.sectionHeader ? 0 : 1
                radius: Theme.radiusSm
                color: root.sectionHeader ? "transparent"
                       : (root.highlighted && root.enabled ? Qt.lighter(Theme.panelAccent, 1.4)
                                                           : Theme.panelAccent)
                border.width: root.sectionHeader ? 0 : 1
                border.color: root.highlighted && root.enabled ? Qt.lighter(Theme.panelBorder, 1.9)
                                                               : Qt.lighter(Theme.panelBorder, 1.15)

                Behavior on color {
                    ColorAnimation { duration: Theme.durationFast; easing.type: Theme.easing }
                }
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onWheel: (wheel) => { wheel.accepted = false }
    }

    onTriggered: Haptics.press()
}
