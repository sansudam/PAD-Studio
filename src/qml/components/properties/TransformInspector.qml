import QtQuick
import QtQuick.Controls.Basic
import Drift
Item {
    id: root

    property int clipDataRevision: 0
    readonly property clipView clipData: {
        Reactive.dependsOn(clipDataRevision)
        return EditorState.selectedClipData
    }
    readonly property bool hasSelection: clipData.id !== ""
    readonly property string clipKind: hasSelection ? clipData.kind : ""
    // A model clip is always a 3D layer: its rect is the model's bounding-box front face.
    readonly property bool isModel3d: clipKind === "model3d"
    readonly property bool isTransformLayer: clipKind === "adjustment"
                                             && clipData.adjustmentKind === "transform"
    readonly property bool supportsMotionBlur: hasSelection && clipKind !== "audio" && clipKind !== "model3d"
                                               && !isTransformLayer
                                               && !(clipKind === "adjustment" && clipData.adjustmentKind === "camera")
    readonly property bool supportsIgnoreCamera: hasSelection && clipKind !== "audio" && clipKind !== "adjustment"
    // The transform clips over this one, innermost first; the nearest names its frame.
    readonly property list<transformParentRef> transformParents: hasSelection ? clipData.transformParents : []
    readonly property string parentName: transformParents.length > 0
                                         ? (transformParents[0].name || qsTr("Transform")) : ""
    readonly property int canvasW: {
        return Math.max(1, EditorState.projectFile.projectWidth)
    }
    readonly property int canvasH: {
        return Math.max(1, EditorState.projectFile.projectHeight)
    }

    readonly property var propOpacity: { "key": "opacity", "label": qsTr("Opacity"), "def": 1.0, "decimals": 2 }
    readonly property real frameW: hasSelection && clipData.frameW > 0 ? clipData.frameW : canvasW
    readonly property real frameH: hasSelection && clipData.frameH > 0 ? clipData.frameH : canvasH
    readonly property var propX: { "key": "positionX", "label": "X", "def": root.canvasW / 2, "decimals": 0 }
    readonly property var propY: { "key": "positionY", "label": "Y", "def": root.canvasH / 2, "decimals": 0 }
    readonly property var propWidth: { "key": "scaleX", "label": qsTr("Width"), "def": 1.0, "decimals": 0 }
    readonly property var propHeight: { "key": "scaleY", "label": qsTr("Height"), "def": 1.0, "decimals": 0 }
    readonly property var propRotation: ({ "key": "rotation",
                                           "label": clipData.layer3d ? qsTr("Rotation Z") : qsTr("Rotation"),
                                           "def": 0.0, "decimals": 1 })

    // Link X and Y keyframes and motion curves together for synchronized 2D paths
    property bool positionLinked: EditorState.positionLinked
    onPositionLinkedChanged: {
        if (EditorState.positionLinked !== positionLinked)
            EditorState.positionLinked = positionLinked
    }

    // One slider that scales width and height together about the box centre; the link button
    // swaps it for the separate Width/Height rows.
    property bool sizeLinked: EditorState.sizeLinked
    readonly property bool isText: clipKind === "text" || clipKind === "subtitle"

    // 100% is the clip's fit size. With a squished clip the slider shows the X scale and a drag
    // multiplies both axes by the same factor.
    property int liveRevision: 0
    readonly property real scaleAtPlayhead: {
        Reactive.dependsOn(clipDataRevision)
        Reactive.dependsOn(liveRevision)
        if (!hasSelection)
            return 1
        return transformAt("scaleX", 1)
    }

    // Scale is presented as a single control, but the project stores its animation as two
    // independent scaleX/scaleY curves. Keep the navigation and add/remove button in sync
    // with either curve, including clips that were keyed while the dimensions were unlinked.
    readonly property list<keyframePointView> scaleWidthKeys: clipData.keyframes.scaleX.points
    readonly property list<keyframePointView> scaleHeightKeys: clipData.keyframes.scaleY.points
    readonly property var scaleKeyTimes: {
        const times = [...scaleWidthKeys, ...scaleHeightKeys].map(k => Number(k.seconds)).filter(t => isFinite(t))
        times.sort((a, b) => a - b)
        return times.filter((t, i) => i === 0 || t - times[i - 1] > 1 / 30)
    }
    readonly property bool hasPreviousScaleKey: {
        const t = EditorState.inspectorPlayheadSeconds
        return scaleKeyTimes.some(k => k < t - 1 / 30)
    }
    readonly property bool hasNextScaleKey: {
        const t = EditorState.inspectorPlayheadSeconds
        return scaleKeyTimes.some(k => k > t + 1 / 30)
    }

    function moveToScaleKey(previous) {
        const t = EditorState.playheadSeconds
        const candidates = scaleKeyTimes.filter(k => previous ? k < t - 1 / 30 : k > t + 1 / 30)
        if (candidates.length > 0)
            EditorState.playheadSeconds = previous ? candidates[candidates.length - 1] : candidates[0]
        EditorState.showKeyframeGraphProperty("scaleX")
    }

    property var scaleDragStart: null
    function transformAt(key, def) {
        return EditorState.propertyValueAt(EditorState.selectedTrack, EditorState.selectedClip,
                                           key, EditorState.inspectorPlayheadSeconds, def)
    }

    function keyedAtPlayhead(points) {
        const t = EditorState.inspectorPlayheadSeconds
        return points.some(p => Math.abs(p.seconds - t) <= EditorState.keyframeToleranceSeconds)
    }

    readonly property bool widthKeyed: keyedAtPlayhead(clipData.keyframes.scaleX.points)
    readonly property bool heightKeyed: keyedAtPlayhead(clipData.keyframes.scaleY.points)

    function beginScaleDrag() {
        scaleDragStart = {
            "scaleX": transformAt("scaleX", 1),
            "scaleY": transformAt("scaleY", 1)
        }
    }

    function applyScale(scale) {
        const s = scaleDragStart
        if (!s || s.scaleX === 0)
            return
        EditorState.previewSetClipScale(EditorState.selectedTrack, EditorState.selectedClip,
                                        scale, scale * s.scaleY / s.scaleX)
    }

    property bool compact: false
    readonly property bool dense: compact && !Theme.phone

    height: contentCol.height
    implicitHeight: contentCol.height

    function refreshFields() {}

    Connections {
        target: EditorState
        function onSelectionChanged() { root.clipDataRevision++ }
        function onSelectedClipDataChanged() { root.clipDataRevision++ }
        function onTracksChanged() { root.clipDataRevision++ }
        function onClipPropertiesPreviewed(trackIndex, clipIndex, keys) {
            if (!scaleSlider.pressed && (keys.indexOf("scaleX") >= 0 || keys.indexOf("scaleY") >= 0))
                root.liveRevision++
        }
    }

    Column {
        id: contentCol
        width: root.width
        spacing: root.dense ? 4 : Theme.spacingXl

        Column {
            width: root.width
            spacing: root.dense ? 3 : 10

            TransformLayerCard {
                visible: root.isTransformLayer
                width: parent.width
                clipData: root.clipData
            }

            Row {
                visible: root.transformParents.length > 0 && !root.isTransformLayer
                width: parent.width
                spacing: Theme.spacingMd

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - selectParentButton.width - parent.spacing
                    wrapMode: Text.WordWrap
                    text: qsTr("Also moved by %1").arg(root.parentName)
                    color: Theme.c.transformInspector.accent
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeXs
                }
                ThemedButton {
                    id: selectParentButton
                    text: qsTr("Select")
                    onClicked: EditorState.selectTransformParent()
                }
            }

            Text {
                visible: !Theme.phone && !root.dense
                width: parent.width
                wrapMode: Text.WordWrap
                text: Theme.touchInput ? qsTr("Move the playhead, set a value, then tap the diamond to keyframe it. Record keyframes does this as you drag.")
                                     : qsTr("Move to a time, set a value, then click the diamond to add a keyframe. With Record keyframes on, dragging a slider or the preview also creates them.")
                color: Theme.c.transformInspector.foregroundMuted
                font.family: Theme.fontFamily
                font.pixelSize: Theme.touchInput ? Theme.fontSizeSm : Theme.fontSizeXs
            }
            Row {
                width: parent.width
                spacing: root.dense ? 4 : Theme.spacingMd
                ThemedChip {
                    id: autoKeyChip
                    chipHeight: root.dense ? 24 : Theme.controlHeightSm
                    text: qsTr("Record keyframes")
                    neonColor: root.dense ? "#FACC15" : "transparent"
                    selected: EditorState.recordKeyframes
                    onClicked: EditorState.recordKeyframes = !EditorState.recordKeyframes
                }
                Item {
                    visible: Theme.phone
                    width: parent.width - autoKeyChip.width - infoButton.width - parent.spacing * 2
                    height: 1
                }
                AndroidInfoButton {
                    id: infoButton
                    anchors.verticalCenter: parent.verticalCenter
                    hint: qsTr("Move the playhead, set a value, then tap the diamond to keyframe it. Record keyframes does this as you drag.")
                }
            }
            Item {
                visible: !Theme.phone
                width: parent.width
                height: root.dense ? 24 : posLinkButton.height
                Rectangle {
                    visible: root.dense
                    anchors.fill: parent
                    radius: Theme.radiusSm
                    color: Theme.panelAccent
                    border.width: 1
                    border.color: Qt.lighter(Theme.panelBorder, 1.25)
                }
                SearchAnchor {
                    searchId: "transform-position"
                    title: qsTr("Position")
                    keywords: "move x y"
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: root.dense ? 6 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.positionLinked ? qsTr("Position (px, linked)") : qsTr("Position (px)")
                    color: root.dense ? Qt.lighter("#F5B942", 1.25)
                                      : (Theme.touchInput ? Theme.c.transformInspector.foreground : Theme.c.transformInspector.foregroundMuted)
                    font.family: Theme.fontFamily
                    font.pixelSize: (Theme.touchInput && !root.dense) ? Theme.fontSizeSm : Theme.fontSizeXs
                    font.weight: Font.Medium
                }

                IconButton {
                    id: posResetButton
                    anchors.right: posLinkButton.left
                    anchors.rightMargin: root.dense ? 4 : 2
                    anchors.verticalCenter: parent.verticalCenter
                    buttonSize: root.dense ? 20 : (Theme.touchInput ? Theme.androidMinTouchTarget : 24)
                    iconSize: root.dense ? 12 : (Theme.touchInput ? Theme.iconSizeBase : 14)
                    glyph: Theme.icons.reset
                    tooltip: qsTr("Reset position")
                    onClicked: EditorState.resetClipTransformGroup(
                                   EditorState.selectedTrack, EditorState.selectedClip, "position")
                }

                IconButton {
                    id: posLinkButton
                    anchors.right: parent.right
                    anchors.rightMargin: root.dense ? 4 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    buttonSize: root.dense ? 22 : (Theme.touchInput ? Theme.androidMinTouchTarget : 24)
                    iconSize: root.dense ? 12 : (Theme.touchInput ? Theme.iconSizeBase : 14)
                    glyph: root.positionLinked ? Theme.icons.linkTwo : Theme.icons.unlink
                    active: root.positionLinked
                    tooltip: root.positionLinked ? qsTr("Separate X and Y keyframes")
                                                 : qsTr("Link X and Y keyframes and motion curves")
                    onClicked: root.positionLinked = !root.positionLinked
                }
            }

            Text {
                visible: root.transformParents.length > 0 && !root.isTransformLayer
                width: parent.width
                wrapMode: Text.WordWrap
                text: qsTr("Measured inside %1's frame").arg(root.parentName)
                color: Theme.c.transformInspector.foregroundMuted
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
            }

            PropertyKeyframeRow {
                width: parent.width
                propDef: root.propX
                keyframeList: root.clipData.keyframes.positionX.points
                linkedPropKey: root.positionLinked ? "positionY" : ""
                compactLabelWidth: root.dense ? 54 : -1
                accentColor: root.dense ? "#F87171" : "transparent"
                neonBox: root.dense
                useSlider: true
                sliderFrom: -root.canvasW
                sliderTo: root.canvasW * 2
                unit: "px"
                IconButton {
                    visible: Theme.phone
                    glyph: root.positionLinked ? Theme.icons.linkTwo : Theme.icons.unlink
                    active: root.positionLinked
                    iconSize: Theme.iconSizeBase
                    Accessible.name: root.positionLinked ? qsTr("Separate X and Y keyframes")
                                                         : qsTr("Link X and Y keyframes and motion curves")
                    onClicked: root.positionLinked = !root.positionLinked
                }
            }
            PropertyKeyframeRow {
                width: parent.width
                propDef: root.propY
                keyframeList: root.clipData.keyframes.positionY.points
                linkedPropKey: root.positionLinked ? "positionX" : ""
                compactLabelWidth: root.dense ? 54 : -1
                accentColor: root.dense ? "#34D399" : "transparent"
                neonBox: root.dense
                resetGroup: Theme.phone ? "position" : ""
                useSlider: true
                sliderFrom: -root.canvasH
                sliderTo: root.canvasH * 2
                unit: "px"
            }

            WorkspaceLink {
                readonly property list<keyframePointView> keys: root.clipData.keyframes.positionX.points
                active: keys.length >= 2 && root.clipData.id !== ""
                label: qsTr("Follow an object…")
                target: ({ panel: "tracking", followerId: root.clipData.id })
            }

            Item {
                visible: !(Theme.phone && root.sizeLinked)
                width: parent.width
                height: root.dense ? 24 : sizeLinkButton.height
                Rectangle {
                    visible: root.dense
                    anchors.fill: parent
                    radius: Theme.radiusSm
                    color: Theme.panelAccent
                    border.width: 1
                    border.color: Qt.lighter(Theme.panelBorder, 1.25)
                }
                SearchAnchor {
                    searchId: "transform-scale"
                    title: qsTr("Scale")
                    keywords: "size zoom resize ken burns slow zoom"
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: root.dense ? 6 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.sizeLinked ? qsTr("Scale") : qsTr("Size (px)")
                    color: root.dense ? Qt.lighter("#60A5FA", 1.25)
                                      : (Theme.touchInput ? Theme.c.transformInspector.foreground : Theme.c.transformInspector.foregroundMuted)
                    font.family: Theme.fontFamily
                    font.pixelSize: (Theme.touchInput && !root.dense) ? Theme.fontSizeSm : Theme.fontSizeXs
                    font.weight: Font.Medium
                }

                Text {
                    visible: Theme.touchInput && !root.dense && root.sizeLinked
                    anchors.right: sizeResetButton.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: Math.round((scaleSliderPhone.pressed ? scaleSliderPhone.value : root.scaleAtPlayhead) * 100) + "%"
                    color: Theme.c.transformInspector.foreground
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSm
                }

                IconButton {
                    id: sizeResetButton
                    visible: !(root.dense && root.sizeLinked)
                    anchors.right: sizeLinkButton.left
                    anchors.rightMargin: root.dense ? 4 : 2
                    anchors.verticalCenter: parent.verticalCenter
                    buttonSize: root.dense ? 20 : (Theme.touchInput ? Theme.androidMinTouchTarget : 24)
                    iconSize: root.dense ? 12 : (Theme.touchInput ? Theme.iconSizeBase : 14)
                    glyph: Theme.icons.reset
                    tooltip: qsTr("Reset size")
                    onClicked: EditorState.resetClipTransformGroup(
                                   EditorState.selectedTrack, EditorState.selectedClip, "size")
                }

                IconButton {
                    id: sizeLinkButton
                    anchors.right: parent.right
                    anchors.rightMargin: root.dense ? 4 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    buttonSize: root.dense ? 22 : (Theme.touchInput ? Theme.androidMinTouchTarget : 24)
                    iconSize: root.dense ? 12 : (Theme.touchInput ? Theme.iconSizeBase : 14)
                    glyph: root.sizeLinked ? Theme.icons.linkTwo : Theme.icons.unlink
                    active: root.sizeLinked
                    tooltip: root.sizeLinked ? qsTr("Edit width and height separately")
                                             : qsTr("Scale width and height together")
                    onClicked: EditorState.sizeLinked = !EditorState.sizeLinked
                }
            }

            InlineTip {
                tipId: "transform.scaleKeyframes"
                shown: !EditorState.recordKeyframes && !root.dense
                text: qsTr("To animate Scale, move to a time and change it. Record keyframes adds the keyframes for you.")
                actionText: qsTr("Turn on Record keyframes")
                onActionTriggered: EditorState.recordKeyframes = true
            }

            Item {
                visible: root.sizeLinked && (!Theme.touchInput || root.dense)
                width: parent.width
                height: root.dense ? 28 : zoomRow.implicitHeight

                Rectangle {
                    visible: root.dense
                    anchors.fill: parent
                    radius: Theme.radiusSm
                    color: Theme.panelAccent
                    border.width: 1
                    border.color: Qt.lighter(Theme.panelBorder, 1.25)
                }

                Row {
                    id: zoomRow
                    x: root.dense ? 6 : 0
                    width: parent.width - (root.dense ? 12 : 0)
                    height: root.dense ? 24 : implicitHeight
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Text {
                        id: zoomLabel
                        visible: root.dense
                        width: 54
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Zoom")
                        color: Qt.lighter("#60A5FA", 1.2)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeXs
                    }

                    IconButton {
                        id: scalePrevKey
                        visible: !root.dense || root.scaleKeyTimes.length > 0
                        buttonSize: root.dense ? 18 : 20
                        iconSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: Theme.icons.chevronLeft
                        enabled: root.hasPreviousScaleKey
                        tooltip: qsTr("Previous scale keyframe")
                        onClicked: root.moveToScaleKey(true)
                    }

                    IconButton {
                        id: scaleNextKey
                        visible: !root.dense || root.scaleKeyTimes.length > 0
                        buttonSize: root.dense ? 18 : 20
                        iconSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: Theme.icons.chevronRight
                        enabled: root.hasNextScaleKey
                        tooltip: qsTr("Next scale keyframe")
                        onClicked: root.moveToScaleKey(false)
                    }

                    IconButton {
                        id: scaleClearKeys
                        visible: !root.dense || root.scaleKeyTimes.length > 0
                        buttonSize: root.dense ? 18 : 20
                        iconSize: 11
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: Theme.icons.trash
                        enabled: root.scaleKeyTimes.length > 0
                        tooltip: qsTr("Clear all scale keyframes, keeping the current scale")
                        onClicked: EditorState.keyframes.clearProperties(
                                       EditorState.selectedTrack, EditorState.selectedClip,
                                       ["scaleX", "scaleY"])
                    }

                    ThemedSlider {
                        id: scaleSlider
                        lockWhilePlaying: true
                        label: qsTr("Scale")
                        height: root.dense ? 24 : implicitHeight
                        readonly property real nonSliderWidth:
                            (zoomLabel.visible ? zoomLabel.width + parent.spacing : 0)
                            + (scalePrevKey.visible ? scalePrevKey.width + scaleNextKey.width + scaleClearKeys.width + parent.spacing * 3 : 0)
                            + scaleReadout.width + parent.spacing
                            + (scaleResetSlot.visible ? scaleResetSlot.width + parent.spacing : 0)
                            + scaleKey.width + parent.spacing
                        width: Math.max(24, parent.width - nonSliderWidth)
                        anchors.verticalCenter: parent.verticalCenter
                        from: 0.05
                        to: 4
                        value: 1.0
                        valueFormatter: function (v) { return Math.round(v * 100) + "%" }
                        // Subtle 100% detent indicator on the track so default scale is unmistakable.
                        Rectangle {
                            x: scaleSlider.leftPadding + ((1.0 - scaleSlider.from) / (scaleSlider.to - scaleSlider.from)) * scaleSlider.availableWidth - 1
                            anchors.verticalCenter: parent.verticalCenter
                            width: 2
                            height: 10
                            radius: 1
                            color: Qt.lighter("#F5B942", 1.2)
                            opacity: 0.55
                            z: -1
                        }
                        Binding on value {
                            when: !scaleSlider.pressed
                            value: root.scaleAtPlayhead
                        }
                        onPressedChanged: {
                            if (pressed) {
                                root.beginScaleDrag()
                                EditorState.beginPreviewDrag(qsTr("Scale clip"))
                            } else {
                                EditorState.commitPreviewDrag()
                            }
                        }
                        onMoved: root.applyScale(value)
                    }

                    Text {
                        id: scaleReadout
                        width: 48
                        rightPadding: root.dense ? 4 : 0
                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: Text.AlignRight
                        text: Math.round((scaleSlider.pressed ? scaleSlider.value : root.scaleAtPlayhead) * 100) + "%"
                        color: root.dense ? Qt.lighter("#60A5FA", 1.25) : Theme.c.transformInspector.foreground
                        font.family: Theme.monoFontFamily
                        font.pixelSize: root.dense ? Theme.fontSizeXs : Theme.fontSizeSm
                        TapHandler {
                            onDoubleTapped: EditorState.resetClipTransformGroup(
                                                EditorState.selectedTrack, EditorState.selectedClip, "size")
                        }
                    }

                    Item {
                        id: scaleResetSlot
                        visible: root.dense
                        width: root.dense ? 20 : 0
                        height: root.dense ? 20 : 0
                        anchors.verticalCenter: parent.verticalCenter

                        IconButton {
                            anchors.centerIn: parent
                            buttonSize: 20
                            iconSize: 12
                            glyph: Theme.icons.reset
                            tooltip: qsTr("Reset size")
                            Accessible.name: qsTr("Reset size")
                            onClicked: EditorState.resetClipTransformGroup(
                                           EditorState.selectedTrack, EditorState.selectedClip, "size")
                        }
                    }

                    Item {
                        id: scaleKey
                        anchors.verticalCenter: parent.verticalCenter
                        width: root.dense ? 22 : 24
                        height: root.dense ? 22 : 24
                        readonly property bool animated: root.scaleKeyTimes.length > 0
                        readonly property bool active: root.widthKeyed && root.heightKeyed
                        // Half-ghosted when only one of the two axes has a key here.
                        opacity: root.widthKeyed !== root.heightKeyed ? 0.5 : 1

                        Rectangle {
                            anchors.centerIn: parent
                            width: 9
                            height: 9
                            rotation: 45
                            radius: Theme.c.channelKeyButton.radius
                            color: scaleKey.active ? Theme.c.channelKeyButton.backgroundSelected : "transparent"
                            border.width: Theme.c.channelKeyButton.borderWidth
                            border.color: scaleKey.animated ? Theme.c.channelKeyButton.border : Theme.c.channelKeyButton.borderMuted
                            opacity: scaleKey.animated && !scaleKey.active ? 0.6 : 1
                        }

                        ThemedToolTip {
                            visible: scaleKeyHover.hovered
                            text: scaleKey.active ? qsTr("Remove scale keyframe") : qsTr("Add scale keyframe")
                        }

                        HoverHandler {
                            id: scaleKeyHover
                            cursorShape: Qt.PointingHandCursor
                        }

                        TapHandler {
                            onTapped: {
                                if (scaleKey.active) {
                                    EditorState.keyframes.removeKeysAt(EditorState.selectedTrack, EditorState.selectedClip,
                                                                       ["scaleX", "scaleY"], EditorState.inspectorPlayheadSeconds)
                                } else {
                                    EditorState.keyframes.addKeysAt(EditorState.selectedTrack, EditorState.selectedClip,
                                                                    ["scaleX", "scaleY"], EditorState.inspectorPlayheadSeconds)
                                }
                            }
                        }
                    }
                }
            }

            Row {
                visible: root.sizeLinked && Theme.touchInput && !root.dense
                width: parent.width
                spacing: 0

                IconButton {
                    visible: root.scaleKeyTimes.length > 0
                    buttonSize: Theme.androidMinTouchTarget - Theme.spacingMd
                    iconSize: Theme.iconSizeBase
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: Theme.icons.chevronLeft
                    enabled: root.hasPreviousScaleKey
                    onClicked: root.moveToScaleKey(true)
                    Accessible.name: qsTr("Previous scale keyframe")
                }

                IconButton {
                    buttonSize: Theme.androidMinTouchTarget
                    iconSize: Theme.iconSizeLg
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: root.widthKeyed !== root.heightKeyed ? 0.5 : 1
                    glyph: root.widthKeyed && root.heightKeyed ? Theme.icons.diamondMinus : Theme.icons.diamondPlus
                    active: root.widthKeyed && root.heightKeyed
                    Accessible.name: active ? qsTr("Remove scale keyframe") : qsTr("Add scale keyframe")
                    onClicked: {
                        if (active)
                            EditorState.keyframes.removeKeysAt(EditorState.selectedTrack, EditorState.selectedClip,
                                                               ["scaleX", "scaleY"], EditorState.inspectorPlayheadSeconds)
                        else
                            EditorState.keyframes.addKeysAt(EditorState.selectedTrack, EditorState.selectedClip,
                                                            ["scaleX", "scaleY"], EditorState.inspectorPlayheadSeconds)
                    }
                }

                IconButton {
                    visible: root.scaleKeyTimes.length > 0
                    buttonSize: Theme.androidMinTouchTarget - Theme.spacingMd
                    iconSize: Theme.iconSizeBase
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: Theme.icons.chevronRight
                    enabled: root.hasNextScaleKey
                    onClicked: root.moveToScaleKey(false)
                    Accessible.name: qsTr("Next scale keyframe")
                }

                Text {
                    visible: Theme.phone
                    width: visible ? Theme.phoneLabelWidth + 12 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 6
                    text: qsTr("Scale")
                    color: Theme.c.transformInspector.foreground
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSm
                }
                ThemedSlider {
                    id: scaleSliderPhone
                    lockWhilePlaying: true
                    label: qsTr("Scale")
                    width: parent.width - x - (clearScaleKeys.visible ? clearScaleKeys.width : 0)
                           - (Theme.phone ? phoneScaleTail.width : 0)
                    height: Theme.phone ? Theme.androidControlHeight : Theme.androidRowHeight
                    anchors.verticalCenter: parent.verticalCenter
                    from: 0.05
                    to: 4
                    value: 1.0
                    valueFormatter: function (v) { return Math.round(v * 100) + "%" }
                    Binding on value {
                        when: !scaleSliderPhone.pressed
                        value: root.scaleAtPlayhead
                    }
                    onPressedChanged: {
                        if (pressed) {
                            root.beginScaleDrag()
                            EditorState.beginPreviewDrag(qsTr("Scale clip"))
                        } else {
                            EditorState.commitPreviewDrag()
                        }
                    }
                    onMoved: root.applyScale(value)
                }

                Row {
                    id: phoneScaleTail
                    visible: Theme.phone
                    width: visible ? implicitWidth : 0
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48
                        horizontalAlignment: Text.AlignRight
                        rightPadding: Theme.spacingSm
                        text: Math.round((scaleSliderPhone.pressed ? scaleSliderPhone.value : root.scaleAtPlayhead) * 100) + "%"
                        color: Theme.c.transformInspector.foreground
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSm
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: Theme.icons.reset
                        iconSize: Theme.iconSizeBase
                        Accessible.name: qsTr("Reset size")
                        onClicked: EditorState.resetClipTransformGroup(
                                       EditorState.selectedTrack, EditorState.selectedClip, "size")
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: Theme.icons.linkTwo
                        active: true
                        iconSize: Theme.iconSizeBase
                        Accessible.name: qsTr("Edit width and height separately")
                        onClicked: EditorState.sizeLinked = false
                    }
                }
                IconButton {
                    id: clearScaleKeys
                    visible: root.scaleKeyTimes.length > 0
                    buttonSize: Theme.androidMinTouchTarget - Theme.spacingMd
                    iconSize: Theme.iconSizeBase
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: Theme.icons.trash
                    Accessible.name: qsTr("Clear all scale keyframes, keeping the current scale")
                    onClicked: EditorState.keyframes.clearProperties(
                                   EditorState.selectedTrack, EditorState.selectedClip,
                                   ["scaleX", "scaleY"])
                }
            }

            PropertyKeyframeRow {
                visible: !root.sizeLinked
                width: parent.width
                propDef: root.propWidth
                keyframeList: root.clipData.keyframes.scaleX.points
                compactLabelWidth: root.dense ? 54 : -1
                accentColor: root.dense ? "#38BDF8" : "transparent"
                neonBox: root.dense
                useSlider: true
                displayFactor: root.frameW
                sliderFrom: 1 / root.frameW
                sliderTo: Math.max(root.canvasW * 2, 2) / root.frameW
                unit: "px"
            }
            PropertyKeyframeRow {
                visible: !root.sizeLinked
                width: parent.width
                propDef: root.propHeight
                keyframeList: root.clipData.keyframes.scaleY.points
                compactLabelWidth: root.dense ? 54 : -1
                accentColor: root.dense ? "#60A5FA" : "transparent"
                neonBox: root.dense
                useSlider: true
                displayFactor: root.frameH
                sliderFrom: 1 / root.frameH
                sliderTo: Math.max(root.canvasH * 2, 2) / root.frameH
                unit: "px"
            }

            Item {
                visible: !Theme.touchInput && !root.dense
                width: parent.width
                height: rotationResetButton.height

                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Opacity & rotation")
                    color: Theme.touchInput ? Theme.c.transformInspector.foreground : Theme.c.transformInspector.foregroundMuted
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.touchInput ? Theme.fontSizeSm : Theme.fontSizeXs
                    font.weight: Font.Medium
                }

                IconButton {
                    id: opacityResetButton
                    anchors.right: rotationResetButton.left
                    anchors.rightMargin: Theme.touchInput ? 0 : 4
                    anchors.verticalCenter: parent.verticalCenter
                    buttonSize: Theme.touchInput ? Theme.androidMinTouchTarget : 24
                    iconSize: Theme.touchInput ? Theme.iconSizeBase : 14
                    glyph: Theme.icons.reset
                    tooltip: qsTr("Reset opacity")
                    onClicked: EditorState.resetClipTransformGroup(
                                   EditorState.selectedTrack, EditorState.selectedClip, "opacity")
                }

                IconButton {
                    id: rotationResetButton
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.touchInput ? 0 : 4
                    anchors.verticalCenter: parent.verticalCenter
                    buttonSize: Theme.touchInput ? Theme.androidMinTouchTarget : 24
                    iconSize: Theme.touchInput ? Theme.iconSizeBase : 14
                    glyph: Theme.icons.reset
                    tooltip: qsTr("Reset rotation")
                    onClicked: EditorState.resetClipTransformGroup(
                                   EditorState.selectedTrack, EditorState.selectedClip, "rotation")
                }
            }

            SearchAnchor {
                searchId: "transform-opacity"
                title: qsTr("Opacity")
                keywords: "transparency alpha fade"
                target: transformOpacityRow
            }
            PropertyKeyframeRow {
                id: transformOpacityRow
                width: parent.width
                propDef: root.propOpacity
                resetGroup: "opacity"
                compactLabelWidth: root.dense ? 54 : -1
                accentColor: root.dense ? "#22D3EE" : "transparent"
                neonBox: root.dense
                keyframeList: root.clipData.keyframes.opacity.points
                useSlider: true
                sliderFrom: 0
                sliderTo: 1
                percent: true
            }

            SearchAnchor {
                searchId: "transform-rotation"
                title: qsTr("Rotation")
                keywords: "angle rotate 90 rotation z"
                target: transformRotationRow
            }
            PropertyKeyframeRow {
                id: transformRotationRow
                width: parent.width
                propDef: root.propRotation
                resetGroup: "rotation"
                compactLabelWidth: root.dense ? 54 : -1
                accentColor: root.dense ? "#C084FC" : "transparent"
                neonBox: root.dense
                keyframeList: root.clipData.keyframes.rotation.points
                useSlider: true
                turns: true
                sliderFrom: -180
                sliderTo: 180
                unit: "°"
            }

            Item {
                width: parent.width
                height: root.dense ? Math.max(28, rotateInnerRow.implicitHeight + 6) : rotateInnerRow.implicitHeight

                Rectangle {
                    visible: root.dense
                    anchors.fill: parent
                    radius: Theme.radiusSm
                    color: Theme.panelAccent
                    border.width: 1
                    border.color: Qt.lighter(Theme.panelBorder, 1.25)
                }

                Row {
                    id: rotateInnerRow
                    x: root.dense ? 6 : 0
                    width: parent.width - (root.dense ? 12 : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Text {
                        width: root.dense ? 54 : implicitWidth
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.dense ? qsTr("Rotate") : qsTr("Rotate 90°")
                        color: root.dense ? Qt.lighter("#FBBF24", 1.2)
                                          : (Theme.touchInput ? Theme.c.transformInspector.foreground : Theme.c.transformInspector.foregroundMuted)
                        font.family: Theme.fontFamily
                        font.pixelSize: (Theme.touchInput && !root.dense) ? Theme.fontSizeSm : Theme.fontSizeXs
                        font.weight: Font.Medium
                    }

                    Flow {
                        width: Math.max(80, parent.width - (root.dense ? 58 : 76))
                        spacing: 4
                        Repeater {
                            // Plain ints avoid JS-object model role quirks (e.g. "value").
                            model: [0, 90, 180, -90]
                            delegate: ThemedChip {
                                required property int modelData
                                chipHeight: root.dense ? 22 : Theme.controlHeightSm
                                horizontalPadding: root.dense ? 8 : Theme.spacingLg
                                neonColor: root.dense ? "#FBBF24" : "transparent"
                                text: modelData + "°"
                                // Any turn of the chip's angle: the chip keeps the turn count.
                                selected: {
                                    const off = ((EditorState.selectedClipRotationAtPlayhead - modelData) % 360 + 360) % 360
                                    return off < 0.5 || off > 359.5
                                }
                                onClicked: EditorState.setClipRotationSnap(
                                               EditorState.selectedTrack, EditorState.selectedClip,
                                               modelData)
                            }
                        }
                    }
                }
            }

            Item {
                width: parent.width
                height: root.dense ? Math.max(28, flipInnerRow.implicitHeight + 6) : flipInnerRow.implicitHeight

                Rectangle {
                    visible: root.dense
                    anchors.fill: parent
                    radius: Theme.radiusSm
                    color: Theme.panelAccent
                    border.width: 1
                    border.color: Qt.lighter(Theme.panelBorder, 1.25)
                }

                Row {
                    id: flipInnerRow
                    x: root.dense ? 6 : 0
                    width: parent.width - (root.dense ? 12 : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Text {
                        width: root.dense ? 54 : implicitWidth
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Flip")
                        SearchAnchor {
                            searchId: "transform-flip"
                            title: qsTr("Flip")
                            keywords: "mirror horizontal vertical"
                        }
                        color: root.dense ? Qt.lighter("#F472B6", 1.2)
                                          : (Theme.touchInput ? Theme.c.transformInspector.foreground : Theme.c.transformInspector.foregroundMuted)
                        font.family: Theme.fontFamily
                        font.pixelSize: (Theme.touchInput && !root.dense) ? Theme.fontSizeSm : Theme.fontSizeXs
                        font.weight: Font.Medium
                    }

                    Flow {
                        width: Math.max(80, parent.width - (root.dense ? 58 : 40))
                        spacing: 4
                        ThemedChip {
                            chipHeight: root.dense ? 22 : Theme.controlHeightSm
                            horizontalPadding: root.dense ? 8 : Theme.spacingLg
                            neonColor: root.dense ? "#F472B6" : "transparent"
                            text: qsTr("Flip H")
                            selected: {
                                Reactive.dependsOn(root.clipDataRevision)
                                return !!root.clipData.flipH
                            }
                            onClicked: EditorState.setClipFlip(
                                           EditorState.selectedTrack, EditorState.selectedClip,
                                           !root.clipData.flipH, !!root.clipData.flipV)
                        }
                        ThemedChip {
                            chipHeight: root.dense ? 22 : Theme.controlHeightSm
                            horizontalPadding: root.dense ? 8 : Theme.spacingLg
                            neonColor: root.dense ? "#F472B6" : "transparent"
                            text: qsTr("Flip V")
                            selected: {
                                Reactive.dependsOn(root.clipDataRevision)
                                return !!root.clipData.flipV
                            }
                            onClicked: EditorState.setClipFlip(
                                           EditorState.selectedTrack, EditorState.selectedClip,
                                           !!root.clipData.flipH, !root.clipData.flipV)
                        }
                    }
                }
            }

            Item {
                visible: !root.isModel3d
                width: parent.width
                height: root.dense ? 28 : layer3dSwitch.implicitHeight

                Rectangle {
                    visible: root.dense
                    anchors.fill: parent
                    radius: Theme.radiusSm
                    color: Theme.panelAccent
                    border.width: 1
                    border.color: Qt.lighter(Theme.panelBorder, 1.25)
                }

                ThemedSwitch {
                    id: layer3dSwitch
                    x: root.dense ? 6 : 0
                    width: parent.width - (root.dense ? 12 : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    neonColor: root.dense ? "#818CF8" : "transparent"
                    text: qsTr("3D layer")
                    tooltip: root.isTransformLayer
                             ? qsTr("Rotate the whole group as one flat card")
                             : qsTr("Rotate the clip in 3D and move it in depth, with 3D grips on the preview. Turning it off flattens the clip again.")
                    // A Binding rather than a plain one: the click itself assigns `checked`, which
                    // would otherwise sever it and leave the switch stale on the next clip.
                    Binding on checked {
                        value: {
                            Reactive.dependsOn(root.clipDataRevision)
                            return root.clipData.layer3d
                        }
                    }
                    onToggled: EditorState.setClipLayer3d(EditorState.selectedTrack,
                                                          EditorState.selectedClip, checked)
                }
            }

            Item {
                visible: root.supportsIgnoreCamera
                width: parent.width
                height: root.dense ? 28 : ignoreCameraSwitch.implicitHeight

                Rectangle {
                    visible: root.dense
                    anchors.fill: parent
                    radius: Theme.radiusSm
                    color: Theme.panelAccent
                    border.width: 1
                    border.color: Qt.lighter(Theme.panelBorder, 1.25)
                }

                ThemedSwitch {
                    id: ignoreCameraSwitch
                    x: root.dense ? 6 : 0
                    width: parent.width - (root.dense ? 12 : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    neonColor: root.dense ? "#38BDF8" : "transparent"
                    text: qsTr("Ignore camera")
                    tooltip: qsTr("Keep this clip fixed on screen while the scene camera moves. Transform layers above it still apply.")
                    SearchAnchor {
                        searchId: "transform-ignore-camera"
                        title: qsTr("Ignore camera")
                        keywords: "scene camera fixed stick screen hud overlay"
                    }
                    Binding on checked {
                        value: {
                            Reactive.dependsOn(root.clipDataRevision)
                            return root.clipData.ignoreCamera
                        }
                    }
                    onToggled: EditorState.setClipIgnoreCamera(EditorState.selectedTrack,
                                                               EditorState.selectedClip, checked)
                }
            }

            WorkspaceLink {
                active: root.clipData.layer3d || root.isModel3d
                label: qsTr("Open 3D workspace ↗")
                target: ({ panel: "viewport3d" })
            }

            Item {
                visible: root.clipKind === "video"
                width: parent.width
                height: root.dense ? Math.max(28, orientInnerRow.implicitHeight + 6) : orientInnerRow.implicitHeight

                Rectangle {
                    visible: root.dense
                    anchors.fill: parent
                    radius: Theme.radiusSm
                    color: Theme.panelAccent
                    border.width: 1
                    border.color: Qt.lighter(Theme.panelBorder, 1.25)
                }

                Row {
                    id: orientInnerRow
                    x: root.dense ? 6 : 0
                    width: parent.width - (root.dense ? 12 : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Text {
                        width: root.dense ? 54 : implicitWidth
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.dense ? qsTr("Orient.") : qsTr("Fix orientation")
                        SearchAnchor {
                            searchId: "transform-fix-orientation"
                            title: qsTr("Fix orientation")
                            keywords: "rotate sideways"
                        }
                        color: root.dense ? Qt.lighter("#2DD4BF", 1.2)
                                          : (Theme.touchInput ? Theme.c.transformInspector.foreground : Theme.c.transformInspector.foregroundMuted)
                        font.family: Theme.fontFamily
                        font.pixelSize: (Theme.touchInput && !root.dense) ? Theme.fontSizeSm : Theme.fontSizeXs
                        font.weight: Font.Medium
                    }

                    Flow {
                        width: Math.max(80, parent.width - (root.dense ? 58 : 96))
                        spacing: 4
                        Repeater {
                            model: [0, 90, 180, 270]
                            delegate: ThemedChip {
                                required property int modelData
                                chipHeight: root.dense ? 22 : Theme.controlHeightSm
                                horizontalPadding: root.dense ? 8 : Theme.spacingLg
                                neonColor: root.dense ? "#2DD4BF" : "transparent"
                                text: modelData + "°"
                                selected: {
                                    Reactive.dependsOn(root.clipDataRevision)
                                    return Number(root.clipData.orientation) === modelData
                                }
                                onClicked: EditorState.setClipOrientation(
                                               EditorState.selectedTrack, EditorState.selectedClip,
                                               modelData)
                            }
                        }
                    }
                }
            }

            Text {
                visible: root.clipKind === "video" && !root.dense
                width: parent.width
                wrapMode: Text.WordWrap
                text: qsTr("Corrects the source's own rotation losslessly — unlike Rotation above, this changes decoding, not just the on-screen box.")
                color: Theme.c.transformInspector.foregroundMuted
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
            }

            Text {
                visible: root.supportsMotionBlur && !root.dense
                text: qsTr("Motion blur")
                SearchAnchor {
                    searchId: "transform-motion-blur"
                    title: qsTr("Motion blur")
                    keywords: "shutter blur movement keyframe"
                }
                color: Theme.touchInput ? Theme.c.transformInspector.foreground : Theme.c.transformInspector.foregroundMuted
                font.family: Theme.fontFamily
                font.pixelSize: Theme.touchInput ? Theme.fontSizeSm : Theme.fontSizeXs
                font.weight: Font.Medium
            }

            Item {
                visible: root.supportsMotionBlur
                width: parent.width
                height: root.dense ? 28 : motionBlurSwitch.implicitHeight

                Rectangle {
                    visible: root.dense
                    anchors.fill: parent
                    radius: Theme.radiusSm
                    color: Theme.panelAccent
                    border.width: 1
                    border.color: Qt.lighter(Theme.panelBorder, 1.25)
                }

                ThemedSwitch {
                    id: motionBlurSwitch
                    x: root.dense ? 6 : 0
                    width: parent.width - (root.dense ? 12 : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    neonColor: root.dense ? "#FB923C" : "transparent"
                    text: qsTr("Motion blur")
                    Binding on checked {
                        value: {
                            Reactive.dependsOn(root.clipDataRevision)
                            return root.clipData.motionBlur
                        }
                    }
                    onToggled: EditorState.setClipMotionBlur(
                                   EditorState.selectedTrack, EditorState.selectedClip, checked,
                                   root.clipData.motionBlurShutter, root.clipData.motionBlurQuality)
                }
            }

            ThemedSlider {
                id: shutterSlider
                visible: root.supportsMotionBlur && root.clipData.motionBlur
                width: parent.width
                label: qsTr("Shutter angle")
                from: 0
                to: 360
                stepSize: 1
                valueFormatter: function (v) { return Math.round(v) + "°" }
                Binding on value {
                    when: !shutterSlider.pressed
                    value: {
                        Reactive.dependsOn(root.clipDataRevision)
                        return root.clipData.motionBlurShutter
                    }
                }
                onPressedChanged: {
                    if (!pressed)
                        EditorState.setClipMotionBlur(
                                    EditorState.selectedTrack, EditorState.selectedClip, true,
                                    value, root.clipData.motionBlurQuality)
                }
            }

            Flow {
                visible: root.supportsMotionBlur && root.clipData.motionBlur
                width: parent.width
                spacing: 6
                Repeater {
                    model: [
                        { "id": "auto", "label": qsTr("Auto") },
                        { "id": "low", "label": qsTr("Low") },
                        { "id": "high", "label": qsTr("High") }
                    ]
                    delegate: ThemedChip {
                        required property var modelData
                        text: modelData.label
                        selected: {
                            Reactive.dependsOn(root.clipDataRevision)
                            return root.clipData.motionBlurQuality === modelData.id
                        }
                        onClicked: EditorState.setClipMotionBlur(
                                       EditorState.selectedTrack, EditorState.selectedClip, true,
                                       root.clipData.motionBlurShutter, modelData.id)
                    }
                }
            }

            Text {
                visible: root.supportsMotionBlur && !root.dense
                width: parent.width
                wrapMode: Text.WordWrap
                text: root.clipKind === "procedural"
                      ? qsTr("Blurs everything that moves in the scene. Shown in exports and while paused, not during playback.")
                      : qsTr("Blurs the clip's keyframed and animated movement. For movement inside the footage, add the Video Motion Blur effect.")
                color: Theme.c.transformInspector.foregroundMuted
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
            }

            ShapeCropSection {
                visible: root.clipKind === "video" || root.clipKind === "image"
                width: parent.width
                accentColor: root.dense ? "#A3E635" : "transparent"
            }

            SearchAnchor {
                searchId: "transform-auto-zoom"
                title: qsTr("Zoom to clicks")
                keywords: "zoom clicks pointer screen recording push in auto"
                target: autoZoomSection
            }
            AutoZoomSection {
                id: autoZoomSection
                width: parent.width
                clipDataRevision: root.clipDataRevision
            }

            SearchAnchor {
                searchId: "transform-fit-frame"
                title: qsTr("Fit to frame")
                keywords: "fit scale canvas letterbox frame size contain"
                target: transformFitButton
            }
            SearchAnchor {
                searchId: "transform-fill-frame"
                title: qsTr("Fill frame")
                keywords: "fill scale canvas crop cover frame size"
                target: transformFillButton
            }
            SearchAnchor {
                searchId: "transform-reset-size"
                title: qsTr("Reset all")
                keywords: "fit position size transform opacity rotation flip"
                target: transformResetButton
            }
            Row {
                spacing: 6
                ThemedButton {
                    id: transformFitButton
                    visible: root.clipKind !== "audio"
                    text: qsTr("Fit")
                    neonColor: root.dense ? "#60A5FA" : "transparent"
                    onClicked: EditorState.fitClipToFrame(
                                   EditorState.selectedTrack, EditorState.selectedClip, false)
                }
                ThemedButton {
                    id: transformFillButton
                    visible: root.clipKind !== "audio"
                    text: qsTr("Fill")
                    neonColor: root.dense ? "#34D399" : "transparent"
                    onClicked: EditorState.fitClipToFrame(
                                   EditorState.selectedTrack, EditorState.selectedClip, true)
                }
                ThemedButton {
                    id: transformResetButton
                    text: qsTr("Reset all")
                    neonColor: root.dense ? "#F87171" : "transparent"
                    onClicked: EditorState.resetClipTransform(
                                   EditorState.selectedTrack, EditorState.selectedClip)
                }
            }
        }
    }
}
