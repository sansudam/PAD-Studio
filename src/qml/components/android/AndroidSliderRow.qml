import QtQuick
import Drift

// A labelled slider for the phone tool pages: label left and value right on one line, the
// slider full width below. Properties bound through `value` follow the model while the finger
// is up. PropertyKeyframeRow draws the same arrangement for keyframed clip properties.
// On a phone the whole row is one line: label, slider, value, reset.
Item {
    id: row

    property string label: ""
    property string valueText: ""
    property real value: 0
    property real from: 0
    property real to: 1
    property real stepSize: 0
    property bool lockWhilePlaying: false
    property var valueFormatter: function(v) { return Number(v).toFixed(2) }
    // A reset button after the value, enabled while `resetEnabled`.
    property bool resettable: false
    property bool resetEnabled: true
    property string resetTooltip: qsTr("Reset")
    // Tapping the value types an exact one. The editor works in display units, which differ from
    // the slider's when it is scaled (e.g. log), so the range and current value are separate.
    property bool valueEditable: false
    property real editValue: value
    property real editFrom: from
    property real editTo: to
    property int editDecimals: 2
    property real editStep: 0.1
    property string editUnit: ""
    property bool editing: false
    readonly property alias pressed: slider.pressed
    readonly property real liveValue: slider.value
    readonly property string shownValue: valueText.length > 0 ? valueText
                                         : valueFormatter(slider.pressed ? slider.value : value)
    readonly property real labelWidth: Theme.phoneLabelWidth + Theme.spacingMd

    // Renders label, slider, value, and reset on one compact horizontal row.
    property bool compact: false
    readonly property bool singleLine: Theme.phone || compact
    readonly property bool denseCompact: compact && !Theme.phone

    signal moved(real value)
    signal dragBegan()
    signal dragEnded()
    signal resetRequested()
    signal valueEdited(real value)

    width: parent ? parent.width : implicitWidth
    implicitHeight: denseCompact ? 24
                                 : (singleLine ? Theme.androidControlHeight
                                               : header.height + slider.height)
    height: implicitHeight
    opacity: enabled ? 1 : 0.5

    Item {
        id: header
        visible: !row.singleLine
        width: parent.width
        height: visible ? Math.max(labelText.implicitHeight, row.resettable ? Theme.androidIconButtonVisual : 0) : 0
    }

    Text {
        id: labelText
        x: 0
        y: row.singleLine ? (row.height - height) / 2 : (header.height - height) / 2
        width: row.singleLine ? (row.denseCompact ? 54 : row.labelWidth - Theme.spacingMd) : implicitWidth
        elide: Text.ElideRight
        text: row.label
        color: Theme.c.androidSliderRow.foreground
        font.family: Theme.fontFamily
        font.pixelSize: row.denseCompact ? Theme.fontSizeXs : Theme.fontSizeSm
    }

    Text {
        id: valueLabel
        anchors.right: resetButton.visible ? resetButton.left : parent.right
        anchors.rightMargin: row.denseCompact && resetButton.visible ? 4 : 0
        y: row.singleLine ? (row.height - height) / 2 : (header.height - height) / 2
        width: row.singleLine ? Math.max(row.denseCompact ? 38 : 48, implicitWidth) : implicitWidth
        horizontalAlignment: Text.AlignRight
        text: row.shownValue
        visible: !row.editing
        color: row.valueEditable ? Theme.c.androidSliderRow.foreground : Theme.c.androidSliderRow.foregroundMuted
        font.family: row.denseCompact ? Theme.monoFontFamily : Theme.fontFamily
        font.pixelSize: row.denseCompact ? Theme.fontSizeXs : Theme.fontSizeSm
        font.underline: row.valueEditable

        MouseArea {
            enabled: row.valueEditable && row.enabled
            anchors.centerIn: parent
            width: Math.max(parent.width, Theme.androidMinTouchTarget)
            height: row.denseCompact ? 32 : Theme.androidMinTouchTarget
            onClicked: {
                row.editing = true
                valueEditor.text = valueEditor.format(row.editValue)
                valueEditor.forceActiveFocus()
                valueEditor.selectAll()
            }
        }
    }

    ThemedNumberField {
        id: valueEditor
        visible: row.editing
        anchors.right: valueLabel.right
        y: (row.height - height) / 2
        width: Math.max(valueLabel.width, row.denseCompact ? 72 : 88)
        value: row.editValue
        from: row.editFrom
        to: row.editTo
        step: row.editStep
        decimals: row.editDecimals
        unit: row.editUnit
        onEdited: v => row.valueEdited(v)
        Connections {
            target: valueEditor
            function onEditingFinished() { row.editing = false }
            function onActiveFocusChanged() { if (!valueEditor.activeFocus) row.editing = false }
        }
    }

    IconButton {
        id: resetButton
        visible: row.resettable
        anchors.right: parent.right
        y: row.singleLine ? (row.height - height) / 2 : (header.height - height) / 2
        buttonSize: row.denseCompact ? 20 : Theme.androidIconButtonVisual
        iconSize: row.denseCompact ? 12 : Theme.iconSizeBase
        glyph: Theme.icons.reset
        enabled: row.resetEnabled
        tooltip: row.resetTooltip
        onClicked: row.resetRequested()
    }

    ThemedSlider {
        id: slider
        x: row.singleLine ? (row.denseCompact ? 58 : row.labelWidth) : 0
        y: row.singleLine ? (row.height - height) / 2 : header.height
        width: row.singleLine
               ? Math.max(24, row.width - x - valueLabel.width
                          - (resetButton.visible ? resetButton.width + (row.denseCompact ? 4 : 0) : 0)
                          - (row.denseCompact ? 4 : Theme.spacingSm))
               : row.width
        height: row.denseCompact ? 24 : Theme.androidControlHeight
        containmentMask: sliderHit
        Item {
            id: sliderHit
            anchors.fill: parent
            anchors.topMargin: -Math.max(0, ((row.denseCompact ? 32 : Theme.androidMinTouchTarget) - slider.height) / 2)
            anchors.bottomMargin: anchors.topMargin
        }
        from: row.from
        to: row.to
        stepSize: row.stepSize
        label: row.label
        lockWhilePlaying: row.lockWhilePlaying
        valueFormatter: row.valueFormatter
        Binding on value {
            when: !slider.pressed
            value: row.value
        }
        onPressedChanged: {
            if (pressed)
                row.dragBegan()
            else
                row.dragEnded()
        }
        onMoved: row.moved(value)
    }
}
