pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Drift

// Selectable pill/chip used for aspect presets, speed presets, category filters, etc.
// Variants:
//   "primary"   — selected fill = Theme.primary
//   "secondary" — selected fill = Theme.panelSecondaryBg
//   "outline"   — transparent / accent fill; border always drawn
//
// Built on AbstractButton so chips are tab-reachable and Space/Enter-activatable.
// `selected` is kept as the public API (it drives `checked` underneath) so the
// ~20 existing call sites read the same as before.
AbstractButton {
    id: root

    property bool selected: false
    property string variant: "primary"
    property real chipHeight: Theme.controlHeightSm
    property string glyph: ""
    property string tooltip: ""
    property string tooltipActionId: ""
    property string tooltipShortcut: ""
    property string tooltipBody: ""
    property string tooltipState: ""
    // Selected fill/border for the "primary" variant. Override to tint a chip to
    // the series it stands for (e.g. keyframe curve colors).
    property color accentColor: Theme.c.themedChip.primaryBackground
    property color neonColor: "transparent"
    // When true, keeps the chip's original theme background/border (e.g. Scopes bar)
    // and only colors the text neon (with contrast adjustment on bright fills).
    property bool preserveBackground: false
    readonly property bool _hasNeon: neonColor.a > 0
    readonly property bool _useNeonGrey: !preserveBackground && (_hasNeon || variant !== "outline")
    readonly property color _effectiveNeon: {
        if (_hasNeon)
            return neonColor
        const palette = ["#F5B942", "#60A5FA", "#34D399", "#C084FC", "#F472B6",
                         "#22D3EE", "#FB923C", "#A3E635", "#2DD4BF", "#818CF8", "#FBBF24"]
        let h = 0
        for (let i = 0; i < text.length; ++i)
            h = (h * 31 + text.charCodeAt(i)) | 0
        return palette[Math.abs(h) % palette.length]
    }

    checked: selected
    checkable: false
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus

    // Control.horizontalPadding is per-side and FINAL, so it is used directly
    // rather than shadowed. Width falls out of contentItem + padding.
    horizontalPadding: Theme.spacingLg
    leftPadding: glyph !== "" ? Theme.spacingLg + Theme.iconSizeSm + Theme.spacingXs : Theme.spacingLg
    readonly property real _drawnHeight: Theme.phone ? Math.min(chipHeight, Theme.androidChipHeight) : chipHeight
    implicitHeight: _drawnHeight
    height: _drawnHeight
    containmentMask: Theme.phone ? chipHit : null

    Item {
        id: chipHit
        anchors.fill: parent
        anchors.topMargin: -Math.max(0, (Theme.androidMinTouchTarget - root.height) / 2)
        anchors.bottomMargin: anchors.topMargin
    }

    // Press feedback — see the note in ThemedButton.qml.
    scale: root.down ? Theme.pressScale : 1.0

    Behavior on scale {
        NumberAnimation { duration: Theme.durationPress; easing.type: Theme.easing }
    }

    Accessible.role: Accessible.RadioButton
    Accessible.name: root.text
    Accessible.checked: root.selected
    Accessible.onPressAction: root.clicked()

    readonly property color _fill: {
        if (_useNeonGrey) {
            if (!enabled)
                return Theme.panelAccent
            if (selected)
                return down ? Theme.panelMuted : Qt.lighter(Theme.panelAccent, 1.45)
            if (down)
                return Theme.panelMuted
            if (hovered)
                return Qt.lighter(Theme.panelAccent, 1.25)
            return Theme.panelAccent
        }
        if (!enabled)
            return variant === "outline" ? "transparent" : Theme.c.themedChip.backgroundDisabled
        if (selected) {
            switch (variant) {
            case "secondary": return down ? Theme.c.themedChip.secondaryBackgroundPressed
                                          : Theme.c.themedChip.secondaryBackground
            case "outline": return down ? Theme.c.themedChip.outlineBackgroundPressed
                                        : Theme.c.themedChip.outlineBackground
            default: return down ? (accentColor === Theme.c.themedChip.primaryBackground ? Theme.c.themedChip.primaryBackgroundPressed
                                                                           : Qt.darker(accentColor, 1.15))
                       : accentColor
            }
        }
        if (down)
            return Theme.c.themedChip.backgroundPressed
        if (hovered)
            return Theme.c.themedChip.backgroundHover
        return variant === "outline" ? "transparent" : Theme.c.themedChip.background
    }

    readonly property color _border: {
        if (_useNeonGrey) {
            return selected ? Qt.lighter(Theme.panelBorder, 2.2)
                            : (hovered ? Qt.lighter(Theme.panelBorder, 1.65)
                                       : Qt.lighter(Theme.panelBorder, 1.25))
        }
        if (selected) {
            switch (variant) {
            case "secondary": return Theme.c.themedChip.secondaryBorder
            case "outline": return Theme.c.themedChip.border
            default: return accentColor
            }
        }
        return Theme.c.themedChip.border
    }

    readonly property bool _fillIsLight: (0.299 * _fill.r + 0.587 * _fill.g + 0.114 * _fill.b) > 0.55

    readonly property color _fg: {
        if (_hasNeon || _useNeonGrey) {
            if (_fillIsLight)
                return Qt.darker(_effectiveNeon, 1.65)
            return selected ? Qt.lighter(_effectiveNeon, 1.25) : Qt.lighter(_effectiveNeon, 1.15)
        }
        if (selected && variant === "primary")
            return Theme.c.themedChip.primaryForeground
        if (selected && variant === "secondary")
            return Theme.c.themedChip.secondaryForeground
        return Theme.c.themedChip.foreground
    }

    background: ThemeSlot {
        slot: "ThemedChipBackground"
        control: root
        fallback: Component {
            Rectangle {
                radius: Theme.c.themedChip.radius
                color: root._fill
                border.width: Theme.c.themedChip.borderWidth
                border.color: root._border
                opacity: root.enabled ? 1 : 0.5

                Behavior on color {
                    ColorAnimation { duration: Theme.durationFast; easing.type: Theme.easing }
                }
                Behavior on border.color {
                    ColorAnimation { duration: Theme.durationFast; easing.type: Theme.easing }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: "transparent"
                    border.width: Theme.c.themedChip.focusBorderWidth
                    border.color: Theme.c.themedChip.focusBorder
                    visible: root.visualFocus
                }
            }
        }
    }

    contentItem: Text {
        id: label
        text: root.text
        color: root._fg
        opacity: root.enabled ? 1 : 0.6
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeXs
        font.weight: root.selected ? Font.Medium : Font.Normal
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    IconGlyph {
        visible: root.glyph !== ""
        x: Theme.spacingLg
        anchors.verticalCenter: parent.verticalCenter
        glyph: root.glyph
        iconSize: Theme.iconSizeSm
        iconColor: root._fg
    }

    RichToolTip {
        text: root.tooltip
        actionId: root.tooltipActionId
        shortcut: root.tooltipShortcut
        body: root.tooltipBody
        state: root.tooltipState
        visible: root.tooltip.length > 0 && (root.hovered || root.visualFocus)
    }

    onClicked: Haptics.select()

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onWheel: (wheel) => { wheel.accepted = false }
    }
}
