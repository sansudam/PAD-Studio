import QtQuick
import Drift

// One timeline toolbar icon button styled as a separated dark bordered pill with its own
// neon accent color, matching the Media category bar (Area 1).
IconButton {
    id: btn

    property color neonColor: Theme.accent
    property bool neonEnabled: true

    variant: "text"
    implicitHeight: Math.max(26, _drawn - 2)
    height: implicitHeight
    implicitWidth: hasLabel ? Math.ceil(neonLabelRow.implicitWidth + Theme.spacingMd * 2)
                            : Math.max(26, _drawn - 2)
    width: implicitWidth

    background: Rectangle {
        radius: Theme.radiusSm
        color: !btn.neonEnabled ? "transparent"
               : btn.active ? Qt.lighter(Theme.panelAccent, 1.45)
               : btn.down ? Theme.panelMuted
               : btn.hovered ? Qt.lighter(Theme.panelAccent, 1.25)
               : Theme.panelAccent
        border.width: !btn.neonEnabled ? 0 : (btn.active ? 1.5 : 1)
        border.color: !btn.neonEnabled ? "transparent"
                      : btn.active ? Qt.lighter(Theme.panelBorder, 2.2)
                      : btn.hovered ? Qt.lighter(Theme.panelBorder, 1.65)
                      : Qt.lighter(Theme.panelBorder, 1.25)
        opacity: btn.enabled ? 1 : 0.42

        Behavior on color {
            ColorAnimation { duration: Theme.durationFast; easing.type: Theme.easing }
        }
        Behavior on border.color {
            ColorAnimation { duration: Theme.durationFast; easing.type: Theme.easing }
        }
    }

    contentItem: Item {
        implicitWidth: btn.hasLabel ? neonLabelRow.implicitWidth : neonGlyph.implicitWidth
        implicitHeight: btn.height

        IconGlyph {
            id: neonGlyph
            visible: !btn.hasLabel
            anchors.centerIn: parent
            glyph: btn.glyph
            iconSize: btn.iconSize
            iconColor: btn.neonEnabled ? Qt.lighter(btn.neonColor, btn.active ? 1.15 : 1.05) : btn._fg
            opacity: btn.enabled ? 1 : 0.45
        }

        Row {
            id: neonLabelRow
            visible: btn.hasLabel
            anchors.centerIn: parent
            spacing: Theme.spacingXs

            IconGlyph {
                glyph: btn.glyph
                iconSize: btn.iconSize
                iconColor: btn.neonEnabled ? Qt.lighter(btn.neonColor, btn.active ? 1.15 : 1.05) : btn._fg
                anchors.verticalCenter: parent.verticalCenter
                opacity: btn.enabled ? 1 : 0.45
            }

            Text {
                text: btn.text
                color: btn.active ? Qt.lighter(btn.neonColor, 1.25)
                                  : Qt.lighter(btn.neonColor, 1.15)
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
                font.weight: btn.active ? Font.DemiBold : Font.Medium
                anchors.verticalCenter: parent.verticalCenter
                opacity: btn.enabled ? 1 : 0.45
            }
        }
    }
}
