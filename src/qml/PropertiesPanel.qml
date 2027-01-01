pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Drift
PanelFrame {
    id: root

    // Android bottom sheet: keep the inspector tab rail but drop the panel border
    // chrome that fights the sheet frame.
    property bool sheetMode: false
    // Pins the panel to one inspector tab and drops the rail: the standalone "Inspector tab"
    // workspace panes. It never follows the selection to another tab, and leaves the
    // timeline-facing state (subtitle lane, keyframe lane) to the full panel.
    property string lockedTab: ""
    readonly property bool locked: lockedTab !== ""
    readonly property bool resolveMode: !sheetMode && !locked
    readonly property bool railHidden: sheetMode || locked || resolveMode
    readonly property bool tabApplies: !locked || tabVisible(lockedTab)
    border.color: Theme.c.propertiesPanel.border
    border.width: sheetMode ? 0 : Theme.c.propertiesPanel.borderWidth
    radius: sheetMode ? 0 : Theme.c.propertiesPanel.radius
    color: "transparent"

    // Surface lives in the slot so a theme can make the panel translucent
    // without a second opaque layer underneath.
    ThemeSlot {
        slot: "PropertiesPanelBackground"
        control: root
        anchors.fill: parent
        anchors.margins: root.border.width
        z: -1
        fallback: Component {
            Rectangle {
                color: root.sheetMode ? "transparent" : Theme.c.propertiesPanel.background
            }
        }
    }

    // Raised by the Effects / Audio empty states; Main wires them to the
    // assets panel so the browse CTAs actually take the user somewhere.
    signal browseEffectsRequested()
    // Sheet mode only: a subtitle row was tapped and its text is edited in the keyboard composer.
    signal cueEditRequested(int index)

    // -1 while the prompt is saving the whole stack; otherwise the one effect it was raised on.
    property int savePresetEffectIndex: -1
    signal browseAudioEffectsRequested()

    // Key the selectedClipData binding on an explicit revision so nested fields such as
    // effects refresh after project edits.
    property int clipDataRevision: 0
    readonly property clipView clipData: {
        Reactive.dependsOn(clipDataRevision)
        return EditorState.selectedClipData
    }
    readonly property bool hasSelection: root.clipData.id !== ""
    readonly property transitionView transition: EditorState.selectedTransitionData
    readonly property bool hasTransitionSelection: transition.id !== ""
    readonly property int transitionTabIndex: tabIndexOf("transition")
    readonly property string clipKind: hasSelection ? root.clipData.kind : ""
    // What the selected clip supports, from AppController's inspectorCaps(). Tabs list the caps
    // they need in `tabs` below.
    readonly property list<string> caps: hasSelection ? root.clipData.caps : []

    // Real source asset metadata for the File tab (empty when the clip has no bin asset).
    readonly property var sourceAsset: {
        Reactive.dependsOn(clipDataRevision)
        if (!root.hasSelection || root.clipData.assetIndex < 0)
            return null
        return EditorState.assetLibrary.assetAt(root.clipData.assetIndex)
    }

    // Inspector view state that outlives the tab being unloaded.
    QtObject {
        id: inspectorUi
        property string textTab: "text"
        property string animSlot: "in"
        property string animCategory: ""
        property var textExpandedLayerIds: ({})
        property real contentFieldHeight: 96
        property var shapeExpandedLayerIds: ({})
        property bool transformExpanded: true
        property bool compositeExpanded: true
        property bool speedExpanded: false
        property bool stabilizeExpanded: false
        property bool audioExpanded: true
        property bool audioFxExpanded: false
        property bool effectsExpanded: true
        property bool masksExpanded: false
        property bool fileInfoExpanded: true
        property bool generalDetailsExpanded: true
    }

    // Active DaVinci Resolve top tab id (used only when resolveMode is true).
    property string resolveTab: "video"
    readonly property bool showingResolveTab: root.resolveMode && root.resolveTab !== ""

    property int activeTab: locked ? tabIndexOf(lockedTab) : 0
    readonly property string currentTabId: root.showingResolveTab ? root.resolveTab : tabs[activeTab].id

    // Primary DaVinci Resolve tabs shown across the top of the right-side Inspector.
    readonly property var resolveTabs: [
        { id: "video", label: qsTr("Video"), icon: Theme.icons.film },
        { id: "audio", label: qsTr("Audio"), icon: Theme.icons.music },
        { id: "effects", label: qsTr("Effects"), icon: Theme.icons.wand },
        { id: "transition", label: qsTr("Transition"), icon: Theme.icons.chevronsRight },
        { id: "image", label: qsTr("Image"), icon: Theme.icons.image },
        { id: "file", label: qsTr("File"), icon: Theme.icons.fileText }
    ]

    readonly property bool hasVideoCaps: root.tabVisible("transform") || root.tabVisible("blending")
                                         || root.tabVisible("speed") || root.tabVisible("stabilize")
    readonly property bool hasAudioCaps: root.tabVisible("audio") || root.tabVisible("audioEffects")
    readonly property bool hasEffectsCaps: root.tabVisible("effects") || root.tabVisible("masks")

    function resolveTabVisible(id) {
        switch (id) {
        case "video": return root.clipKind !== "image" && root.hasVideoCaps
        case "audio": return root.hasAudioCaps
        case "effects": return root.hasEffectsCaps
        case "transition": return root.tabVisible("transition") || root.hasTransitionSelection
        case "image": return root.clipKind === "image"
        case "file": return root.hasSelection
        }
        return false
    }

    // Specialized Drift tabs that stay available alongside the 6 primary Resolve tabs.
    function isExtraResolveTab(tabId) {
        return tabId !== "general" && tabId !== "transform" && tabId !== "blending"
               && tabId !== "speed" && tabId !== "stabilize" && tabId !== "audio"
               && tabId !== "audioEffects" && tabId !== "effects" && tabId !== "masks"
               && tabId !== "transition"
    }

    function activateResolveTab(id) {
        root.resolveTab = id
        const fallback = tabIndexOf(id === "file" ? "general"
                                   : id === "video" ? "transform"
                                   : id === "image" ? "transform"
                                   : id)
        if (fallback >= 0)
            root.activeTab = fallback
    }

    function preferredResolveTab() {
        if (root.hasTransitionSelection)
            return "transition"
        if (!root.hasSelection)
            return "video"
        if (root.caps.indexOf("adj:audioEffects") >= 0)
            return "audio"
        if (root.caps.indexOf("adj:videoEffects") >= 0 || root.caps.indexOf("adj:mask") >= 0) {
            if (root.caps.indexOf("adj:mask") >= 0)
                inspectorUi.masksExpanded = true
            return "effects"
        }
        if (root.caps.indexOf("adj:transform") >= 0)
            return "video"
        if (root.clipKind === "audio")
            return "audio"
        if (root.clipKind === "image")
            return "image"
        // Specialized clip types keep their dedicated tab immediately open while
        // Video / Effects / File remain one tap away across the top.
        for (let i = 0; i < root.tabs.length; ++i) {
            const t = root.tabs[i]
            if (root.isExtraResolveTab(t.id) && t.id !== "animation" && root.tabVisible(t.id))
                return ""
        }
        if (root.hasVideoCaps)
            return "video"
        if (root.hasAudioCaps)
            return "audio"
        return "file"
    }

    function syncResolveTab(force) {
        if (!root.resolveMode)
            return
        if (force || root.resolveTab === "" || !root.resolveTabVisible(root.resolveTab)) {
            const next = root.preferredResolveTab()
            if (next !== "") {
                root.resolveTab = next
            } else {
                root.resolveTab = ""
                for (let i = 0; i < root.tabs.length; ++i) {
                    const t = root.tabs[i]
                    if (root.isExtraResolveTab(t.id) && t.id !== "animation" && root.tabVisible(t.id)) {
                        root.activeTab = i
                        break
                    }
                }
            }
        }
    }

    // Kept for SubtitleEditor, which formats cue times through it.
    function formatSeconds(value) {
        return Number(value || 0).toFixed(2)
    }

    Connections {
        target: EditorState
        function onSelectionChanged() {
            root.clipDataRevision++
            root.syncAdjustmentTab()
            root.syncActiveTab()
            root.syncResolveTab(true)
        }
        function onSelectedClipDataChanged() {
            root.clipDataRevision++
            root.syncActiveTab()
            root.syncResolveTab(false)
        }
        function onSelectedTransitionDataChanged() {
            if (root.hasTransitionSelection && !root.locked) {
                if (root.resolveMode)
                    root.resolveTab = "transition"
                else
                    root.activeTab = root.transitionTabIndex
            }
        }
        function onTracksChanged() {
            root.clipDataRevision++
        }
        // A text clip added with no text lands in its content field. addTextClip has already
        // selected it, so the Text tab exists; callLater lets the tab switch settle before the
        // focus lands on a child of the page that was hidden a moment ago.
        function onInlineTextEditRequested(trackIndex, clipIndex) {
            if (root.locked || !root.tabVisible("text"))
                return
            if (root.resolveMode)
                root.resolveTab = ""
            root.activeTab = root.textTabIndex
            Qt.callLater(() => {
                if (textLoader.item)
                    (textLoader.item as TextInspector).focusContent()
            })
        }
    }

    function applyPanelRequest() {
        const request = ShellBridge.panelRequest
        if (!request || request.panel !== "properties" || root.locked)
            return
        ShellBridge.panelRequest = null
        if (root.resolveMode) {
            const req = request.tab
            if (req === "general") { root.resolveTab = "file"; return }
            if (req === "transform" || req === "blending" || req === "speed" || req === "stabilize") {
                if (req === "speed") inspectorUi.speedExpanded = true
                if (req === "stabilize") inspectorUi.stabilizeExpanded = true
                root.resolveTab = root.clipKind === "image" ? "image" : "video"
                return
            }
            if (req === "audio" || req === "audioEffects") {
                if (req === "audioEffects") inspectorUi.audioFxExpanded = true
                root.resolveTab = "audio"
                return
            }
            if (req === "effects" || req === "masks") {
                if (req === "masks") inspectorUi.masksExpanded = true
                root.resolveTab = "effects"
                return
            }
            if (req === "transition") { root.resolveTab = "transition"; return }
            root.resolveTab = ""
        }
        const index = root.tabIndexOf(request.tab)
        if (index >= 0)
            root.activeTab = index
    }
    Connections {
        target: ShellBridge
        function onPanelRequestChanged() { root.applyPanelRequest() }
    }

    Component.onCompleted: {
        root.syncActiveTab()
        root.syncResolveTab(true)
        root.applyPanelRequest()
    }

    // Rail order: clip identity → geometry/timing → compositing / FX.
    // `group` drives hairlines between the next *visible* tab of a different group.
    // A tab shows only when the clip has every cap in `needs`, so a tab or clip kind that nobody
    // described stays hidden instead of turning up on every clip. `opens` is the adjustment
    // payload the tab edits: selecting that adjustment jumps straight to it.
    readonly property var tabs: [
        { id: "general", label: qsTr("General"), icon: Theme.icons.info, group: 0, body: qsTr("Name, notes and basic details of the clip."), needs: [] },
        { id: "text", label: qsTr("Text"), icon: Theme.icons.type, group: 0, body: qsTr("Edit the words, font, colour and animation."), needs: ["textStyled"] },
        { id: "shape", label: qsTr("Shape"), icon: Theme.icons.shapes, group: 0, body: qsTr("Fill, outline and corners of the shape."), needs: ["shape"] },
        { id: "vector", label: qsTr("Motion"), icon: Theme.icons.layers, group: 0, body: qsTr("Edit the animated vector graphic."), needs: ["vector"] },
        { id: "model3d", label: qsTr("3D Model"), icon: Theme.icons.box, group: 0, body: qsTr("Position and light the 3D model."), needs: ["model3d"] },
        { id: "pdf", label: qsTr("PDF"), icon: Theme.icons.fileText, group: 0, body: qsTr("Choose the pages to show."), needs: ["pdf"] },
        { id: "procedural", label: qsTr("3D scene"), icon: Theme.icons.box, group: 0, body: qsTr("Adjust the generated visual."), needs: ["procedural"] },
        { id: "generator", label: qsTr("Generator"), icon: Theme.icons.asterism, group: 0, body: qsTr("Adjust the generated picture."), needs: ["generator"] },
        { id: "subtitles", label: qsTr("Subtitles"), icon: Theme.icons.captions, group: 0, body: qsTr("Edit caption lines and their timing."), needs: ["subtitle"] },
        { id: "captions", label: qsTr("Captions"), icon: Theme.icons.sparkles, group: 0, body: qsTr("Pick an animated caption style."), needs: ["subtitle"] },
        { id: "transform", label: qsTr("Transform"), icon: Theme.icons.maximize, group: 1, body: qsTr("Move, scale, rotate and crop the clip on the canvas."),
          needs: ["transformable"], opens: "adj:transform" },
        { id: "camera", label: qsTr("Camera"), icon: Theme.icons.video, group: 1, body: qsTr("Pan, zoom and move the viewpoint."),
          needs: ["adj:camera"], opens: "adj:camera" },
        { id: "light", label: qsTr("Light"), icon: Theme.icons.sun, group: 1, body: qsTr("Aim and colour a light for the 3D clips."),
          needs: ["adj:light"], opens: "adj:light" },
        { id: "environment", label: qsTr("Environment"), icon: Theme.icons.orbit, group: 1, body: qsTr("Choose what surrounds the 3D clips and lights them."),
          needs: ["adj:environment"], opens: "adj:environment" },
        { id: "stabilize", label: qsTr("Stabilization"), icon: Theme.icons.locateFixed, group: 1, body: qsTr("Smooth out shaky handheld footage."),
          needs: ["stabilizable"] },
        { id: "animation", label: qsTr("Animation"), icon: Theme.icons.sparkles, group: 1, body: qsTr("Add intro, outro and looping motion."), needs: ["animatable"] },
        { id: "audio", label: qsTr("Audio"), icon: Theme.icons.volumeHigh, group: 1, body: qsTr("Volume, fades, noise removal and ducking."), needs: ["audible"] },
        { id: "speed", label: qsTr("Speed"), icon: Theme.icons.gauge, group: 1, body: qsTr("Slow down, speed up, reverse or ramp the speed."), needs: ["retimable"] },
        { id: "blending", label: qsTr("Blending"), icon: Theme.icons.blend, group: 2, body: qsTr("Opacity and how the clip mixes with layers below."), needs: ["blendable"] },
        // Masks and effect stacks live on the adjustments pinned to a clip, and those adjustments
        // are what you select to edit them. A clip can carry several mask adjustments, and
        // reporting one clip-shaped stack for it could only ever show the first.
        { id: "masks", label: qsTr("Masks"), icon: Theme.icons.mask, group: 2, body: qsTr("Show only part of the clip, or remove its background."),
          needs: ["maskable"], opens: "adj:mask" },
        { id: "effects", label: qsTr("Effects"), icon: Theme.icons.wand, group: 2, body: qsTr("Filters, blurs and colour looks on this clip."),
          needs: ["effectable"], opens: "adj:videoEffects" },
        { id: "audioEffects", label: qsTr("Audio FX"), icon: Theme.icons.audioLines, group: 2, body: qsTr("Echo, EQ and other sound effects."),
          needs: ["adj:audioEffects"], opens: "adj:audioEffects" },
        { id: "transition", label: qsTr("Transition"), icon: Theme.icons.chevronsRight, group: 2, body: qsTr("How this clip blends into the next one."),
          needs: ["transitionable"] }
    ]

    function tabVisible(tabId) {
        const tab = root.tabs[tabIndexOf(tabId)]
        return !!tab && tab.needs.every(cap => root.caps.indexOf(cap) >= 0)
    }

    // Hairline after this index when the next visible tab belongs to another group.
    function showSeparatorAfter(index) {
        const cur = root.tabs[index]
        if (!tabVisible(cur.id))
            return false
        for (let i = index + 1; i < root.tabs.length; ++i) {
            const next = root.tabs[i]
            if (!tabVisible(next.id))
                continue
            return next.group !== cur.group
        }
        return false
    }

    function tabIndexOf(id) {
        for (let i = 0; i < root.tabs.length; i++) {
            if (root.tabs[i].id === id)
                return i
        }
        return -1
    }
    readonly property int textTabIndex: tabIndexOf("text")

    // Selecting an adjustment is how you edit its payload, so it opens the pane that edits
    // one — the same courtesy selecting a transition already gets. A video-effects adjustment
    // also offers the Masks tab, but its effect stack is what you came for, so `opens` decides
    // and not tab order.
    function syncAdjustmentTab() {
        if (root.locked)
            return
        for (let i = 0; i < root.tabs.length; i++) {
            const opens = root.tabs[i].opens
            if (opens && root.caps.indexOf(opens) >= 0) {
                root.activeTab = i
                return
            }
        }
    }

    // A tab that the new selection does not support would leave an empty pane. With nothing
    // selected the tab is kept, so reselecting a clip lands where you were.
    function syncActiveTab() {
        if (root.locked)
            return
        if (root.hasSelection && !root.tabVisible(root.tabs[root.activeTab].id))
            root.activeTab = 0
    }

    // Tell the timeline to show its subtitle-cue lane only while the Subtitles tab is open.
    Binding {
        target: EditorState
        property: "subtitleEditing"
        when: !root.locked
        value: root.currentTabId === "subtitles" && root.clipKind === "subtitle"
    }

    function openFromEmptyState(chip) {
        if (chip === "captions") {
            ShellBridge.goDeeper({ panel: "subtitles" })
            return
        }
        if (chip === "background") {
            ShellBridge.goDeeper({ panel: "masking", tool: "ai" })
            return
        }
        const tabId = chip === "look" ? "effects" : chip
        EditorState.selectClipUnderPlayhead()
        if (!root.hasSelection) {
            Toasts.info(qsTr("Move the playhead over a clip first"))
            return
        }
        if (!root.tabVisible(tabId)) {
            Toasts.info(qsTr("The clip at the playhead has no %1 tab").arg(root.tabs[root.tabIndexOf(tabId)].label))
            return
        }
        root.activeTab = root.tabIndexOf(tabId)
    }

    PropertiesEmptyState {
        anchors.centerIn: parent
        panelWidth: root.width
        sheetMode: root.sheetMode
        visible: !root.hasSelection || !root.tabApplies
        onChipRequested: (id) => root.openFromEmptyState(id)
        hint: !root.locked ? ""
              : !root.hasSelection ? qsTr("Select a clip to edit its %1").arg(root.tabs[root.activeTab].label)
              : qsTr("%1 doesn't apply to this clip").arg(root.tabs[root.activeTab].label)
    }

    Item {
        id: content
        anchors.fill: parent
        anchors.margins: root.border.width
        visible: root.hasSelection && root.tabApplies

        // === Phone: a labelled tab strip across the top ===============================
        // The desktop rail below is a column of thirteen unlabelled icons. Inside a
        // bottom sheet it has to scroll on its own axis, stands a second scrollbar
        // next to the content's, and spends a fifth of an already narrow sheet
        // saying nothing that can be read at a glance.
        Item {
            id: tabStripHost
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            visible: root.sheetMode
            // Icon over label: the label alone identifies a tab, but the icon is
            // what the eye finds again after the first time.
            readonly property real tabChipHeight: 58
            height: visible ? tabChipHeight + Theme.spacingLg * 2 : 0

            // Keeps the selected tab on screen when it is picked from off the end,
            // and when the visible set changes with the clip kind.
            function ensureTabVisible() {
                const item = tabStripRepeater.itemAt(root.activeTab)
                if (!item || !item.visible)
                    return
                const left = tabStripRow.x + item.x
                const right = left + item.width
                const maxX = Math.max(0, tabStrip.contentWidth - tabStrip.width)
                if (left - Theme.pagePadding < tabStrip.contentX)
                    tabStrip.contentX = Math.max(0, left - Theme.pagePadding)
                else if (right + Theme.pagePadding > tabStrip.contentX + tabStrip.width)
                    tabStrip.contentX = Math.min(maxX, right + Theme.pagePadding - tabStrip.width)
            }

            Connections {
                target: root
                // callLater: a tab change can also change which tabs exist, and the
                // Row has not repositioned yet when the signal arrives.
                function onActiveTabChanged() { Qt.callLater(tabStripHost.ensureTabVisible) }
                function onClipKindChanged() { Qt.callLater(tabStripHost.ensureTabVisible) }
            }

            Flickable {
                id: tabStrip
                anchors.fill: parent
                contentWidth: tabStripRow.width + Theme.pagePadding * 2
                contentHeight: height
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Row {
                    id: tabStripRow
                    x: Theme.pagePadding
                    height: tabStrip.height
                    spacing: Theme.spacingSm

                    Repeater {
                        id: tabStripRepeater
                        model: root.tabs
                        // Not a ThemedChip: that one's contentItem is a single Text,
                        // and stacking a glyph over the label needs two rows.
                        delegate: PropertiesSheetTabChip {
                            activeTab: root.activeTab
                            chipHeight: tabStripHost.tabChipHeight
                            visible: root.tabVisible(modelData.id)
                            onTabActivated: function(index) { root.activeTab = index }
                        }
                    }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Theme.c.propertiesPanel.borderWidth
                color: Theme.c.propertiesPanel.border
            }
        }

        // === Desktop: vertical icon rail + tab content ================================
        // Up/Down move between tabs once the rail has focus.
        // Scrolls so short panel heights can still reach lower icons.
        ScrollStrip {
            id: propertiesTabRail
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: root.railHidden ? 0 : (EditorState.preferences.showRailLabels ? Theme.tabRailLabelWidth
                                                                                  : Theme.tabRailWidth)
            visible: !root.railHidden
            vertical: true

            Accessible.role: Accessible.PageTabList

            Keys.onUpPressed: function(event) {
                let next = root.activeTab
                for (let step = 0; step < root.tabs.length; ++step) {
                    next = (next - 1 + root.tabs.length) % root.tabs.length
                    if (root.tabVisible(root.tabs[next].id)) {
                        root.activeTab = next
                        break
                    }
                }
                event.accepted = true
            }
            Keys.onDownPressed: function(event) {
                let next = root.activeTab
                for (let step = 0; step < root.tabs.length; ++step) {
                    next = (next + 1) % root.tabs.length
                    if (root.tabVisible(root.tabs[next].id)) {
                        root.activeTab = next
                        break
                    }
                }
                event.accepted = true
            }

            Column {
                id: propertiesTabRailColumn
                width: parent.width
                topPadding: Theme.spacingSm
                spacing: Theme.spacingXs

                Repeater {
                    model: root.tabs
                    delegate: Column {
                        required property int index
                        required property var modelData

                        width: parent.width
                        spacing: 0
                        // Collapse so hidden contextual tabs leave no rail gap.
                        visible: root.tabVisible(modelData.id)
                        height: visible ? implicitHeight : 0

                        IconButton {
                            anchors.horizontalCenter: parent.horizontalCenter
                            glyph: modelData.icon
                            variant: "ghost"
                            tooltip: modelData.label
                            tooltipBody: modelData.body ?? ""
                            active: root.activeTab === index
                            onClicked: root.activeTab = index

                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData.label
                            Accessible.checked: root.activeTab === index
                        }

                        Text {
                            width: parent.width - Theme.spacingXs * 2
                            x: Theme.spacingXs
                            visible: EditorState.preferences.showRailLabels
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: modelData.label
                            color: root.activeTab === index ? Theme.c.propertiesPanel.railLabelActive
                                                            : Theme.c.propertiesPanel.railLabel
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeXs
                            font.weight: root.activeTab === index ? Font.Medium : Font.Normal

                            TapHandler { onTapped: root.activeTab = index }
                        }

                        PropertiesTabRailSeparator {
                            shown: root.showSeparatorAfter(index)
                        }
                    }
                }
            }
        }

        Rectangle {
            id: railDivider
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: propertiesTabRail.right
            width: root.railHidden ? 0 : Theme.c.propertiesPanel.borderWidth
            visible: !root.railHidden
            color: Theme.c.propertiesPanel.border
        }

        // === Desktop/Tablet: DaVinci Resolve top clip header + horizontal tab bar ===
        Item {
            id: resolveHeaderHost
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            visible: root.resolveMode
            height: visible ? resolveClipBar.height + resolveTabBar.height + 1 : 0

            Rectangle {
                id: resolveClipBar
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 26
                color: "transparent"

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    text: (root.hasSelection && root.clipData.name) ? root.clipData.name : qsTr("Untitled clip")
                    color: Theme.c.propertiesPanel.railLabelActive
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeXs
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: Theme.c.propertiesPanel.borderWidth
                    color: Theme.c.propertiesPanel.border
                }
            }

            Flickable {
                id: resolveTabBar
                anchors.top: resolveClipBar.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 40
                contentWidth: resolveTabRow.width
                contentHeight: height
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                readonly property int visiblePrimaryCount: {
                    let count = 0
                    for (let i = 0; i < root.resolveTabs.length; ++i) {
                        if (root.resolveTabVisible(root.resolveTabs[i].id))
                            ++count
                    }
                    return Math.max(1, count)
                }

                function tabAccentColor(id) {
                    switch (id) {
                    case "video":        return "#60A5FA" // sky blue
                    case "audio":        return "#34D399" // emerald
                    case "effects":      return "#A78BFA" // lavender
                    case "transition":   return "#38BDF8" // cerulean
                    case "image":        return "#F472B6" // rose pink
                    case "file":         return "#F5B942" // gold
                    case "text":         return "#60A5FA" // sky blue
                    case "shape":        return "#FB923C" // orange
                    case "subtitles":    return "#2DD4BF" // teal
                    case "captions":     return "#C084FC" // purple
                    case "animation":    return "#22D3EE" // cyan
                    case "camera":       return "#818CF8" // indigo
                    case "light":        return "#FBBF24" // amber
                    case "environment":  return "#A3E635" // lime
                    case "model3d":      return "#818CF8" // indigo
                    case "generator":    return "#22D3EE" // cyan
                    default:             return "#F5B942" // gold
                    }
                }

                Row {
                    id: resolveTabRow
                    height: resolveTabBar.height
                    x: 4
                    width: Math.max(resolveTabBar.width - 8, implicitWidth)
                    spacing: 4

                    Repeater {
                        model: root.resolveTabs
                        delegate: Item {
                            id: rTab
                            required property var modelData
                            readonly property bool tabShown: root.resolveTabVisible(modelData.id)
                            readonly property bool isActive: root.showingResolveTab && root.resolveTab === modelData.id
                            readonly property color neonColor: resolveTabBar.tabAccentColor(modelData.id)
                            visible: tabShown
                            width: tabShown ? Math.max(46, Math.floor((resolveTabBar.width - 8 - 4 * Math.max(0, resolveTabBar.visiblePrimaryCount - 1)) / resolveTabBar.visiblePrimaryCount)) : 0
                            height: resolveTabBar.height

                            Rectangle {
                                anchors.fill: parent
                                anchors.topMargin: 4
                                anchors.bottomMargin: 4
                                radius: Theme.radiusSm
                                color: rTab.isActive
                                       ? Qt.lighter(Theme.panelAccent, 1.45)
                                       : (rTabMouse.containsMouse
                                          ? Qt.lighter(Theme.panelAccent, 1.25)
                                          : Theme.panelAccent)
                                border.width: rTab.isActive ? 1.5 : 1
                                border.color: rTab.isActive
                                              ? Qt.lighter(Theme.panelBorder, 2.2)
                                              : (rTabMouse.containsMouse
                                                 ? Qt.lighter(Theme.panelBorder, 1.65)
                                                 : Qt.lighter(Theme.panelBorder, 1.25))
                            }

                            Column {
                                anchors.centerIn: parent
                                spacing: 1

                                IconGlyph {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    glyph: rTab.modelData.icon
                                    iconSize: Theme.iconSizeSm
                                    iconColor: Qt.lighter(rTab.neonColor, rTab.isActive ? 1.15 : 1.05)
                                }

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: rTab.modelData.label
                                    color: rTab.isActive
                                           ? Qt.lighter(rTab.neonColor, 1.25)
                                           : Qt.lighter(rTab.neonColor, 1.15)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: rTab.isActive ? Font.DemiBold : Font.Medium
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: rTabMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.activateResolveTab(rTab.modelData.id)
                            }
                        }
                    }

                    // Extra context-aware Drift tabs (Text, Shape, Subtitles, 3D Model, etc.)
                    Repeater {
                        model: root.tabs
                        delegate: Item {
                            id: eTab
                            required property int index
                            required property var modelData
                            readonly property bool tabShown: root.isExtraResolveTab(modelData.id) && root.tabVisible(modelData.id)
                            readonly property bool isActive: !root.showingResolveTab && root.activeTab === index
                            readonly property color neonColor: resolveTabBar.tabAccentColor(modelData.id)
                            visible: tabShown
                            width: tabShown ? Math.max(54, eTabLabel.implicitWidth + Theme.spacingMd * 2) : 0
                            height: resolveTabBar.height

                            Rectangle {
                                anchors.fill: parent
                                anchors.topMargin: 4
                                anchors.bottomMargin: 4
                                radius: Theme.radiusSm
                                color: eTab.isActive
                                       ? Qt.lighter(Theme.panelAccent, 1.45)
                                       : (eTabMouse.containsMouse
                                          ? Qt.lighter(Theme.panelAccent, 1.25)
                                          : Theme.panelAccent)
                                border.width: eTab.isActive ? 1.5 : 1
                                border.color: eTab.isActive
                                              ? Qt.lighter(Theme.panelBorder, 2.2)
                                              : (eTabMouse.containsMouse
                                                 ? Qt.lighter(Theme.panelBorder, 1.65)
                                                 : Qt.lighter(Theme.panelBorder, 1.25))
                            }

                            Column {
                                anchors.centerIn: parent
                                spacing: 1

                                IconGlyph {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    glyph: eTab.modelData.icon
                                    iconSize: Theme.iconSizeSm
                                    iconColor: Qt.lighter(eTab.neonColor, eTab.isActive ? 1.15 : 1.05)
                                }

                                Text {
                                    id: eTabLabel
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: eTab.modelData.label
                                    color: eTab.isActive
                                           ? Qt.lighter(eTab.neonColor, 1.25)
                                           : Qt.lighter(eTab.neonColor, 1.15)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: eTab.isActive ? Font.DemiBold : Font.Medium
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: eTabMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.resolveTab = ""
                                    root.activeTab = eTab.index
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Theme.c.propertiesPanel.borderWidth
                color: Theme.c.propertiesPanel.border
            }
        }

        PropertiesSuggestionStrip {
            id: suggestionStrip
            anchors.top: root.resolveMode ? resolveHeaderHost.bottom : tabStripHost.bottom
            anchors.left: railDivider.right
            anchors.right: parent.right
            anchors.margins: visible ? Theme.spacingMd : 0
            visible: !root.railHidden && suggestion !== null && EditorState.preferences.showTips
        }

        Flickable {
            id: tabFlick
            anchors.top: suggestionStrip.bottom
            anchors.left: railDivider.right
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            visible: root.currentTabId !== "subtitles" && root.currentTabId !== "captions"
            contentWidth: width
            // Include topPadding so the last controls stay reachable (SettingsTab pattern).
            contentHeight: tabColumn.height + Theme.spacing3xl
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            ScrollBar.vertical: AppScrollBar {
                policy: tabFlick.contentHeight > tabFlick.height
                        ? ScrollBar.AlwaysOn : ScrollBar.AsNeeded
            }

            // Tall tabs (Audio/Effects) leave contentY deep; reset when switching.
            Connections {
                target: root
                function onActiveTabChanged() {
                    tabFlick.contentY = 0
                    tabColumn.opacity = 0
                    tabFadeIn.restart()
                }
            }

            // Fade the new tab in rather than hard-cutting to it. Fade-in only,
            // not a crossfade: the inspectors share a Column, which excludes
            // invisible items from layout, so overlapping two of them would
            // double-count height and jump the panel mid-transition.
            NumberAnimation {
                id: tabFadeIn
                target: tabColumn
                property: "opacity"
                from: 0.0
                to: 1.0
                duration: Theme.durationBase
                easing.type: Theme.easing
            }

            Column {
                id: tabColumn
                x: root.resolveMode ? 8 : Theme.pagePadding
                width: parent.width - (root.resolveMode ? 16 : Theme.pagePadding * 2)
                // Separated neon section pills look crisp with 4px breathing room.
                spacing: root.sheetMode ? Theme.spacing2xl : (root.resolveMode ? 4 : Theme.spacingXl)
                topPadding: root.sheetMode ? Theme.spacing2xl : (root.resolveMode ? 6 : Theme.pagePadding)

                PropertiesInspectorHeading {
                    visible: !root.sheetMode && !root.showingResolveTab
                    text: root.tabs[root.activeTab].label
                }

                // === DaVinci Resolve combined tabs (desktop/tablet docked Inspector) ===
                // VIDEO tab: Transform, Composite, Speed, Stabilization
                Loader {
                    width: tabColumn.width
                    active: root.showingResolveTab && root.resolveTab === "video"
                    visible: active
                    sourceComponent: Component {
                        Column {
                            width: tabColumn.width
                            spacing: 4

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#F5B942"
                                title: qsTr("Transform")
                                showSeparator: false
                                visible: root.tabVisible("transform")
                                expanded: inspectorUi.transformExpanded
                                onExpandedChanged: inspectorUi.transformExpanded = expanded

                                TransformInspector {
                                    width: parent.width
                                    compact: true
                                    positionLinked: EditorState.positionLinked
                                    onPositionLinkedChanged: EditorState.positionLinked = positionLinked
                                }
                            }

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#22D3EE"
                                title: qsTr("Composite")
                                visible: root.tabVisible("blending")
                                expanded: inspectorUi.compositeExpanded
                                onExpandedChanged: inspectorUi.compositeExpanded = expanded

                                BlendingInspector { width: parent.width }
                            }

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#FB923C"
                                title: qsTr("Speed")
                                visible: root.tabVisible("speed")
                                expanded: inspectorUi.speedExpanded
                                onExpandedChanged: inspectorUi.speedExpanded = expanded

                                SpeedFadeInspector { width: parent.width; compact: true }
                            }

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#34D399"
                                title: qsTr("Stabilization")
                                visible: root.tabVisible("stabilize")
                                expanded: inspectorUi.stabilizeExpanded
                                onExpandedChanged: inspectorUi.stabilizeExpanded = expanded

                                StabilizeInspector { width: parent.width; compact: true }
                            }
                        }
                    }
                }

                // IMAGE tab: Transform, Composite
                Loader {
                    width: tabColumn.width
                    active: root.showingResolveTab && root.resolveTab === "image"
                    visible: active
                    sourceComponent: Component {
                        Column {
                            width: tabColumn.width
                            spacing: 4

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#F472B6"
                                title: qsTr("Transform")
                                showSeparator: false
                                visible: root.tabVisible("transform")
                                expanded: inspectorUi.transformExpanded
                                onExpandedChanged: inspectorUi.transformExpanded = expanded

                                TransformInspector {
                                    width: parent.width
                                    compact: true
                                    positionLinked: EditorState.positionLinked
                                    onPositionLinkedChanged: EditorState.positionLinked = positionLinked
                                }
                            }

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#22D3EE"
                                title: qsTr("Composite")
                                visible: root.tabVisible("blending")
                                expanded: inspectorUi.compositeExpanded
                                onExpandedChanged: inspectorUi.compositeExpanded = expanded

                                BlendingInspector { width: parent.width }
                            }
                        }
                    }
                }

                // AUDIO tab: Audio (Volume, Pan, Fade, Track, Voice/Noise) + Audio Effects / EQ
                Loader {
                    width: tabColumn.width
                    active: root.showingResolveTab && root.resolveTab === "audio"
                    visible: active
                    sourceComponent: Component {
                        Column {
                            width: tabColumn.width
                            spacing: 4

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#60A5FA"
                                title: qsTr("Audio")
                                showSeparator: false
                                visible: root.tabVisible("audio")
                                expanded: inspectorUi.audioExpanded
                                onExpandedChanged: inspectorUi.audioExpanded = expanded

                                AudioInspector { width: parent.width; compact: true }
                            }

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#C084FC"
                                title: qsTr("Audio Effects")
                                visible: root.tabVisible("audioEffects")
                                expanded: inspectorUi.audioFxExpanded || root.caps.indexOf("adj:audioEffects") >= 0
                                onExpandedChanged: inspectorUi.audioFxExpanded = expanded

                                AudioEffectsInspector {
                                    width: parent.width
                                    onBrowseAudioEffectsRequested: root.browseAudioEffectsRequested()
                                }
                            }
                        }
                    }
                }

                // EFFECTS tab: Applied Effects + Masks
                Loader {
                    width: tabColumn.width
                    active: root.showingResolveTab && root.resolveTab === "effects"
                    visible: active
                    sourceComponent: Component {
                        Column {
                            width: tabColumn.width
                            spacing: 4

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#A78BFA"
                                title: qsTr("Effects")
                                showSeparator: false
                                visible: root.tabVisible("effects")
                                expanded: inspectorUi.effectsExpanded
                                onExpandedChanged: inspectorUi.effectsExpanded = expanded

                                EffectsInspector {
                                    width: parent.width
                                    onBrowseEffectsRequested: root.browseEffectsRequested()
                                    onSaveEffectPresetRequested: function(effectIndex) {
                                        root.savePresetEffectIndex = effectIndex
                                        effectPresetNameDialog.openWith(
                                            effectIndex < 0 ? qsTr("Save effect preset")
                                                            : qsTr("Save effect as preset"),
                                            root.hasSelection ? root.clipData.name : "")
                                    }
                                }
                            }

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#A3E635"
                                title: qsTr("Masks")
                                visible: root.tabVisible("masks")
                                expanded: inspectorUi.masksExpanded || root.caps.indexOf("adj:mask") >= 0
                                onExpandedChanged: inspectorUi.masksExpanded = expanded

                                MasksInspector { width: parent.width }
                            }
                        }
                    }
                }

                // FILE tab: Real AssetView metadata + GeneralInspector (name, label, crop, trim)
                Loader {
                    width: tabColumn.width
                    active: root.showingResolveTab && root.resolveTab === "file"
                    visible: active
                    sourceComponent: Component {
                        Column {
                            width: tabColumn.width
                            spacing: 4

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#2DD4BF"
                                title: qsTr("File Info")
                                showSeparator: false
                                visible: !!root.sourceAsset && root.sourceAsset.id !== ""
                                expanded: inspectorUi.fileInfoExpanded
                                onExpandedChanged: inspectorUi.fileInfoExpanded = expanded

                                Column {
                                    width: parent.width
                                    spacing: 2

                                    ThemedLabel {
                                        width: parent.width
                                        visible: !!root.sourceAsset && root.sourceAsset.name.length > 0
                                        text: qsTr("File: %1").arg(root.sourceAsset ? root.sourceAsset.name : "")
                                        elide: Text.ElideMiddle
                                        size: "xs"
                                        tone: "default"
                                    }
                                    ThemedLabel {
                                        width: parent.width
                                        visible: !!root.sourceAsset && root.sourceAsset.width > 0 && root.sourceAsset.height > 0
                                        text: qsTr("Resolution: %1 × %2")
                                              .arg(root.sourceAsset ? root.sourceAsset.width : 0)
                                              .arg(root.sourceAsset ? root.sourceAsset.height : 0)
                                        size: "xs"
                                    }
                                    ThemedLabel {
                                        width: parent.width
                                        visible: !!root.sourceAsset && root.sourceAsset.fps > 0
                                        text: qsTr("Frame rate: %1 fps")
                                              .arg(root.sourceAsset ? Number(root.sourceAsset.fps).toFixed(2) : "0")
                                        size: "xs"
                                    }
                                    ThemedLabel {
                                        width: parent.width
                                        visible: !!root.sourceAsset && root.sourceAsset.sampleRate > 0
                                        text: qsTr("Sample rate: %1 Hz")
                                              .arg(root.sourceAsset ? root.sourceAsset.sampleRate : 0)
                                        size: "xs"
                                    }
                                    ThemedLabel {
                                        width: parent.width
                                        visible: !!root.sourceAsset && root.sourceAsset.duration.length > 0
                                        text: qsTr("Duration: %1").arg(root.sourceAsset ? root.sourceAsset.duration : "")
                                        size: "xs"
                                    }
                                    ThemedLabel {
                                        width: parent.width
                                        visible: !!root.sourceAsset && root.sourceAsset.path.length > 0
                                        text: qsTr("Path: %1").arg(root.sourceAsset ? root.sourceAsset.path : "")
                                        elide: Text.ElideMiddle
                                        size: "xs"
                                    }
                                }
                            }

                            CollapsibleSection {
                                width: parent.width
                                compact: true
                                accentColor: "#F472B6"
                                title: qsTr("Clip & Crop")
                                showSeparator: !!root.sourceAsset && root.sourceAsset.id !== ""
                                expanded: inspectorUi.generalDetailsExpanded
                                onExpandedChanged: inspectorUi.generalDetailsExpanded = expanded

                                GeneralInspector { width: parent.width }
                            }
                        }
                    }
                }

                // Only the open tab is instantiated. Hidden inspectors used to stay alive and
                // re-read the whole selected clip on every edit; the view state that has to
                // outlive a tab switch is kept in inspectorUi instead.
                Loader {
                    active: !root.showingResolveTab && root.currentTabId === "general"
                    visible: active
                    sourceComponent: Component { GeneralInspector { width: tabColumn.width } }
                }

                Loader {
                    id: textLoader
                    active: root.currentTabId === "text"
                    visible: active
                    sourceComponent: Component {
                        TextInspector {
                            width: tabColumn.width
                            textTab: inspectorUi.textTab
                            animSlot: inspectorUi.animSlot
                            animCategory: inspectorUi.animCategory
                            expandedLayerIds: inspectorUi.textExpandedLayerIds
                            contentFieldHeight: inspectorUi.contentFieldHeight
                            onTextTabChanged: inspectorUi.textTab = textTab
                            onAnimSlotChanged: inspectorUi.animSlot = animSlot
                            onAnimCategoryChanged: inspectorUi.animCategory = animCategory
                            onExpandedLayerIdsChanged: inspectorUi.textExpandedLayerIds = expandedLayerIds
                            onContentFieldHeightChanged: inspectorUi.contentFieldHeight = contentFieldHeight
                        }
                    }
                }

                Loader {
                    active: !root.showingResolveTab && root.currentTabId === "transform"
                    visible: active
                    sourceComponent: Component {
                        TransformInspector {
                            width: tabColumn.width
                            positionLinked: EditorState.positionLinked
                            onPositionLinkedChanged: EditorState.positionLinked = positionLinked
                        }
                    }
                }

                Loader {
                    active: root.currentTabId === "camera"
                    visible: active
                    sourceComponent: Component { CameraInspector { width: tabColumn.width } }
                }

                Loader {
                    active: root.currentTabId === "light"
                    visible: active
                    sourceComponent: Component { LightInspector { width: tabColumn.width } }
                }

                Loader {
                    active: root.currentTabId === "environment"
                    visible: active
                    sourceComponent: Component { EnvironmentInspector { width: tabColumn.width } }
                }

                Loader {
                    active: !root.showingResolveTab && root.currentTabId === "stabilize"
                    visible: active
                    sourceComponent: Component { StabilizeInspector { width: tabColumn.width } }
                }

                Loader {
                    active: root.currentTabId === "animation"
                    visible: active
                    sourceComponent: Component { AnimationInspector { width: tabColumn.width } }
                }

                Loader {
                    active: !root.showingResolveTab && root.currentTabId === "audio"
                    visible: active
                    sourceComponent: Component { AudioInspector { width: tabColumn.width } }
                }

                Loader {
                    active: !root.showingResolveTab && root.currentTabId === "speed"
                    visible: active
                    sourceComponent: Component { SpeedFadeInspector { width: tabColumn.width } }
                }

                // Its kind box and duration field commit on their own (activate / editing
                // finished), so nothing is lost when the tab switch destroys it.
                Loader {
                    active: root.currentTabId === "transition"
                    visible: active
                    sourceComponent: Component { TransitionInspector { width: tabColumn.width } }
                }

                Loader {
                    active: !root.showingResolveTab && root.currentTabId === "blending"
                    visible: active
                    sourceComponent: Component { BlendingInspector { width: tabColumn.width } }
                }

                Loader {
                    active: root.currentTabId === "shape"
                    visible: active
                    sourceComponent: Component {
                        ShapeInspector {
                            width: tabColumn.width
                            expandedLayerIds: inspectorUi.shapeExpandedLayerIds
                            onExpandedLayerIdsChanged: inspectorUi.shapeExpandedLayerIds = expandedLayerIds
                        }
                    }
                }

                Loader {
                    active: root.currentTabId === "vector"
                    visible: active
                    sourceComponent: Component { VectorInspector { width: tabColumn.width } }
                }

                Loader {
                    active: root.currentTabId === "model3d"
                    visible: active
                    sourceComponent: Component { Model3DInspector { width: tabColumn.width } }
                }

                Loader {
                    active: root.currentTabId === "procedural"
                    visible: active
                    sourceComponent: Component { ProceduralInspector { width: tabColumn.width } }
                }

                Loader {
                    active: root.currentTabId === "generator"
                    visible: active
                    sourceComponent: Component { GeneratorInspector { width: tabColumn.width } }
                }

                Loader {
                    active: root.currentTabId === "pdf"
                    visible: active
                    sourceComponent: Component { PdfInspector { width: tabColumn.width } }
                }

                Loader {
                    active: !root.showingResolveTab && root.currentTabId === "masks"
                    visible: active
                    sourceComponent: Component { MasksInspector { width: tabColumn.width } }
                }

                Loader {
                    active: !root.showingResolveTab && root.currentTabId === "effects"
                    visible: active
                    sourceComponent: Component {
                        EffectsInspector {
                            width: tabColumn.width
                            onBrowseEffectsRequested: root.browseEffectsRequested()
                            onSaveEffectPresetRequested: function(effectIndex) {
                                root.savePresetEffectIndex = effectIndex
                                effectPresetNameDialog.openWith(
                                    effectIndex < 0 ? qsTr("Save effect preset")
                                                    : qsTr("Save effect as preset"),
                                    root.hasSelection ? root.clipData.name : "")
                            }
                        }
                    }
                }

                Loader {
                    active: !root.showingResolveTab && root.currentTabId === "audioEffects"
                    visible: active
                    sourceComponent: Component {
                        AudioEffectsInspector {
                            width: tabColumn.width
                            onBrowseAudioEffectsRequested: root.browseAudioEffectsRequested()
                        }
                    }
                }
            }
        }

        Loader {
            anchors.top: suggestionStrip.bottom
            anchors.left: railDivider.right
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            active: root.currentTabId === "captions"
            visible: active
            sourceComponent: Component { CaptionStyleGallery { } }
        }

        // Full-height editor with its own internal cue list scrolling, so it
        // sits beside the tab Flickable rather than inside it.
        Loader {
            anchors.top: suggestionStrip.bottom
            anchors.left: railDivider.right
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            active: root.currentTabId === "subtitles"
            visible: active
            sourceComponent: Component {
                SubtitleEditor {
                    clipData: root.clipData
                    formatSeconds: root.formatSeconds
                    compactEdit: root.sheetMode
                    onCueEditRequested: index => root.cueEditRequested(index)
                }
            }
        }
    }

    NameDialog {
        id: effectPresetNameDialog
        placeholder: qsTr("My look")
        onSubmitted: function(name) {
            if (root.savePresetEffectIndex < 0)
                EditorState.saveClipEffectsAsPreset(EditorState.selectedTrack,
                                                    EditorState.selectedClip, name)
            else
                EditorState.saveEffectAsPreset(EditorState.selectedTrack,
                                               EditorState.selectedClip,
                                               root.savePresetEffectIndex, name)
            root.savePresetEffectIndex = -1
        }
        onRejected: root.savePresetEffectIndex = -1
    }
}
