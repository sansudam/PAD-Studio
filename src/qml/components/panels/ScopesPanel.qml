pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Drift

PanelFrame {
    id: root
    SearchAnchor {
        searchId: "color-scopes"
        title: qsTr("Scopes")
        keywords: "histogram waveform vectorscope parade"
    }

    property bool shown: false
    property bool held: false
    property string mode: defaultMode

    readonly property string defaultMode: "waveform"
    readonly property string scopePrefKey: "color/scopeMode"
    readonly property var scopes: EditorState.color.scopes
    readonly property var modes: [
        { id: "histogram", label: qsTr("Histogram"), shortLabel: qsTr("Histo") },
        { id: "waveform", label: qsTr("Waveform"), shortLabel: qsTr("Wave") },
        { id: "parade", label: qsTr("RGB Parade"), shortLabel: qsTr("Parade") },
        { id: "vectorscope", label: qsTr("Vectorscope"), shortLabel: qsTr("Vector") }
    ]
    readonly property bool isVector: mode === "vectorscope"
    readonly property bool hasScale: mode === "waveform" || mode === "parade"
    readonly property real targetAspect: isVector ? 1.0 : (mode === "histogram" ? 1.8 : 1.55)

    function normalizeMode(id) {
        for (let i = 0; i < modes.length; ++i) {
            if (modes[i].id === id)
                return id
        }
        return defaultMode
    }

    function selectMode(id) {
        const next = normalizeMode(id)
        if (root.mode !== next)
            root.mode = next
        LayoutMemory.setLayoutString(root.scopePrefKey, next)
    }

    function syncHeld() {
        if (root.shown && !root.held) {
            scopes.acquire()
            root.held = true
        } else if (!root.shown && root.held) {
            scopes.release()
            root.held = false
        }
    }

    function applyParade() {
        const want = mode === "parade"
        if (scopes.parade !== want)
            scopes.parade = want
    }

    onShownChanged: syncHeld()
    onModeChanged: applyParade()
    Component.onCompleted: {
        const saved = LayoutMemory.layoutString(root.scopePrefKey, root.defaultMode)
        const normalized = root.normalizeMode(saved)
        if (saved !== normalized)
            LayoutMemory.setLayoutString(root.scopePrefKey, normalized)
        root.mode = normalized
        root.applyParade()
        root.syncHeld()
    }
    Component.onDestruction: {
        if (held)
            scopes.release()
    }

    AssetsPanelHeader {
        id: header
        width: parent.width
        height: Theme.panelHeaderHeight
        title: qsTr("Scopes")
    }

    GridLayout {
        id: selector
        anchors.top: header.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.spacingMd
        columns: root.width >= 380 ? 4 : 2
        rowSpacing: Theme.spacingSm
        columnSpacing: Theme.spacingSm

        function scopeNeonColor(id) {
            switch (id) {
            case "histogram":   return "#F5B942" // gold
            case "waveform":    return "#34D399" // emerald
            case "parade":      return "#60A5FA" // sky blue
            case "vectorscope": return "#C084FC" // purple
            default:            return "#22D3EE" // cyan
            }
        }

        Repeater {
            model: root.modes
            delegate: ThemedChip {
                required property var modelData
                Layout.fillWidth: true
                text: root.width < 210 ? modelData.shortLabel : modelData.label
                tooltip: modelData.label
                neonColor: selector.scopeNeonColor(modelData.id)
                preserveBackground: true
                selected: root.mode === modelData.id
                onClicked: root.selectMode(modelData.id)
            }
        }
    }

    Text {
        anchors.top: selector.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.spacingLg
        visible: root.scopes.serial === 0
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: qsTr("Scopes update from the preview. Play or move the playhead.")
        color: Theme.c.scopes.label
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeSm
    }

    Item {
        id: scopeArea
        anchors.top: selector.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.spacingMd
        visible: root.scopes.serial > 0

        readonly property real fittedHeight: Math.max(40, Math.min(height, Math.round(width / root.targetAspect)))
        readonly property real fittedWidth: Math.max(40, Math.min(width, Math.round(fittedHeight * root.targetAspect)))

        Rectangle {
            id: tile
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            width: scopeArea.fittedWidth
            height: scopeArea.fittedHeight
            radius: Theme.radiusMd
            color: Theme.c.scopes.background
            clip: true

            Image {
                id: scopeImage
                anchors.fill: parent
                anchors.margins: Theme.spacingSm
                source: "image://color/scope/" + root.mode + "?s=" + root.scopes.serial
                cache: false
                fillMode: root.isVector ? Image.PreserveAspectFit : Image.Stretch
                smooth: true
            }

            Repeater {
                model: root.hasScale ? [0, 25, 50, 75, 100] : []
                delegate: Text {
                    required property int modelData
                    x: Theme.spacingSm + 2
                    y: Math.min(tile.height - Theme.spacingSm - height,
                                Math.max(Theme.spacingSm,
                                         Theme.spacingSm + (1 - modelData / 100)
                                         * (tile.height - Theme.spacingSm * 2 - 1) - height / 2))
                    text: modelData
                    color: Theme.c.scopes.label
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeXs
                }
            }
        }
    }
}
