pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Drift

PanelFrame {
    id: root
    SearchAnchor {
        searchId: "color-grade"
        title: qsTr("Color grade")
        keywords: "grade color workspace open"
        searchTarget: "panel:color#color-grade"
    }

    property bool shown: false

    readonly property var colorState: EditorState.color
    readonly property colorTarget target: colorState.target
    readonly property bool hasTarget: !!target.hasTarget
    readonly property var animatedKeys: target.animatedKeys || ([])
    property int tab: 0
    property var live: ({})
    property var expanded: ({})
    property var finishingSpecs: ({})
    property string applyStatus: ""
    property bool includeFinishing: false
    property bool compareWasOn: false
    property real compareDownAt: 0
    readonly property real bodyW: content.width
    readonly property real bodyH: body.height
    readonly property bool wide: bodyW >= 560

    readonly property var tabs: [qsTr("Basic"), qsTr("Wheels"), qsTr("Curves"), qsTr("HSL"), qsTr("Finishing")]
    readonly property var lightSliders: [
        { key: "exposure", label: qsTr("Exposure"), from: -4, to: 4, def: 0, curvePower: 2 },
        { key: "contrast", label: qsTr("Contrast"), from: -1, to: 1, def: 0 },
        { key: "highlights", label: qsTr("Highlights"), from: -1, to: 1, def: 0 },
        { key: "shadows", label: qsTr("Shadows"), from: -1, to: 1, def: 0 },
        { key: "whites", label: qsTr("Whites"), from: -1, to: 1, def: 0 },
        { key: "blacks", label: qsTr("Blacks"), from: -1, to: 1, def: 0 }
    ]
    readonly property var colorSliders: [
        { key: "temperature", label: qsTr("Temperature"), from: -1, to: 1, def: 0,
          gradient: Theme.c.colorGradeTracks.temperature },
        { key: "tint", label: qsTr("Tint"), from: -1, to: 1, def: 0,
          gradient: Theme.c.colorGradeTracks.tint },
        { key: "saturation", label: qsTr("Saturation"), from: 0, to: 2, def: 1 },
        { key: "vibrance", label: qsTr("Vibrance"), from: -1, to: 1, def: 0 }
    ]
    readonly property var wheels: [
        { label: qsTr("Shadows"), key: "lift" },
        { label: qsTr("Midtones"), key: "gamma" },
        { label: qsTr("Highlights"), key: "gain" }
    ]
    readonly property var curveKeys: ({ master: "curveMaster", r: "curveR", g: "curveG", b: "curveB" })
    readonly property var hueCurveKeys: ({ hue: "curveHueHue", sat: "curveHueSat", lum: "curveHueLum" })
    readonly property var hslBands: [
        { name: "red", param: "Red", label: qsTr("Red"), hue: 0 },
        { name: "orange", param: "Orange", label: qsTr("Orange"), hue: 30 },
        { name: "yellow", param: "Yellow", label: qsTr("Yellow"), hue: 60 },
        { name: "green", param: "Green", label: qsTr("Green"), hue: 120 },
        { name: "aqua", param: "Aqua", label: qsTr("Aqua"), hue: 180 },
        { name: "blue", param: "Blue", label: qsTr("Blue"), hue: 225 },
        { name: "purple", param: "Purple", label: qsTr("Purple"), hue: 270 },
        { name: "magenta", param: "Magenta", label: qsTr("Magenta"), hue: 300 }
    ]
    readonly property var hslSliders: [
        { suffix: "Hue", label: qsTr("Hue") },
        { suffix: "Sat", label: qsTr("Saturation") },
        { suffix: "Lum", label: qsTr("Luminance") }
    ]
    property int hslBand: 0
    readonly property var qualifierSliders: [
        { key: "qualifierHue", label: qsTr("Hue Centre"), from: 0, to: 360, def: 180, step: 1, decimals: 0, rainbow: true },
        { key: "qualifierHueWidth", label: qsTr("Hue Width"), from: 0, to: 360, def: 360, step: 1, decimals: 0 },
        { key: "qualifierHueSoft", label: qsTr("Hue Softness"), from: 0, to: 180, def: 30, step: 1, decimals: 0 },
        { key: "qualifierSatLow", label: qsTr("Saturation Low"), from: 0, to: 1, def: 0, step: 0.01, decimals: 2 },
        { key: "qualifierSatHigh", label: qsTr("Saturation High"), from: 0, to: 1, def: 1, step: 0.01, decimals: 2 },
        { key: "qualifierSatSoft", label: qsTr("Saturation Softness"), from: 0, to: 1, def: 0.1, step: 0.01, decimals: 2 },
        { key: "qualifierLumLow", label: qsTr("Luminance Low"), from: 0, to: 1, def: 0, step: 0.01, decimals: 2 },
        { key: "qualifierLumHigh", label: qsTr("Luminance High"), from: 0, to: 1, def: 1, step: 0.01, decimals: 2 },
        { key: "qualifierLumSoft", label: qsTr("Luminance Softness"), from: 0, to: 1, def: 0.1, step: 0.01, decimals: 2 }
    ]
    readonly property var qualifierSwitches: [
        { key: "qualifierInvert", label: qsTr("Invert") },
        { key: "qualifierShowMatte", label: qsTr("Show matte") }
    ]
    readonly property var finishingNames: ({
        "film_grain": qsTr("Film Grain"),
        "bloom_glow": qsTr("Glow"),
        "chromatic_aberration": qsTr("Chromatic Aberration"),
        "stylize.vignette": qsTr("Vignette"),
        "halation": qsTr("Halation")
    })
    readonly property var finishingHints: ({
        "film_grain": qsTr("Adds film-like noise"),
        "bloom_glow": qsTr("Soft glow around bright areas"),
        "chromatic_aberration": qsTr("Color fringing at the edges"),
        "stylize.vignette": qsTr("Darkens the corners"),
        "halation": qsTr("Red glow around highlights, like film")
    })

    readonly property var modifiedGroups: target.modifiedGroups || ([])
    readonly property bool lightModified: modifiedGroups.indexOf("Light") >= 0
    readonly property bool colorModified: modifiedGroups.indexOf("Color") >= 0
    readonly property bool lookModified: modifiedGroups.indexOf("Look") >= 0
    readonly property bool cstModified: modifiedGroups.indexOf("CST") >= 0
    readonly property bool wheelsModified: modifiedGroups.indexOf("Wheels") >= 0
    readonly property bool curvesAreModified: modifiedGroups.indexOf("Curves") >= 0
    readonly property bool hueCurvesAreModified: modifiedGroups.indexOf("Hue Curves") >= 0
    readonly property bool hslModified: modifiedGroups.indexOf("HSL") >= 0
    readonly property bool qualifierModified: modifiedGroups.indexOf("Qualifier") >= 0

    readonly property var cstPresets: [
        { id: "", label: qsTr("Custom") },
        { id: "rec709", label: qsTr("Standard Rec.709") },
        { id: "dlog", label: qsTr("DJI D-Log to Rec.709") },
        { id: "dlogm", label: qsTr("DJI D-Log M to Rec.709") },
        { id: "dgamut", label: qsTr("DJI D-Gamut to Rec.709") },
        { id: "slog2", label: qsTr("Sony S-Log2 to Rec.709") },
        { id: "slog3", label: qsTr("Sony S-Log3 to Rec.709") },
        { id: "clog", label: qsTr("Canon C-Log to Rec.709") },
        { id: "clog2", label: qsTr("Canon C-Log2 to Rec.709") },
        { id: "clog3", label: qsTr("Canon C-Log3 to Rec.709") },
        { id: "vlog", label: qsTr("Panasonic V-Log to Rec.709") },
        { id: "logc3", label: qsTr("ARRI LogC to Rec.709") },
        { id: "bmd5", label: qsTr("Blackmagic Film to Rec.709") },
        { id: "hdr_pq", label: qsTr("HDR PQ Output") },
        { id: "hdr_hlg", label: qsTr("HDR HLG Output") }
    ]
    readonly property var cstInputSpaces: [
        qsTr("Rec.709"),
        qsTr("Rec.2020"),
        qsTr("DCI-P3"),
        qsTr("sRGB"),
        qsTr("DaVinci Wide Gamut"),
        qsTr("ARRI Wide Gamut"),
        qsTr("Sony S-Gamut3.Cine"),
        qsTr("Canon Cinema Gamut"),
        qsTr("Blackmagic Wide Gamut"),
        qsTr("DJI D-Gamut"),
        qsTr("DJI D-Log M Gamut"),
        qsTr("Sony S-Gamut"),
        qsTr("Panasonic V-Gamut")
    ]
    readonly property var cstInputGammas: [
        qsTr("Rec.709"),
        qsTr("Gamma 2.4"),
        qsTr("Gamma 2.2"),
        qsTr("sRGB"),
        qsTr("Cineon Film Log"),
        qsTr("ARRI LogC3"),
        qsTr("ARRI LogC4"),
        qsTr("Sony S-Log3"),
        qsTr("Canon Log 2"),
        qsTr("Canon Log 3"),
        qsTr("Blackmagic Film Gen 5"),
        qsTr("DaVinci Intermediate"),
        qsTr("DJI D-Log"),
        qsTr("DJI D-Log M"),
        qsTr("Sony S-Log2"),
        qsTr("Canon Log"),
        qsTr("Panasonic V-Log")
    ]
    readonly property var cstOutputSpaces: [
        qsTr("Rec.709"),
        qsTr("Rec.2020"),
        qsTr("DCI-P3"),
        qsTr("sRGB"),
        qsTr("DaVinci Wide Gamut")
    ]
    readonly property var cstOutputGammas: [
        qsTr("Gamma 2.4"),
        qsTr("Gamma 2.2"),
        qsTr("Rec.709"),
        qsTr("sRGB"),
        qsTr("PQ (ST 2084)"),
        qsTr("HLG")
    ]
    readonly property var cstToneMaps: [
        qsTr("DaVinci-style"),
        qsTr("Reinhard"),
        qsTr("Hable"),
        qsTr("Simple"),
        qsTr("None")
    ]
    readonly property var cstGamutMaps: [
        qsTr("None"),
        qsTr("Saturation Compression"),
        qsTr("Luminance-Preserving")
    ]
    readonly property string cstSourceClipId: target.sourceClipId || ""
    property var cstMeta: ({ detected: false, inputSpace: -1, inputGamma: -1, summary: "" })
    onCstSourceClipIdChanged: {
        cstMeta = cstSourceClipId.length > 0
                  ? colorState.suggestCstFromMetadata()
                  : ({ detected: false, inputSpace: -1, inputGamma: -1, summary: "" })
    }

    function cstPresetIndex() {
        if (!root.target.param("cstEnabled"))
            return 0
        const inS = Math.round(root.target.param("cstInputSpace") ?? 0)
        const inG = Math.round(root.target.param("cstInputGamma") ?? 0)
        const outS = Math.round(root.target.param("cstOutputSpace") ?? 0)
        const outG = Math.round(root.target.param("cstOutputGamma") ?? 0)
        if (outS === 1 && outG === 4) return 13
        if (outS === 1 && outG === 5) return 14
        if (outS === 0 && outG === 0) {
            if (inS === 0 && inG === 0) return 1
            if (inS === 9 && inG === 12) return 2
            if (inS === 10 && inG === 13) return 3
            if (inS === 9 && inG === 0) return 4
            if (inS === 11 && inG === 14) return 5
            if (inS === 6 && inG === 7) return 6
            if (inS === 7 && inG === 15) return 7
            if (inS === 7 && inG === 8) return 8
            if (inS === 7 && inG === 9) return 9
            if (inS === 12 && inG === 16) return 10
            if (inS === 5 && inG === 5) return 11
            if (inS === 8 && inG === 10) return 12
        }
        return 0
    }

    function isAnimated(key) {
        return animatedKeys.indexOf(key) >= 0
    }

    function finishingAnimated(entry, key) {
        return (entry.animatedKeys || []).indexOf(key) >= 0
    }

    function setLive(key, v) {
        const next = Object.assign({}, live)
        next[key] = v
        live = next
    }

    function clearLive(key) {
        const next = Object.assign({}, live)
        delete next[key]
        live = next
    }

    function liveOr(key, fallback) {
        return live[key] !== undefined ? live[key] : fallback
    }

    function finishingEntry(id) {
        return target.finishingEntry(id)
    }

    function isExpanded(id) {
        return expanded[id] === undefined ? true : expanded[id]
    }

    function toggleExpanded(id) {
        const next = Object.assign({}, expanded)
        next[id] = !isExpanded(id)
        expanded = next
    }

    property var secExpanded: ({ basic: true, cst: false, curves: false, wheels: false, hsl: false, finishing: false })

    function sectionOpen(id) {
        return !!secExpanded[id]
    }

    function setSectionOpen(id, on) {
        if (!!secExpanded[id] === on)
            return
        const next = Object.assign({}, secExpanded)
        next[id] = on
        secExpanded = next
    }

    function setBypass(on) {
        if (colorState.bypass !== on)
            colorState.bypass = on
    }

    function hslBandModified(param) {
        return (target.modifiedHslBands || []).indexOf(param) >= 0
    }

    function resetHslBand() {
        const band = hslBands[hslBand]
        colorState.resetHslBand(band.param, band.label)
    }

    function selectHslBand(i) {
        hslBand = i
        bandRepeater.itemAt(i)?.forceActiveFocus()
    }

    function hslTrackGradient(suffix) {
        const hue = hslBands[hslBand].hue
        const shade = d => Qt.hsla((((hue + d) % 360) + 360) % 360 / 360, 1, 0.5, 1)
        if (suffix === "Hue")
            return [shade(-30), shade(0), shade(30)]
        if (suffix === "Sat")
            return [Qt.hsla(0, 0, 0.5, 1), shade(0)]
        return [Theme.c.colorGradeTracks.luma[0], shade(0), Theme.c.colorGradeTracks.luma[1]]
    }

    function resetCurrentTab() {
        colorState.resetGroups(["Light", "Color", "Look"])
    }

    focus: true
    activeFocusOnTab: true
    readonly property string scope: "color"
    readonly property int priority: 7
    function handleAction(id) {
        if (!root.visible || id !== "color.toggleBypass")
            return false
        root.setBypass(!root.colorState.bypass)
        return true
    }
    onVisibleChanged: {
        if (root.visible)
            ShellBridge.registerActionHandler(root)
        else
            ShellBridge.unregisterActionHandler(root)
    }

    onShownChanged: {
        if (!root.shown)
            root.setBypass(false)
    }
    function applyPanelRequest() {
        const request = ShellBridge.panelRequest
        if (!request || request.panel !== "color")
            return
        ShellBridge.panelRequest = null
        if (request.tab >= 0) {
            root.tab = request.tab
            const map = ["basic", "wheels", "curves", "hsl", "finishing"]
            if (request.tab < map.length)
                root.setSectionOpen(map[request.tab], true)
        }
    }
    Connections {
        target: ShellBridge
        function onPanelRequestChanged() { root.applyPanelRequest() }
    }
    Component.onCompleted: {
        if (root.visible)
            ShellBridge.registerActionHandler(root)
        applyPanelRequest()
        const specs = {}
        const catalog = colorState.finishingCatalog()
        for (let i = 0; i < catalog.length; ++i)
            specs[catalog[i].id] = colorState.finishingParamSpecs(catalog[i].id)
        finishingSpecs = specs
        if (cstSourceClipId.length > 0)
            cstMeta = colorState.suggestCstFromMetadata()
    }
    Component.onDestruction: {
        ShellBridge.unregisterActionHandler(root)
        setBypass(false)
    }

    TapHandler {
        acceptedButtons: Qt.LeftButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: {
            if (!content.activeFocus)
                root.forceActiveFocus()
        }
    }

    Timer {
        id: statusTimer
        interval: 3000
        onTriggered: root.applyStatus = ""
    }

    component SectionHeader: Item {
        id: section
        property string title: ""
        property bool modified: true
        property color neonColor: "#F5B942"
        signal resetRequested()
        width: parent ? parent.width : 200
        height: 24

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusSm
            color: Theme.panelAccent
            border.width: 1
            border.color: Qt.lighter(Theme.panelBorder, 1.25)
        }

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: section.title
            color: Qt.lighter(section.neonColor, 1.2)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeXs
            font.weight: Font.Medium
        }

        IconButton {
            anchors.right: parent.right
            anchors.rightMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            glyph: Theme.icons.reset
            tooltip: qsTr("Reset %1").arg(section.title)
            buttonSize: 18
            iconSize: 11
            enabled: section.modified
            onClicked: section.resetRequested()
        }
    }

    // Compact DaVinci Resolve top bar: clip name left, Compare/fx, Apply-to-all, Reset right.
    Rectangle {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 26
        color: "transparent"

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: actions.left
            anchors.leftMargin: 8
            anchors.rightMargin: 6
            text: root.hasTarget ? root.target.label : qsTr("Color Grading")
            color: Qt.lighter("#F472B6", 1.2)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeXs
            font.weight: Font.DemiBold
            elide: Text.ElideMiddle
        }

        Row {
            id: actions
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            visible: root.hasTarget

            SearchAnchor {
                searchId: "color-compare"
                title: qsTr("Compare")
                keywords: "before after bypass original"
                searchTarget: "panel:color#color-compare"
                target: compareButton
            }
            IconButton {
                id: compareButton
                glyph: Theme.icons.eye
                buttonSize: 22
                iconSize: 13
                active: !root.colorState.bypass
                tooltip: root.colorState.bypass
                         ? qsTr("Grade bypassed — click to show grade (\\ key)")
                         : qsTr("Click to compare original. Hold to peek (\\ key)")
                onPressed: {
                    root.compareWasOn = root.colorState.bypass
                    root.compareDownAt = Date.now()
                    root.setBypass(true)
                }
                onReleased: {
                    const held = Date.now() - root.compareDownAt
                    root.setBypass(held > 300 ? root.compareWasOn : !root.compareWasOn)
                }
                onCanceled: root.setBypass(root.compareWasOn)
            }

            SearchAnchor {
                searchId: "color-apply-all"
                title: qsTr("Apply to all clips")
                keywords: "grade timeline all clips copy"
                searchTarget: "panel:color#color-apply-all"
                target: applyAllButton
            }
            IconButton {
                id: applyAllButton
                glyph: Theme.icons.copy
                buttonSize: 22
                iconSize: 13
                enabled: !!root.target.canApplyToAll
                tooltip: root.target.canApplyToAll
                         ? qsTr("Apply this grade to all clips")
                         : qsTr("Select a clip to copy its grade to the others")
                onClicked: applyDialog.open()
            }

            IconButton {
                id: resetButton
                glyph: Theme.icons.reset
                buttonSize: 22
                iconSize: 13
                tooltip: qsTr("Reset")
                onClicked: resetMenu.popup()

                ThemedContextMenu {
                    id: resetMenu
                    ThemedMenuItem {
                        text: qsTr("Reset everything")
                        onTriggered: root.colorState.resetAll()
                    }
                    ThemedMenuItem {
                        text: qsTr("Reset Basic Correction")
                        onTriggered: root.colorState.resetGroups(["Light", "Color", "Look"])
                    }
                    ThemedMenuItem {
                        text: qsTr("Reset Color Space Transform")
                        onTriggered: root.colorState.resetGroup("CST")
                    }
                    ThemedMenuItem {
                        text: qsTr("Reset Curves")
                        onTriggered: root.colorState.resetGroups(["Curves", "Hue Curves"])
                    }
                    ThemedMenuItem {
                        text: qsTr("Reset Color Wheels")
                        onTriggered: root.colorState.resetGroup("Wheels")
                    }
                    ThemedMenuItem {
                        text: qsTr("Reset HSL Secondary")
                        onTriggered: root.colorState.resetGroups(["HSL", "Qualifier"])
                    }
                }
            }
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: Theme.c.propertiesPanel.border
        }
    }

    Column {
        id: notes
        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        anchors.topMargin: height > 0 ? 4 : 0
        spacing: 2
        visible: root.hasTarget

        Text {
            width: parent.width
            visible: root.applyStatus.length > 0
            text: root.applyStatus
            color: Theme.mutedForeground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeXs
        }

        Text {
            width: parent.width
            visible: (root.target.selectionCount ?? 0) > 1
            wrapMode: Text.WordWrap
            text: qsTr("Editing \"%1\" only. Use Apply to all to copy its grade.").arg(root.target.label)
            color: Theme.mutedForeground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeXs
        }

        RowLayout {
            id: playheadOutsideNote
            width: parent.width
            readonly property clipView selClip: EditorState.selectedClipData
            readonly property real playhead: EditorState.playheadSeconds
            readonly property bool outside: root.hasTarget
                                            && selClip.id !== ""
                                            && selClip.duration > 0
                                            && (playhead < selClip.start - 0.02
                                                || playhead > selClip.start + selClip.duration + 0.02)
            visible: outside
            spacing: 4

            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Playhead is outside this clip — preview & scopes show a different frame.")
                color: Theme.accent
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
            }
            ThemedButton {
                text: qsTr("Jump")
                onClicked: EditorState.playheadSeconds = playheadOutsideNote.selClip.start + 0.04
            }
        }

        RowLayout {
            width: parent.width
            visible: root.colorState.bypass
            spacing: 4

            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Grade bypassed (showing original).")
                color: Theme.mutedForeground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
            }
            ThemedButton {
                text: qsTr("Show grade")
                onClicked: root.setBypass(false)
            }
        }

        RowLayout {
            width: parent.width
            visible: !!root.target.hasGrade && root.target.gradeEnabled === false
            spacing: 4

            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("The grade is turned off.")
                color: Theme.mutedForeground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
            }
            ThemedButton {
                text: qsTr("Turn on")
                onClicked: root.colorState.enableGrade()
            }
        }

        RowLayout {
            width: parent.width
            visible: !!root.target.timelineGradeId
            spacing: 4

            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Timeline grade also applies.")
                color: Theme.mutedForeground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
            }
            ThemedButton {
                text: qsTr("Select it")
                onClicked: root.colorState.selectTimelineGrade()
            }
        }
    }

    Flickable {
        id: body
        anchors.top: notes.bottom
        anchors.topMargin: 2
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        visible: root.hasTarget
        clip: true
        contentWidth: width
        contentHeight: content.height + Theme.spacingLg
        boundsBehavior: Flickable.StopAtBounds
        property int dragLocks: 0
        interactive: dragLocks === 0
        ScrollBar.vertical: AppScrollBar { policy: ScrollBar.AsNeeded }

        FocusScope {
            id: content
            x: 8
            width: body.width - 16
            height: accordionCol.height
            opacity: root.colorState.bypass ? 0.5 : 1

            Column {
                id: accordionCol
                width: parent.width
                spacing: 4

                // ── 1. Basic Correction (Input LUT + Color + Light) ───────────────────
                CollapsibleSection {
                    width: parent.width
                    compact: true
                    title: qsTr("Basic Correction")
                    showSeparator: false
                    expanded: root.sectionOpen("basic")
                    onExpandedChanged: root.setSectionOpen("basic", expanded)

                    Column {
                        id: basicTab
                        width: parent.width
                        spacing: 4

                        // Input LUT selector bound directly to real colorState.looks
                        Item {
                            width: parent.width
                            height: Math.max(30, inputLutRow.implicitHeight + 6)

                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.radiusSm
                                color: Theme.panelAccent
                                border.width: 1
                                border.color: Qt.lighter(Theme.panelBorder, 1.25)
                            }

                            Row {
                                id: inputLutRow
                                x: 6
                                width: parent.width - 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4

                                Text {
                                    width: 74
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: qsTr("Input LUT")
                                    color: Qt.lighter("#22D3EE", 1.2)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.Medium
                                }

                                ThemedComboBox {
                                    id: inputLutCombo
                                    width: Math.max(80, parent.width - 78)
                                    model: root.colorState.looks
                                    textRole: "label"
                                    valueRole: "id"
                                    currentIndex: {
                                        const cur = root.target.param("look") || ""
                                        const list = root.colorState.looks
                                        for (let i = 0; i < list.length; ++i) {
                                            if (list[i].id === cur)
                                                return i
                                        }
                                        return 0
                                    }
                                    onActivated: root.colorState.setLook(String(currentValue || ""))
                                }
                            }
                        }

                        GradeSlider {
                            width: parent.width
                            compact: true
                            visible: (root.target.param("look") || "") !== ""
                            label: qsTr("Intensity")
                            from: 0
                            to: 1
                            defaultValue: 1
                            bipolar: false
                            animated: root.isAnimated("lookAmount")
                            value: root.liveOr("lookAmount", root.target.param("lookAmount") ?? 1)
                            onBegan: root.colorState.beginEdit(qsTr("Adjust %1").arg(label))
                            onMoved: v => {
                                root.setLive("lookAmount", v)
                                root.colorState.setParam("lookAmount", v)
                            }
                            onEnded: {
                                root.colorState.commitEdit()
                                root.clearLive("lookAmount")
                            }
                        }

                        SectionHeader {
                            title: qsTr("Color")
                            modified: root.colorModified
                            onResetRequested: root.colorState.resetGroup("Color")
                            SearchAnchor {
                                searchId: "color-temperature"
                                title: qsTr("Temperature")
                                keywords: "white balance warm cool kelvin"
                                searchTarget: "panel:color#tab=0/color-temperature"
                            }
                            SearchAnchor {
                                searchId: "color-tint"
                                title: qsTr("Tint")
                                keywords: "white balance green magenta"
                                searchTarget: "panel:color#tab=0/color-tint"
                            }
                            SearchAnchor {
                                searchId: "color-saturation"
                                title: qsTr("Saturation")
                                keywords: "color intensity"
                                searchTarget: "panel:color#tab=0/color-saturation"
                            }
                            SearchAnchor {
                                searchId: "color-vibrance"
                                title: qsTr("Vibrance")
                                keywords: "color saturation"
                                searchTarget: "panel:color#tab=0/color-vibrance"
                            }
                        }
                        Repeater {
                            model: root.colorSliders
                            delegate: GradeSlider {
                                required property var modelData
                                width: parent.width
                                compact: true
                                label: modelData.label
                                learnId: "color." + modelData.key
                                from: modelData.from
                                to: modelData.to
                                defaultValue: modelData.def
                                gradient: modelData.gradient || []
                                animated: root.isAnimated(modelData.key)
                                value: root.liveOr(modelData.key, root.target.param(modelData.key) ?? modelData.def)
                                onBegan: root.colorState.beginEdit(qsTr("Adjust %1").arg(label))
                                onMoved: v => {
                                    root.setLive(modelData.key, v)
                                    root.colorState.setParam(modelData.key, v)
                                }
                                onEnded: {
                                    root.colorState.commitEdit()
                                    root.clearLive(modelData.key)
                                }
                            }
                        }

                        SectionHeader {
                            title: qsTr("Light")
                            modified: root.lightModified
                            onResetRequested: root.colorState.resetGroup("Light")
                            SearchAnchor {
                                searchId: "color-exposure"
                                title: qsTr("Exposure")
                                keywords: "light brightness"
                                searchTarget: "panel:color#tab=0/color-exposure"
                            }
                            SearchAnchor {
                                searchId: "color-contrast"
                                title: qsTr("Contrast")
                                keywords: "light"
                                searchTarget: "panel:color#tab=0/color-contrast"
                            }
                            SearchAnchor {
                                searchId: "color-highlights"
                                title: qsTr("Highlights")
                                keywords: "light bright"
                                searchTarget: "panel:color#tab=0/color-highlights"
                            }
                            SearchAnchor {
                                searchId: "color-shadows"
                                title: qsTr("Shadows")
                                keywords: "light dark"
                                searchTarget: "panel:color#tab=0/color-shadows"
                            }
                            SearchAnchor {
                                searchId: "color-whites"
                                title: qsTr("Whites")
                                keywords: "light"
                                searchTarget: "panel:color#tab=0/color-whites"
                            }
                            SearchAnchor {
                                searchId: "color-blacks"
                                title: qsTr("Blacks")
                                keywords: "light"
                                searchTarget: "panel:color#tab=0/color-blacks"
                            }
                        }
                        Repeater {
                            model: root.lightSliders
                            delegate: GradeSlider {
                                id: lightSlider
                                required property var modelData
                                width: parent.width
                                compact: true
                                label: modelData.label
                                learnId: "color." + modelData.key
                                from: modelData.from
                                to: modelData.to
                                defaultValue: modelData.def
                                curvePower: modelData.curvePower ?? 1
                                animated: root.isAnimated(modelData.key)
                                value: root.liveOr(modelData.key, root.target.param(modelData.key) ?? modelData.def)
                                onBegan: root.colorState.beginEdit(qsTr("Adjust %1").arg(label))
                                onMoved: v => {
                                    root.setLive(modelData.key, v)
                                    root.colorState.setParam(modelData.key, v)
                                }
                                onEnded: {
                                    root.colorState.commitEdit()
                                    root.clearLive(modelData.key)
                                }
                            }
                        }
                    }
                }

                // ── 1b. Color Space Transform (CST) ───────────────────────────────────
                CollapsibleSection {
                    width: parent.width
                    compact: true
                    title: qsTr("Color Space Transform")
                    expanded: root.sectionOpen("cst")
                    onExpandedChanged: root.setSectionOpen("cst", expanded)

                    Column {
                        id: cstSection
                        width: parent.width
                        spacing: 4
                        readonly property bool cstOn: !!root.target.param("cstEnabled")
                        readonly property bool cstBypassed: !!root.target.param("cstBypass")
                        readonly property int outGammaIdx: Math.round(root.target.param("cstOutputGamma") ?? 0)
                        readonly property bool hdrOut: outGammaIdx === 4 || outGammaIdx === 5

                        SearchAnchor {
                            searchId: "color-cst"
                            title: qsTr("Color Space Transform")
                            keywords: "cst color space transform log slog3 clog logc bmd rec709 rec2020 pq hlg tone map gamut"
                            searchTarget: "panel:color#color-cst"
                        }

                        // Enable / Bypass / Reset bar
                        Rectangle {
                            width: parent.width
                            height: 30
                            radius: Theme.radiusSm
                            color: Theme.panelAccent
                            border.width: 1
                            border.color: cstSection.cstOn && !cstSection.cstBypassed
                                          ? Qt.lighter("#22D3EE", 1.1)
                                          : Qt.lighter(Theme.panelBorder, 1.25)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 4
                                spacing: 6

                                Text {
                                    text: cstSection.cstOn
                                          ? (cstSection.cstBypassed ? qsTr("Bypassed") : qsTr("Active"))
                                          : qsTr("Off")
                                    color: cstSection.cstOn && !cstSection.cstBypassed
                                           ? Qt.lighter("#22D3EE", 1.2)
                                           : Theme.mutedForeground
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.Medium
                                    Layout.fillWidth: true
                                }

                                ThemedSwitch {
                                    id: cstEnableSwitch
                                    onToggled: {
                                        const enable = !cstSection.cstOn
                                        root.colorState.beginEdit(qsTr("Color Space Transform"))
                                        root.colorState.setParam("cstEnabled", enable ? 1 : 0)
                                        if (enable)
                                            root.colorState.setParam("cstBypass", 0)
                                        root.colorState.commitEdit()
                                    }
                                    Binding on checked {
                                        value: cstSection.cstOn
                                        restoreMode: Binding.RestoreNone
                                    }
                                }

                                ThemedButton {
                                    id: cstBypassBtn
                                    text: qsTr("Bypass")
                                    enabled: cstSection.cstOn
                                    checkable: true
                                    onClicked: root.colorState.setParam("cstBypass", cstSection.cstBypassed ? 0 : 1)
                                    Binding on checked {
                                        value: cstSection.cstBypassed
                                        restoreMode: Binding.RestoreNone
                                    }
                                }

                                IconButton {
                                    glyph: Theme.icons.reset
                                    buttonSize: 22
                                    iconSize: 13
                                    enabled: root.cstModified
                                    tooltip: qsTr("Reset Color Space Transform")
                                    onClicked: root.colorState.resetGroup("CST")
                                }
                            }
                        }

                        // Preset selector
                        Rectangle {
                            width: parent.width
                            height: Math.max(30, cstPresetRow.implicitHeight + 6)
                            radius: Theme.radiusSm
                            color: Theme.panelAccent
                            border.width: 1
                            border.color: Qt.lighter(Theme.panelBorder, 1.25)

                            RowLayout {
                                id: cstPresetRow
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                spacing: 6

                                Text {
                                    Layout.preferredWidth: 88
                                    text: qsTr("Preset")
                                    color: Qt.lighter("#22D3EE", 1.2)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                ThemedComboBox {
                                    Layout.fillWidth: true
                                    model: root.cstPresets
                                    textRole: "label"
                                    valueRole: "id"
                                    currentIndex: root.cstPresetIndex()
                                    onActivated: {
                                        const pid = String(currentValue || "")
                                        if (pid.length > 0)
                                            root.colorState.applyCstPreset(pid)
                                    }
                                }
                            }
                        }

                        // Metadata auto-suggestion (shown only when video tags exist; never forced)
                        Rectangle {
                            width: parent.width
                            visible: !!root.cstMeta && (root.cstMeta.summary || "").length > 0
                            height: visible ? Math.max(28, cstMetaRow.implicitHeight + 8) : 0
                            radius: Theme.radiusSm
                            color: Theme.panelAccent
                            border.width: 1
                            border.color: Qt.lighter(Theme.panelBorder, 1.25)

                            RowLayout {
                                id: cstMetaRow
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 4
                                spacing: 6

                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: qsTr("Detected: %1").arg(root.cstMeta.summary || "")
                                    color: Theme.mutedForeground
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                }

                                ThemedButton {
                                    text: qsTr("Apply")
                                    visible: !!root.cstMeta && !!root.cstMeta.detected
                                    onClicked: {
                                        root.colorState.beginEdit(qsTr("Apply detected input profile"))
                                        root.colorState.setParam("cstEnabled", 1)
                                        root.colorState.setParam("cstBypass", 0)
                                        if (root.cstMeta.inputSpace >= 0)
                                            root.colorState.setParam("cstInputSpace", root.cstMeta.inputSpace)
                                        if (root.cstMeta.inputGamma >= 0)
                                            root.colorState.setParam("cstInputGamma", root.cstMeta.inputGamma)
                                        root.colorState.commitEdit()
                                    }
                                }
                            }
                        }

                        // 1. Input Color Space
                        Rectangle {
                            width: parent.width
                            height: Math.max(30, cstInSpaceRow.implicitHeight + 6)
                            radius: Theme.radiusSm
                            color: Theme.panelAccent
                            border.width: 1
                            border.color: Qt.lighter(Theme.panelBorder, 1.25)
                            opacity: cstSection.cstOn && !cstSection.cstBypassed ? 1.0 : 0.65

                            RowLayout {
                                id: cstInSpaceRow
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                spacing: 6

                                Text {
                                    Layout.preferredWidth: 88
                                    text: qsTr("Input Space")
                                    color: Qt.lighter("#22D3EE", 1.2)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                ThemedComboBox {
                                    Layout.fillWidth: true
                                    model: root.cstInputSpaces
                                    currentIndex: Math.max(0, Math.min(root.cstInputSpaces.length - 1, Math.round(root.target.param("cstInputSpace") ?? 0)))
                                    onActivated: {
                                        root.colorState.beginEdit(qsTr("Input Color Space"))
                                        root.colorState.setParam("cstEnabled", 1)
                                        root.colorState.setParam("cstBypass", 0)
                                        root.colorState.setParam("cstInputSpace", currentIndex)
                                        root.colorState.commitEdit()
                                    }
                                }
                            }
                        }

                        // 2. Input Gamma
                        Rectangle {
                            width: parent.width
                            height: Math.max(30, cstInGammaRow.implicitHeight + 6)
                            radius: Theme.radiusSm
                            color: Theme.panelAccent
                            border.width: 1
                            border.color: Qt.lighter(Theme.panelBorder, 1.25)
                            opacity: cstSection.cstOn && !cstSection.cstBypassed ? 1.0 : 0.65

                            RowLayout {
                                id: cstInGammaRow
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                spacing: 6

                                Text {
                                    Layout.preferredWidth: 88
                                    text: qsTr("Input Gamma")
                                    color: Qt.lighter("#22D3EE", 1.2)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                ThemedComboBox {
                                    Layout.fillWidth: true
                                    model: root.cstInputGammas
                                    currentIndex: Math.max(0, Math.min(root.cstInputGammas.length - 1, Math.round(root.target.param("cstInputGamma") ?? 0)))
                                    onActivated: {
                                        root.colorState.beginEdit(qsTr("Input Gamma"))
                                        root.colorState.setParam("cstEnabled", 1)
                                        root.colorState.setParam("cstBypass", 0)
                                        root.colorState.setParam("cstInputGamma", currentIndex)
                                        root.colorState.commitEdit()
                                    }
                                }
                            }
                        }

                        // 3. Output Color Space
                        Rectangle {
                            width: parent.width
                            height: Math.max(30, cstOutSpaceRow.implicitHeight + 6)
                            radius: Theme.radiusSm
                            color: Theme.panelAccent
                            border.width: 1
                            border.color: Qt.lighter(Theme.panelBorder, 1.25)
                            opacity: cstSection.cstOn && !cstSection.cstBypassed ? 1.0 : 0.65

                            RowLayout {
                                id: cstOutSpaceRow
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                spacing: 6

                                Text {
                                    Layout.preferredWidth: 88
                                    text: qsTr("Output Space")
                                    color: Qt.lighter("#22D3EE", 1.2)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                ThemedComboBox {
                                    Layout.fillWidth: true
                                    model: root.cstOutputSpaces
                                    currentIndex: Math.max(0, Math.min(root.cstOutputSpaces.length - 1, Math.round(root.target.param("cstOutputSpace") ?? 0)))
                                    onActivated: {
                                        root.colorState.beginEdit(qsTr("Output Color Space"))
                                        root.colorState.setParam("cstEnabled", 1)
                                        root.colorState.setParam("cstBypass", 0)
                                        root.colorState.setParam("cstOutputSpace", currentIndex)
                                        root.colorState.commitEdit()
                                    }
                                }
                            }
                        }

                        // 4. Output Gamma
                        Rectangle {
                            width: parent.width
                            height: Math.max(30, cstOutGammaRow.implicitHeight + 6)
                            radius: Theme.radiusSm
                            color: Theme.panelAccent
                            border.width: 1
                            border.color: Qt.lighter(Theme.panelBorder, 1.25)
                            opacity: cstSection.cstOn && !cstSection.cstBypassed ? 1.0 : 0.65

                            RowLayout {
                                id: cstOutGammaRow
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                spacing: 6

                                Text {
                                    Layout.preferredWidth: 88
                                    text: qsTr("Output Gamma")
                                    color: Qt.lighter("#22D3EE", 1.2)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                ThemedComboBox {
                                    Layout.fillWidth: true
                                    model: root.cstOutputGammas
                                    currentIndex: Math.max(0, Math.min(root.cstOutputGammas.length - 1, Math.round(root.target.param("cstOutputGamma") ?? 0)))
                                    onActivated: {
                                        root.colorState.beginEdit(qsTr("Output Gamma"))
                                        root.colorState.setParam("cstEnabled", 1)
                                        root.colorState.setParam("cstBypass", 0)
                                        root.colorState.setParam("cstOutputGamma", currentIndex)
                                        root.colorState.commitEdit()
                                    }
                                }
                            }
                        }

                        // 5. Tone Mapping
                        Rectangle {
                            width: parent.width
                            height: Math.max(30, cstToneRow.implicitHeight + 6)
                            radius: Theme.radiusSm
                            color: Theme.panelAccent
                            border.width: 1
                            border.color: Qt.lighter(Theme.panelBorder, 1.25)
                            opacity: cstSection.cstOn && !cstSection.cstBypassed ? 1.0 : 0.65

                            RowLayout {
                                id: cstToneRow
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                spacing: 6

                                Text {
                                    Layout.preferredWidth: 88
                                    text: qsTr("Tone Mapping")
                                    color: Qt.lighter("#22D3EE", 1.2)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                ThemedComboBox {
                                    Layout.fillWidth: true
                                    model: root.cstToneMaps
                                    currentIndex: Math.max(0, Math.min(root.cstToneMaps.length - 1, Math.round(root.target.param("cstToneMap") ?? 0)))
                                    onActivated: {
                                        root.colorState.beginEdit(qsTr("Tone Mapping"))
                                        root.colorState.setParam("cstEnabled", 1)
                                        root.colorState.setParam("cstBypass", 0)
                                        root.colorState.setParam("cstToneMap", currentIndex)
                                        root.colorState.commitEdit()
                                    }
                                }
                            }
                        }

                        // 6. Gamut Mapping
                        Rectangle {
                            width: parent.width
                            height: Math.max(30, cstGamutRow.implicitHeight + 6)
                            radius: Theme.radiusSm
                            color: Theme.panelAccent
                            border.width: 1
                            border.color: Qt.lighter(Theme.panelBorder, 1.25)
                            opacity: cstSection.cstOn && !cstSection.cstBypassed ? 1.0 : 0.65

                            RowLayout {
                                id: cstGamutRow
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                spacing: 6

                                Text {
                                    Layout.preferredWidth: 88
                                    text: qsTr("Gamut Mapping")
                                    color: Qt.lighter("#22D3EE", 1.2)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeXs
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                }

                                ThemedComboBox {
                                    Layout.fillWidth: true
                                    model: root.cstGamutMaps
                                    currentIndex: Math.max(0, Math.min(root.cstGamutMaps.length - 1, Math.round(root.target.param("cstGamutMap") ?? 2)))
                                    onActivated: {
                                        root.colorState.beginEdit(qsTr("Gamut Mapping"))
                                        root.colorState.setParam("cstEnabled", 1)
                                        root.colorState.setParam("cstBypass", 0)
                                        root.colorState.setParam("cstGamutMap", currentIndex)
                                        root.colorState.commitEdit()
                                    }
                                }
                            }
                        }

                        // HDR Output Peak Luminance (visible when PQ or HLG output selected)
                        GradeSlider {
                            width: parent.width
                            compact: true
                            compactLabelWidth: 88
                            visible: cstSection.hdrOut
                            enabled: cstSection.cstOn
                            label: qsTr("Peak (nits)")
                            from: 100
                            to: 4000
                            defaultValue: 1000
                            stepSize: 50
                            decimals: 0
                            bipolar: false
                            animated: root.isAnimated("cstMaxNits")
                            value: root.liveOr("cstMaxNits", root.target.param("cstMaxNits") ?? 1000)
                            onBegan: root.colorState.beginEdit(qsTr("Adjust Peak Luminance"))
                            onMoved: v => {
                                root.setLive("cstMaxNits", v)
                                root.colorState.setParam("cstMaxNits", v)
                            }
                            onEnded: {
                                root.colorState.commitEdit()
                                root.clearLive("cstMaxNits")
                            }
                        }

                        Text {
                            width: parent.width
                            visible: cstSection.hdrOut
                            wrapMode: Text.WordWrap
                            text: qsTr("Reference white maps to 203 nits. Converting SDR footage into an HDR container does not create captured HDR highlight detail.")
                            color: Theme.mutedForeground
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeXs
                        }
                    }
                }

                // ── 2. Color Wheels (Lift / Gamma / Gain) ─────────────────────────────
                CollapsibleSection {
                    width: parent.width
                    compact: true
                    title: qsTr("Color Wheels")
                    expanded: root.sectionOpen("wheels")
                    onExpandedChanged: root.setSectionOpen("wheels", expanded)

                    Column {
                        id: wheelsTab
                        width: parent.width
                        spacing: 4

                SectionHeader {
                    title: qsTr("Wheels")
                    modified: root.wheelsModified
                    onResetRequested: root.colorState.resetGroup("Wheels")
                    SearchAnchor {
                        searchId: "color-wheels"
                        title: qsTr("Color wheels")
                        keywords: "lift gamma gain shadows midtones highlights"
                        searchTarget: "panel:color#tab=1/color-wheels"
                    }
                }
                Item {
                    width: parent.width
                    height: wheelGrid.implicitHeight

                    GridLayout {
                        id: wheelGrid
                        readonly property real gap: Theme.spacingLg
                        readonly property real minWheel: 112
                        readonly property real maxWheel: 240
                        readonly property int cols: wheelsTab.width >= 3 * minWheel + 2 * gap ? 3
                                                  : wheelsTab.width >= 2 * minWheel + gap ? 2 : 1
                        readonly property int wheelRows: Math.ceil(3 / cols)
                        readonly property real availH: root.bodyH - Theme.controlHeightSm - Theme.spacingMd
                                                       - Theme.spacingLg * 2
                        readonly property real byWidth: (wheelsTab.width - (cols - 1) * gap) / cols
                        readonly property real byHeight: (availH - (wheelRows - 1) * gap) / wheelRows - wheelProbe.chromeHeight
                        readonly property real wheelSize: Math.floor(Math.max(minWheel, Math.min(maxWheel, byWidth, byHeight)))
                        anchors.horizontalCenter: parent.horizontalCenter
                        columns: cols
                        columnSpacing: gap
                        rowSpacing: gap

                        Repeater {
                            model: root.wheels
                            delegate: ColorWheel {
                                id: wheel
                                required property var modelData
                                required property int index
                                readonly property var vec: root.target.param(modelData.key) || [0, 0]
                                size: wheelGrid.wheelSize
                                Layout.columnSpan: wheelGrid.cols === 2 && index === 2 ? 2 : 1
                                Layout.alignment: Qt.AlignHCenter | Qt.AlignTop
                                label: modelData.label
                                animated: root.isAnimated(modelData.key) || root.isAnimated(modelData.key + "Luma")
                                offset: Qt.point(vec[0], vec[1])
                                luma: root.liveOr(modelData.key + "Luma", root.target.param(modelData.key + "Luma") ?? 0)
                                onBegan: root.colorState.beginEdit(qsTr("Adjust %1").arg(label))
                                onOffsetMoved: (x, y) => root.colorState.setVec2(modelData.key, x, y)
                                onLumaMoved: v => {
                                    root.setLive(modelData.key + "Luma", v)
                                    root.colorState.setParam(modelData.key + "Luma", v)
                                }
                                onEnded: {
                                    root.colorState.commitEdit()
                                    root.clearLive(modelData.key + "Luma")
                                }
                            }
                        }
                    }
                }
                ColorWheel {
                    id: wheelProbe
                    visible: false
                    size: 100
                }
            }
            }

            // ── 3. Curves (RGB Curves + Hue Curves) ───────────────────────────────
            CollapsibleSection {
                width: parent.width
                compact: true
                title: qsTr("Curves")
                expanded: root.sectionOpen("curves")
                onExpandedChanged: root.setSectionOpen("curves", expanded)

            Column {
                id: curvesTab
                width: parent.width
                spacing: 4

                GridLayout {
                    id: curveGrid
                    width: parent.width
                    readonly property int cols: width >= 2 * 240 + Theme.spacingLg ? 2 : 1
                    readonly property real colW: (width - (cols - 1) * Theme.spacingLg) / cols
                    readonly property real availH: root.bodyH - Theme.controlHeightSm * 2 - Theme.spacingMd * 3
                                                   - Theme.spacingLg * 2 - Theme.fontSizeXs * 4
                    readonly property real plot: Math.floor(Math.max(180, Math.min(colW, 440, availH)))
                    columns: cols
                    columnSpacing: Theme.spacingLg
                    rowSpacing: Theme.spacingMd

                    Column {
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: curveGrid.colW
                        spacing: Theme.spacingMd

                        SectionHeader {
                            title: qsTr("Curves")
                            modified: root.curvesAreModified
                            onResetRequested: root.colorState.resetGroup("Curves")
                            SearchAnchor {
                                searchId: "color-curves"
                                title: qsTr("Curves")
                                keywords: "rgb curve"
                                searchTarget: "panel:color#tab=2/color-curves"
                            }
                        }
                        CurveEditor {
                            x: (parent.width - width) / 2
                            width: curveGrid.plot
                            height: implicitHeight
                            curves: ({ master: root.target.param("curveMaster") || "", r: root.target.param("curveR") || "",
                                      g: root.target.param("curveG") || "", b: root.target.param("curveB") || "" })
                            histogram: root.colorState.scopes.active
                                       ? "image://color/scope/histogram?s=" + root.colorState.scopes.serial : ""
                            onBegan: root.colorState.beginEdit(qsTr("Adjust curves"))
                            onChanged: (channel, json) => root.colorState.setText(root.curveKeys[channel], json)
                            onEnded: root.colorState.commitEdit()
                            onCancelled: root.colorState.cancelEdit()
                        }
                    }

                    Column {
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: curveGrid.colW
                        spacing: Theme.spacingMd

                        SectionHeader {
                            title: qsTr("Hue Curves")
                            modified: root.hueCurvesAreModified
                            onResetRequested: root.colorState.resetGroup("Hue Curves")
                            SearchAnchor {
                                searchId: "color-hue-curves"
                                title: qsTr("Hue curves")
                                keywords: "hue vs hue saturation luminance curve"
                                searchTarget: "panel:color#tab=2/color-hue-curves"
                            }
                        }
                        CurveEditor {
                            x: (parent.width - width) / 2
                            width: curveGrid.plot
                            height: implicitHeight
                            hueMode: true
                            curves: ({ hue: root.target.param("curveHueHue") || "", sat: root.target.param("curveHueSat") || "",
                                      lum: root.target.param("curveHueLum") || "" })
                            onBegan: root.colorState.beginEdit(qsTr("Adjust hue curves"))
                            onChanged: (channel, json) => root.colorState.setText(root.hueCurveKeys[channel], json)
                            onEnded: root.colorState.commitEdit()
                            onCancelled: root.colorState.cancelEdit()
                        }
                    }
                }
            }
            }

            // ── 4. HSL Secondary (8-band HSL + Qualifier) ─────────────────────────
            CollapsibleSection {
                width: parent.width
                compact: true
                title: qsTr("HSL Secondary")
                expanded: root.sectionOpen("hsl")
                onExpandedChanged: root.setSectionOpen("hsl", expanded)

            Column {
                id: hslTab
                width: parent.width
                spacing: 4

                SectionHeader {
                    title: qsTr("HSL")
                    modified: root.hslModified
                    onResetRequested: root.colorState.resetGroup("HSL")
                    SearchAnchor {
                        searchId: "color-hsl"
                        title: qsTr("HSL")
                        keywords: "hsl hue saturation luminance color band red orange yellow green aqua blue purple magenta"
                        searchTarget: "panel:color#tab=3/color-hsl"
                    }
                }
                Column {
                    id: hslCol
                    width: Math.min(parent.width, 480)
                    spacing: Theme.spacingMd

                    Grid {
                        id: swatchGrid
                        readonly property real cell: Theme.controlHeightSm + 8
                        columns: hslCol.width >= 8 * cell + 7 * Theme.spacingSm ? 8 : 4
                        spacing: Theme.spacingSm
                        Repeater {
                            id: bandRepeater
                            model: root.hslBands
                            delegate: Item {
                                id: swatch
                                required property var modelData
                                required property int index
                                readonly property real inset: 4
                                readonly property bool selected: root.hslBand === index
                                width: Theme.controlHeightSm + inset * 2
                                height: width + 7
                                activeFocusOnTab: true
                                Accessible.role: Accessible.RadioButton
                                Accessible.name: modelData.label
                                Accessible.checkable: true
                                Accessible.checked: selected

                                Rectangle {
                                    width: swatch.width
                                    height: width
                                    radius: Theme.radiusPill
                                    color: "transparent"
                                    border.width: Theme.c.colorPanel.swatchFocusBorderWidth
                                    border.color: Theme.focusRing
                                    visible: swatch.selected || swatch.activeFocus
                                }

                                Rectangle {
                                    x: swatch.inset
                                    y: swatch.inset
                                    width: Theme.controlHeightSm
                                    height: width
                                    radius: Theme.radiusPill
                                    color: Theme.c.colorGradeBands[swatch.modelData.name]
                                }

                                Rectangle {
                                    x: (swatch.width - width) / 2
                                    y: swatch.width + 1
                                    width: 5
                                    height: width
                                    radius: Theme.radiusPill
                                    color: Theme.accentOnPanel
                                    visible: root.hslBandModified(swatch.modelData.param)
                                }

                                HoverHandler {
                                    id: swatchHover
                                }

                                ThemedToolTip {
                                    visible: swatchHover.hovered
                                    text: swatch.modelData.label
                                }

                                TapHandler {
                                    onTapped: root.selectHslBand(swatch.index)
                                }

                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Left)
                                        root.selectHslBand(Math.max(0, swatch.index - 1))
                                    else if (event.key === Qt.Key_Right)
                                        root.selectHslBand(Math.min(root.hslBands.length - 1, swatch.index + 1))
                                    else if (event.key === Qt.Key_Up)
                                        root.selectHslBand(Math.max(0, swatch.index - swatchGrid.columns))
                                    else if (event.key === Qt.Key_Down)
                                        root.selectHslBand(Math.min(root.hslBands.length - 1, swatch.index + swatchGrid.columns))
                                    else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                        root.hslBand = swatch.index
                                    else
                                        return
                                    event.accepted = true
                                }
                            }
                        }
                    }
                    Item {
                        width: parent.width
                        height: Theme.controlHeightSm

                        Text {
                            anchors.left: parent.left
                            anchors.right: bandReset.left
                            anchors.rightMargin: Theme.spacingSm
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: root.hslBands[root.hslBand].label
                            color: Theme.mutedForeground
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeXs
                        }

                        IconButton {
                            id: bandReset
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            glyph: Theme.icons.reset
                            tooltip: qsTr("Reset %1").arg(root.hslBands[root.hslBand].label)
                            buttonSize: Theme.controlHeightSm
                            enabled: root.hslBandModified(root.hslBands[root.hslBand].param)
                            onClicked: root.resetHslBand()
                        }
                    }
                    Repeater {
                        model: root.hslSliders
                        delegate: GradeSlider {
                            id: hslSlider
                            required property var modelData
                            readonly property string paramKey: "hsl" + root.hslBands[root.hslBand].param + modelData.suffix
                            width: parent.width
                            compact: true
                            label: modelData.label
                            from: -1
                            to: 1
                            defaultValue: 0
                            gradient: root.hslTrackGradient(modelData.suffix)
                            animated: root.isAnimated(paramKey)
                            value: root.liveOr(paramKey, root.target.param(paramKey) ?? 0)
                            onBegan: root.colorState.beginEdit(qsTr("Adjust %1").arg(label))
                            onMoved: v => {
                                root.setLive(hslSlider.paramKey, v)
                                root.colorState.setParam(hslSlider.paramKey, v)
                            }
                            onEnded: {
                                root.colorState.commitEdit()
                                root.clearLive(hslSlider.paramKey)
                            }
                        }
                    }
                }

                SectionHeader {
                    title: qsTr("Qualifier")
                    modified: root.qualifierModified
                    onResetRequested: root.colorState.resetGroup("Qualifier")
                    SearchAnchor {
                        searchId: "color-qualifier"
                        title: qsTr("Qualifier")
                        keywords: "qualifier hsl key secondary select matte mask isolate hue saturation luminance range"
                        searchTarget: "panel:color#tab=3/color-qualifier"
                    }
                }
                Column {
                    width: Math.min(parent.width, 480)
                    spacing: Theme.spacingMd

                    Item {
                        width: parent.width
                        height: Theme.controlHeightSm

                        Text {
                            anchors.left: parent.left
                            anchors.right: qualifierSwitch.left
                            anchors.rightMargin: Theme.spacingSm
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: qsTr("Limit the grade to a range of colours")
                            color: Theme.mutedForeground
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeXs
                        }
                        ThemedSwitch {
                            id: qualifierSwitch
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            checked: !!root.target.param("qualifierEnabled")
                            onToggled: root.colorState.setParam("qualifierEnabled", checked ? 1 : 0)
                        }
                    }
                    Repeater {
                        model: root.qualifierSliders
                        delegate: GradeSlider {
                            id: qualifierSlider
                            required property var modelData
                            width: parent.width
                            compact: true
                            compactLabelWidth: 92
                            enabled: !!root.target.param("qualifierEnabled")
                            label: modelData.label
                            from: modelData.from
                            to: modelData.to
                            defaultValue: modelData.def
                            stepSize: modelData.step
                            decimals: modelData.decimals
                            bipolar: false
                            gradient: modelData.rainbow ? [0, 60, 120, 180, 240, 300, 360].map(h => Qt.hsla(h / 360, 1, 0.5, 1)) : []
                            animated: root.isAnimated(modelData.key)
                            value: root.liveOr(modelData.key, root.target.param(modelData.key) ?? modelData.def)
                            onBegan: root.colorState.beginEdit(qsTr("Adjust %1").arg(label))
                            onMoved: v => {
                                root.setLive(modelData.key, v)
                                root.colorState.setParam(modelData.key, v)
                            }
                            onEnded: {
                                root.colorState.commitEdit()
                                root.clearLive(modelData.key)
                            }
                        }
                    }
                    Repeater {
                        model: root.qualifierSwitches
                        delegate: Item {
                            id: qualifierToggle
                            required property var modelData
                            width: parent.width
                            height: Theme.controlHeightSm
                            enabled: !!root.target.param("qualifierEnabled")

                            Text {
                                anchors.left: parent.left
                                anchors.right: toggleSwitch.left
                                anchors.rightMargin: Theme.spacingSm
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: qualifierToggle.modelData.label
                                color: Theme.mutedForeground
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeXs
                            }
                            ThemedSwitch {
                                id: toggleSwitch
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                checked: !!root.target.param(qualifierToggle.modelData.key)
                                onToggled: root.colorState.setParam(qualifierToggle.modelData.key, checked ? 1 : 0)
                            }
                        }
                    }
                }
            }
            }

            // ── 5. Finishing (Film Grain, Glow, Chromatic Aberration, Vignette, Halation)
            CollapsibleSection {
                width: parent.width
                compact: true
                title: qsTr("Finishing")
                expanded: root.sectionOpen("finishing")
                onExpandedChanged: root.setSectionOpen("finishing", expanded)

            Column {
                id: finishingTab
                width: parent.width
                spacing: 4

                SearchAnchor {
                    searchId: "color-film-grain"
                    title: qsTr("Film Grain")
                    keywords: "grain noise film"
                    searchTarget: "panel:color#tab=4/color-film-grain"
                }
                SearchAnchor {
                    searchId: "color-glow"
                    title: qsTr("Glow")
                    keywords: "bloom glow halation"
                    searchTarget: "panel:color#tab=4/color-glow"
                }
                SearchAnchor {
                    searchId: "color-vignette"
                    title: qsTr("Vignette")
                    keywords: "dark corners edges"
                    searchTarget: "panel:color#tab=4/color-vignette"
                }
                SearchAnchor {
                    searchId: "color-chromatic-aberration"
                    title: qsTr("Chromatic Aberration")
                    keywords: "color fringe lens"
                    searchTarget: "panel:color#tab=4/color-chromatic-aberration"
                }
                Repeater {
                    model: Object.keys(root.finishingNames)
                    delegate: Rectangle {
                        id: card
                        required property string modelData
                        readonly property colorTargetFinishing entry: root.finishingEntry(modelData)
                        readonly property bool open: entry.present && root.isExpanded(modelData)
                        width: Math.min(finishingTab.width, 560)
                        height: cardColumn.height + Theme.spacingMd * 2
                        radius: Theme.radiusMd
                        color: Theme.panelSecondaryBg

                        Column {
                            id: cardColumn
                            x: Theme.spacingMd
                            y: Theme.spacingMd
                            width: parent.width - Theme.spacingMd * 2
                            spacing: Theme.spacingMd

                            Item {
                                width: parent.width
                                height: Theme.controlHeight

                                TapHandler {
                                    enabled: card.entry.present
                                    onTapped: root.toggleExpanded(card.modelData)
                                }

                                IconGlyph {
                                    id: chevron
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: card.entry.present
                                    glyph: card.open ? Theme.icons.chevronDown : Theme.icons.chevronRight
                                    iconSize: Theme.iconSizeSm
                                }

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: card.entry.present ? chevron.iconSize + Theme.spacingSm : 0
                                    anchors.right: controls.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    text: root.finishingNames[card.modelData]
                                    color: Theme.panelForeground
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSm
                                }

                                Row {
                                    id: controls
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Theme.spacingSm

                                    ThemedSwitch {
                                        anchors.verticalCenter: parent.verticalCenter
                                        checked: card.entry.present && card.entry.enabled
                                        onToggled: {
                                            if (!card.entry.present)
                                                root.colorState.toggleFinishing(card.modelData, true)
                                            else
                                                root.colorState.setFinishingEnabled(card.modelData, checked)
                                        }
                                    }
                                    IconButton {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: card.entry.present
                                        glyph: Theme.icons.x
                                        tooltip: qsTr("Remove")
                                        buttonSize: Theme.controlHeightSm
                                        onClicked: root.colorState.toggleFinishing(card.modelData, false)
                                    }
                                }
                            }

                            Text {
                                width: parent.width
                                visible: !card.entry.present
                                wrapMode: Text.WordWrap
                                text: root.finishingHints[card.modelData]
                                color: Theme.mutedForeground
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeXs
                            }

                            Repeater {
                                model: card.open ? (root.finishingSpecs[card.modelData] || []) : []
                                delegate: Loader {
                                    id: paramLoader
                                    required property colorFinishingParam modelData
                                    readonly property colorFinishingParam spec: modelData
                                    readonly property var cardEntry: card.entry
                                    readonly property string fxId: card.modelData
                                    readonly property string liveKey: card.modelData + ":" + spec.key
                                    readonly property var current: card.entry.param(spec.key)
                                    width: cardColumn.width
                                    sourceComponent: spec.type === "bool" ? boolParam
                                                     : spec.type === "color" ? colorParam
                                                     : (spec.type === "float" || spec.type === "int")
                                                       ? floatParam : null
                                }
                            }
                        }
                    }
                }
            }
            }
            }
        }
    }

    Component {
        id: floatParam
        GradeSlider {
            readonly property var loader: parent
            compact: true
            label: loader.spec.label
            from: loader.spec.min
            to: loader.spec.max
            defaultValue: Number(loader.spec.defaultValue)
            bipolar: false
            animated: root.finishingAnimated(loader.cardEntry, loader.spec.key)
            stepSize: loader.spec.step > 0 ? loader.spec.step : (to - from) / 100
            value: root.liveOr(loader.liveKey, loader.current ?? defaultValue)
            onBegan: root.colorState.beginFinishingEdit(
                         loader.fxId, qsTr("Adjust %1").arg(label))
            onMoved: v => {
                root.setLive(loader.liveKey, v)
                root.colorState.setFinishingParam(loader.fxId, loader.spec.key, v)
            }
            onEnded: {
                root.colorState.commitEdit()
                root.clearLive(loader.liveKey)
            }
        }
    }

    Component {
        id: boolParam
        RowLayout {
            readonly property var loader: parent
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: loader.spec.label
                color: Theme.mutedForeground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
            }
            ThemedSwitch {
                checked: !!loader.current
                onToggled: root.colorState.setFinishingParam(
                               loader.fxId, loader.spec.key, checked ? 1 : 0)
            }
        }
    }

    Component {
        id: colorParam
        RowLayout {
            readonly property var loader: parent
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: loader.spec.label
                color: Theme.mutedForeground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeXs
            }
            ColorSwatchField {
                hex: typeof loader.current === "string" ? loader.current : "#ffffff"
                onEdited: value => root.colorState.setFinishingColor(
                              loader.fxId, loader.spec.key, value)
            }
        }
    }

    EmptyState {
        anchors.centerIn: parent
        visible: !root.hasTarget
        glyph: Theme.icons.sliders
        title: qsTr("Select a clip to color grade it")
        hint: qsTr("Or grade the whole timeline at once.")
        actionText: qsTr("Grade whole timeline")
        onActionTriggered: root.colorState.gradeWholeTimeline()
    }

    ThemedDialog {
        id: applyDialog
        title: qsTr("Apply to all clips")
        acceptText: qsTr("Apply")
        onAccepted: {
            const n = root.colorState.applyToAll(root.includeFinishing)
            root.applyStatus = qsTr("Applied to %n clip(s)", "", n)
            statusTimer.restart()
        }

        contentItem: ThemedCheckBox {
            text: qsTr("Include finishing effects")
            checked: root.includeFinishing
            onToggled: root.includeFinishing = checked
        }
    }
}
