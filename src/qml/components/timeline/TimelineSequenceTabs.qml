import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Drift

// Dedicated always-visible timeline tab bar:
// [Master 16:9] [Linked 9:16] ... [+ Add Timeline]
// Supports one-way Master -> Child linked timelines, independent aspect ratios, smart reframing,
// rename, duplicate independent, link/unlink toggle, conflict resync, and delete.
Item {
    id: root

    // Kept optional for compatibility with any caller still passing group references.
    property Item leftGroup: null
    property Item rightGroup: null

    implicitHeight: 28
    height: 28
    clip: false

    Rectangle {
        anchors.fill: parent
        color: Qt.darker(Theme.panelBackground, 1.08)

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: Qt.lighter(Theme.panelBorder, 1.15)
        }
    }

    // Q_INVOKABLE compositeSequences() is not reactive on its own; bump tabRevision whenever
    // EditorState emits sequenceTabsChanged so adds/deletes/renames/undo/redo update instantly.
    property int tabRevision: 0

    Connections {
        target: EditorState
        function onSequenceTabsChanged() {
            root.tabRevision++
        }
        function onActiveSequenceIdChanged() {
            root.tabRevision++
        }
    }

    readonly property var masterRef: ({
        id: "",
        name: qsTr("Timeline 1 — Master"),
        width: EditorState.projectFile.projectWidth,
        height: EditorState.projectFile.projectHeight,
        linkedToMaster: false,
        aspectLabel: EditorState.sequenceAspectLabel(""),
        conflictCount: 0
    })

    // Show Master plus every sequence tab (all composite/linked timelines stay accessible).
    readonly property var allTabs: {
        const _rev = root.tabRevision
        const list = [root.masterRef]
        const seqs = EditorState.compositeSequences()
        for (let i = 0; i < seqs.length; ++i)
            list.push(seqs[i])
        return list
    }

    ListView {
        id: strip
        anchors.left: parent.left
        anchors.leftMargin: 6
        anchors.right: addTimelineButton.left
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        height: 22
        orientation: ListView.Horizontal
        spacing: 5
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentWidth > width
        model: root.allTabs

        delegate: Rectangle {
            id: tab
            required property var modelData
            readonly property bool isMaster: modelData.id === ""
            readonly property bool active: EditorState.activeSequenceId === modelData.id
            readonly property bool isLinked: !isMaster && !!modelData.linkedToMaster
            readonly property int conflicts: modelData.conflictCount || 0
            readonly property color accent: isMaster ? "#F5B942" : (isLinked ? "#22D3EE" : "#A78BFA")

            width: Math.min(tabRow.implicitWidth + 16, 240)
            height: strip.height
            radius: Theme.radiusSm
            color: active ? Qt.lighter(Theme.panelAccent, 1.48)
                          : (tabMouse.containsMouse ? Qt.lighter(Theme.panelAccent, 1.25) : Theme.panelAccent)
            border.width: active ? 1.5 : 1
            border.color: active ? accent : Qt.lighter(Theme.panelBorder, 1.25)

            Row {
                id: tabRow
                anchors.centerIn: parent
                spacing: 4

                IconGlyph {
                    glyph: tab.isMaster ? Theme.icons.film : (tab.isLinked ? Theme.icons.linkTwo : Theme.icons.layers)
                    iconSize: 11
                    iconColor: tab.accent
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: tab.modelData.name
                    color: Qt.lighter(tab.accent, tab.active ? 1.25 : 1.05)
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.weight: tab.active ? Font.DemiBold : Font.Medium
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, 128)
                    anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                    visible: (tab.modelData.aspectLabel || "").length > 0
                    height: 14
                    width: arText.implicitWidth + 7
                    radius: 3
                    color: Qt.rgba(tab.accent.r, tab.accent.g, tab.accent.b, 0.16)
                    border.width: 1
                    border.color: Qt.rgba(tab.accent.r, tab.accent.g, tab.accent.b, 0.45)
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                        id: arText
                        anchors.centerIn: parent
                        text: tab.modelData.aspectLabel || ""
                        color: tab.accent
                        font.family: Theme.monoFontFamily
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                    }
                }

                Rectangle {
                    visible: tab.conflicts > 0
                    height: 14
                    width: 14
                    radius: 7
                    color: "#F59E0B"
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                        anchors.centerIn: parent
                        text: "!"
                        color: "#111827"
                        font.pixelSize: 9
                        font.weight: Font.Bold
                    }
                }

                Item {
                    id: menuTrigger
                    visible: !tab.isMaster && (tab.active || tabMouse.containsMouse)
                    width: visible ? 14 : 0
                    height: tab.height
                    anchors.verticalCenter: parent.verticalCenter

                    IconGlyph {
                        anchors.centerIn: parent
                        glyph: Theme.icons.moreVertical
                        iconSize: 10
                        iconColor: tab.accent
                        opacity: menuTriggerMouse.containsMouse ? 1.0 : 0.78
                    }
                    MouseArea {
                        id: menuTriggerMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            tabMenu.targetSeq = tab.modelData
                            tabMenu.popup(tab, 0, tab.height + 2)
                        }
                    }
                }
            }

            MouseArea {
                id: tabMouse
                anchors.fill: parent
                z: -1
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: (mouse) => {
                    if (mouse.button === Qt.RightButton) {
                        tabMenu.targetSeq = tab.modelData
                        tabMenu.popup(tab, mouse.x, tab.height + 2)
                    } else {
                        EditorState.openSequence(tab.modelData.id)
                    }
                }
                onPressAndHold: {
                    tabMenu.targetSeq = tab.modelData
                    tabMenu.popup(tab, 0, tab.height + 2)
                }
            }

            ThemedToolTip {
                visible: tabMouse.containsMouse && !menuTriggerMouse.containsMouse
                text: {
                    let t = tab.modelData.name + " (" + tab.modelData.width + "×" + tab.modelData.height + ")"
                    if (tab.isMaster)
                        t += "\n" + qsTr("Master Timeline — changes sync one-way to linked timelines")
                    else if (tab.isLinked)
                        t += "\n" + qsTr("Linked (one-way from Master) — local framing & edits preserved")
                    if (tab.conflicts > 0)
                        t += "\n" + qsTr("%1 clip(s) have protected local edits").arg(tab.conflicts)
                    return t
                }
            }
        }
    }

    Rectangle {
        id: addTimelineButton
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        width: addRow.implicitWidth + 14
        height: 22
        radius: Theme.radiusSm
        color: addMouse.containsMouse ? Qt.lighter(Theme.panelAccent, 1.4) : Theme.panelAccent
        border.width: 1
        border.color: addMouse.containsMouse ? "#22D3EE" : Qt.lighter(Theme.panelBorder, 1.4)

        Row {
            id: addRow
            anchors.centerIn: parent
            spacing: 4

            IconGlyph {
                glyph: Theme.icons.plus
                iconSize: 11
                iconColor: "#22D3EE"
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: qsTr("Add Timeline")
                color: Qt.lighter("#22D3EE", 1.15)
                font.family: Theme.fontFamily
                font.pixelSize: 10
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        MouseArea {
            id: addMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: addTimelineDialog.openForCreate()
        }
    }

    ThemedContextMenu {
        id: tabMenu
        property var targetSeq: null
        readonly property bool isMaster: targetSeq && targetSeq.id === ""

        ThemedMenuItem {
            text: qsTr("Rename timeline…")
            enabled: !tabMenu.isMaster
            onTriggered: if (tabMenu.targetSeq) renameDialog.openFor(tabMenu.targetSeq)
        }
        ThemedMenuItem {
            text: qsTr("Change aspect ratio…")
            onTriggered: if (tabMenu.targetSeq) addTimelineDialog.openForResize(tabMenu.targetSeq)
        }
        ThemedMenuItem {
            text: qsTr("Smart reframe (Fill)")
            onTriggered: if (tabMenu.targetSeq) EditorState.autoReframeSequenceClips(tabMenu.targetSeq.id, true)
        }
        ThemedMenuItem {
            text: qsTr("Reframe (Fit)")
            onTriggered: if (tabMenu.targetSeq) EditorState.autoReframeSequenceClips(tabMenu.targetSeq.id, false)
        }
        ThemedMenuItem {
            text: qsTr("Duplicate as independent timeline")
            onTriggered: if (tabMenu.targetSeq) EditorState.duplicateSequenceIndependent(tabMenu.targetSeq.id)
        }
        ThemedMenuSeparator { visible: !tabMenu.isMaster }
        ThemedMenuItem {
            visible: !tabMenu.isMaster
            text: (tabMenu.targetSeq && tabMenu.targetSeq.linkedToMaster)
                  ? qsTr("Disable one-way sync from Master")
                  : qsTr("Enable one-way sync from Master")
            onTriggered: {
                if (tabMenu.targetSeq)
                    EditorState.setSequenceLinkedToMaster(tabMenu.targetSeq.id, !tabMenu.targetSeq.linkedToMaster)
            }
        }
        ThemedMenuItem {
            visible: !tabMenu.isMaster
            text: qsTr("Resync from Master (keep local framing)")
            onTriggered: {
                if (tabMenu.targetSeq)
                    EditorState.resyncLinkedSequence(tabMenu.targetSeq.id, false)
            }
        }
        ThemedMenuSeparator { visible: !tabMenu.isMaster }
        ThemedMenuItem {
            visible: !tabMenu.isMaster
            text: qsTr("Delete timeline")
            onTriggered: {
                if (tabMenu.targetSeq) {
                    const id = tabMenu.targetSeq.id
                    tabMenu.targetSeq = null
                    EditorState.deleteSequence(id)
                    root.tabRevision++
                }
            }
        }
    }

    // Add Timeline / Change Aspect Ratio modal dialog
    Popup {
        id: addTimelineDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        focus: true
        width: Math.min(400, (Overlay.overlay ? Overlay.overlay.width : 600) - 32)
        padding: 14

        property bool resizeMode: false
        property string targetId: ""
        property string selectedPreset: "9:16"
        property int presetW: 1080
        property int presetH: 1920
        property bool linkEnabled: true
        property bool fillFrame: false

        readonly property var presets: [
            { id: "16:9", label: "16:9 — YouTube", w: 1920, h: 1080 },
            { id: "9:16", label: "9:16 — Shorts / Reels", w: 1080, h: 1920 },
            { id: "1:1",  label: "1:1 — Square", w: 1080, h: 1080 },
            { id: "4:5",  label: "4:5 — Social", w: 1080, h: 1350 },
            { id: "4:3",  label: "4:3 — Classic", w: 1440, h: 1080 },
            { id: "custom", label: "Custom", w: 1080, h: 1920 }
        ]

        function openForCreate() {
            resizeMode = false
            targetId = ""
            selectedPreset = "9:16"
            presetW = 1080
            presetH = 1920
            linkEnabled = true
            fillFrame = false
            timelineNameField.text = ""
            customWField.text = "1080"
            customHField.text = "1920"
            open()
        }

        function openForResize(seq) {
            resizeMode = true
            targetId = seq.id
            selectedPreset = seq.aspectLabel || "custom"
            presetW = seq.width
            presetH = seq.height
            fillFrame = false
            timelineNameField.text = seq.name
            customWField.text = String(seq.width)
            customHField.text = String(seq.height)
            open()
        }

        background: Rectangle {
            color: Theme.panelBackground
            radius: Theme.radiusMd
            border.width: 1
            border.color: Qt.lighter(Theme.panelBorder, 1.8)
        }

        contentItem: ColumnLayout {
            spacing: 10

            Text {
                text: addTimelineDialog.resizeMode ? qsTr("Change Timeline Aspect Ratio") : qsTr("Add Linked Timeline")
                color: "#F5B942"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeMd
                font.weight: Font.DemiBold
            }

            Text {
                visible: !addTimelineDialog.resizeMode
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Shares Master edits, color grading, LUTs, effects, and audio one-way (Master → new timeline). Framing and local edits stay independent.")
                color: Theme.mutedForeground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
            }

            ThemedTextField {
                id: timelineNameField
                visible: !addTimelineDialog.resizeMode
                Layout.fillWidth: true
                placeholderText: qsTr("Name (e.g. Vertical 9:16)")
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 6
                rowSpacing: 6

                Repeater {
                    model: addTimelineDialog.presets
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool chosen: addTimelineDialog.selectedPreset === modelData.id
                        Layout.fillWidth: true
                        height: 30
                        radius: Theme.radiusSm
                        color: chosen ? Qt.rgba(0.13, 0.83, 0.93, 0.18) : Theme.panelAccent
                        border.width: chosen ? 1.5 : 1
                        border.color: chosen ? "#22D3EE" : Qt.lighter(Theme.panelBorder, 1.35)

                        Text {
                            anchors.centerIn: parent
                            text: modelData.label
                            color: chosen ? "#67E8F9" : Theme.panelForeground
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: chosen ? Font.DemiBold : Font.Normal
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                addTimelineDialog.selectedPreset = modelData.id
                                if (modelData.id !== "custom") {
                                    addTimelineDialog.presetW = modelData.w
                                    addTimelineDialog.presetH = modelData.h
                                    customWField.text = String(modelData.w)
                                    customHField.text = String(modelData.h)
                                }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: addTimelineDialog.selectedPreset === "custom"

                Text { text: qsTr("Width"); color: Theme.mutedForeground; font.pixelSize: 11 }
                ThemedTextField {
                    id: customWField
                    Layout.fillWidth: true
                    text: "1080"
                    inputMethodHints: Qt.ImhDigitsOnly
                }
                Text { text: qsTr("Height"); color: Theme.mutedForeground; font.pixelSize: 11 }
                ThemedTextField {
                    id: customHField
                    Layout.fillWidth: true
                    text: "1920"
                    inputMethodHints: Qt.ImhDigitsOnly
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                ThemedChip {
                    text: qsTr("Fit (No crop)")
                    selected: !addTimelineDialog.fillFrame
                    onClicked: addTimelineDialog.fillFrame = false
                }
                ThemedChip {
                    text: qsTr("Fill (Smart reframe)")
                    selected: addTimelineDialog.fillFrame
                    onClicked: addTimelineDialog.fillFrame = true
                }
            }

            ThemedCheckBox {
                visible: !addTimelineDialog.resizeMode
                text: qsTr("Link one-way to Master Timeline")
                checked: addTimelineDialog.linkEnabled
                onToggled: addTimelineDialog.linkEnabled = checked
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.fillWidth: true }
                ThemedButton {
                    text: qsTr("Cancel")
                    onClicked: addTimelineDialog.close()
                }
                ThemedButton {
                    text: addTimelineDialog.resizeMode ? qsTr("Apply") : qsTr("Create Timeline")
                    variant: "primary"
                    onClicked: {
                        const w = addTimelineDialog.selectedPreset === "custom"
                                  ? Math.max(16, parseInt(customWField.text) || 1080)
                                  : addTimelineDialog.presetW
                        const h = addTimelineDialog.selectedPreset === "custom"
                                  ? Math.max(16, parseInt(customHField.text) || 1920)
                                  : addTimelineDialog.presetH
                        if (addTimelineDialog.resizeMode) {
                            EditorState.setSequenceAspectResolution(
                                addTimelineDialog.targetId, w, h, true, addTimelineDialog.fillFrame)
                        } else {
                            EditorState.createLinkedTimeline(
                                timelineNameField.text, w, h, addTimelineDialog.linkEnabled, addTimelineDialog.fillFrame)
                        }
                        addTimelineDialog.close()
                    }
                }
            }
        }
    }

    // Rename Timeline popup
    Popup {
        id: renameDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        focus: true
        width: Math.min(320, (Overlay.overlay ? Overlay.overlay.width : 480) - 32)
        padding: 14
        property string targetId: ""

        function openFor(seq) {
            targetId = seq.id
            renameField.text = seq.name
            open()
            renameField.forceActiveFocus()
        }

        background: Rectangle {
            color: Theme.panelBackground
            radius: Theme.radiusMd
            border.width: 1
            border.color: Qt.lighter(Theme.panelBorder, 1.8)
        }

        contentItem: ColumnLayout {
            spacing: 10
            Text {
                text: qsTr("Rename Timeline")
                color: "#22D3EE"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeMd
                font.weight: Font.DemiBold
            }
            ThemedTextField {
                id: renameField
                Layout.fillWidth: true
                placeholderText: qsTr("Timeline name")
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.fillWidth: true }
                ThemedButton { text: qsTr("Cancel"); onClicked: renameDialog.close() }
                ThemedButton {
                    text: qsTr("Save")
                    variant: "primary"
                    onClicked: {
                        EditorState.renameSequence(renameDialog.targetId, renameField.text)
                        renameDialog.close()
                    }
                }
            }
        }
    }
}
