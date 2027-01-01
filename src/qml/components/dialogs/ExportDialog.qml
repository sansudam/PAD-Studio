import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Drift

// Compact, DaVinci Resolve-inspired tabbed Export dialog.
// All presets simply populate real manual settings — every parameter stays editable.
ThemedDialog {
    id: root

    title: qsTr("Export")
    acceptText: qsTr("Export")
    preferredWidth: Math.min(Theme.dialogWidthLg + 120, Math.max(520, (parent ? parent.width : 1024) - 48))

    // Active tab: "presets" | "video" | "color" | "audio" | "output"
    property string activeTab: "video"
    property string activePresetId: "custom"

    // Export mode: "video" | "audio" | "gif"
    property string exportMode: "video"
    // Export range: "timeline" | "workarea" | "selected"
    property string exportRangeMode: "timeline"

    property string scaleId: "source"
    property int targetWidth: 0
    property int targetHeight: 0
    property bool customResolution: false

    property string containerOverride: ""
    property string videoCodecId: "h264"
    property string rateControl: "crf" // "crf" | "vbr" | "cbr"
    property int crf: 18
    property int videoBitrateKbps: 12000
    property string videoPreset: "medium"

    property bool includeAudio: true
    property string audioCodecId: "aac"
    property int audioBitrateKbps: 192
    property int audioSampleRate: 0 // 0 = project default | 44100 | 48000 | 96000
    property int audioChannels: 2   // 1 = Mono | 2 = Stereo

    // Color / HDR / SDR->HDR conversion settings
    property string colorMode: "sdr"          // "sdr" | "hdr10" | "hlg"
    property int bitDepth: 8                  // 8 | 10
    property string colorSpace: "bt709"       // "bt709" | "bt2020"
    property string transferFunction: "bt709" // "bt709" | "pq" | "hlg"
    property bool sdrToHdr: false
    property int hdrPeakNits: 1000
    property int hdrDiffuseWhiteNits: 203
    property double hdrHighlightRolloff: 0.5
    property double hdrShadowLift: 0.0
    property bool hdrPreviewEnabled: false
    property string hdrPreviewUrl: ""
    property int _previewRev: 0

    property string customFileName: ""
    property bool exportWorkAreaOnly: false
    property bool useBakes: true
    property bool embedChapters: true
    property var staleBakes: []
    property string sequenceId: ""
    property string exportTimelineScope: "current" // "current" | "linked" | "selected"
    property var selectedSequenceIds: []
    property var timelineChoices: []
    readonly property bool exportsOpenTimeline: sequenceId === EditorState.activeSequenceId
    readonly property bool exportsMainTimeline: sequenceId === ""

    property string frameRateId: "project"
    property int fpsNum: 0
    property int fpsDen: 1
    property var frameRateOptions: []
    readonly property bool frameRateCustom: frameRateId === "custom"

    property string audioBitrateChoice: "192"
    readonly property var audioBitratePresets: [96, 128, 160, 192, 256, 320]
    readonly property var audioBitrateModel: [
        { label: qsTr("96 kbps"), value: "96" },
        { label: qsTr("128 kbps"), value: "128" },
        { label: qsTr("160 kbps"), value: "160" },
        { label: qsTr("192 kbps"), value: "192" },
        { label: qsTr("256 kbps"), value: "256" },
        { label: qsTr("320 kbps"), value: "320" },
        { label: qsTr("Custom"), value: "custom" }
    ]

    readonly property var sampleRateModel: [
        { label: qsTr("Project default"), value: 0 },
        { label: qsTr("44.1 kHz"), value: 44100 },
        { label: qsTr("48 kHz"), value: 48000 },
        { label: qsTr("96 kHz"), value: 96000 }
    ]

    property var containerOptions: []
    property var videoCodecs: []
    property var audioCodecs: []
    property var scaleOptions: []
    property var currentVideoCodec: ({})
    property var currentAudioCodec: ({})

    readonly property bool videoLossless: !!(currentVideoCodec && currentVideoCodec.lossless)
    readonly property bool videoHasAlpha: !!(currentVideoCodec && currentVideoCodec.hasAlpha)
    readonly property bool videoSupportsCrf: !!(currentVideoCodec && currentVideoCodec.supportsCrf)
    readonly property bool videoSupportsBitrate: !!(currentVideoCodec && currentVideoCodec.supportsBitrate)
    readonly property bool videoSupportsPreset: !!(currentVideoCodec && currentVideoCodec.supportsPreset)
    readonly property int videoBitDepth: (currentVideoCodec && currentVideoCodec.bitDepth) ? currentVideoCodec.bitDepth : 8
    readonly property var videoPresetList: (currentVideoCodec && currentVideoCodec.presets) ? currentVideoCodec.presets : []
    readonly property bool audioLossless: !!(currentAudioCodec && currentAudioCodec.lossless)
    readonly property bool isAudioOnly: exportMode === "audio"
    readonly property bool isGifExport: exportMode === "gif"
    readonly property bool isHdrSelected: colorMode === "hdr10" || colorMode === "hlg"

    readonly property bool hasSelectedClip: {
        const ti = EditorState.selectedTrack
        const ci = EditorState.selectedClip
        return ti >= 0 && ci >= 0 && ti < EditorState.tracks.length
               && ci < EditorState.tracks[ti].clips.length
    }

    readonly property var compatInfo: {
        // Trigger re-evaluation when relevant properties change.
        const _k = videoCodecId + "|" + audioCodecId + "|" + containerOverride + "|"
                   + colorMode + "|" + sdrToHdr + "|" + targetWidth + "|" + targetHeight
                   + "|" + includeAudio + "|" + exportMode + "|" + hdrPeakNits
        if (!visible)
            return { ok: true, warnings: [], errors: [], encoderName: "", is10Bit: false, hdrSupported: false }
        return EditorState.exportCheckCompatibility(buildSettings())
    }

    // Export presets — each populates editable manual settings.
    readonly property var exportPresetsList: [
        {
            id: "youtube",
            name: qsTr("YouTube"),
            desc: qsTr("1080p MP4 · H.264 · VBR 16 Mbps · AAC 192k"),
            container: "mp4", codec: "h264", height: 1080, width: 0, fpsNum: 30, fpsDen: 1,
            rc: "vbr", bitrate: 16000, crf: 18, preset: "medium",
            audioCodec: "aac", audioBitrate: 192, sampleRate: 48000, channels: 2,
            colorMode: "sdr", sdrToHdr: false, peakNits: 1000
        },
        {
            id: "shorts",
            name: qsTr("YouTube Shorts"),
            desc: qsTr("1080×1920 Vertical · MP4 · VBR 12 Mbps"),
            container: "mp4", codec: "h264", width: 1080, height: 1920, fpsNum: 30, fpsDen: 1,
            rc: "vbr", bitrate: 12000, crf: 19, preset: "medium",
            audioCodec: "aac", audioBitrate: 192, sampleRate: 48000, channels: 2,
            colorMode: "sdr", sdrToHdr: false, peakNits: 1000
        },
        {
            id: "reels",
            name: qsTr("Instagram Reels"),
            desc: qsTr("1080×1920 Vertical · MP4 · VBR 10 Mbps"),
            container: "mp4", codec: "h264", width: 1080, height: 1920, fpsNum: 30, fpsDen: 1,
            rc: "vbr", bitrate: 10000, crf: 20, preset: "medium",
            audioCodec: "aac", audioBitrate: 192, sampleRate: 48000, channels: 2,
            colorMode: "sdr", sdrToHdr: false, peakNits: 1000
        },
        {
            id: "tiktok",
            name: qsTr("TikTok"),
            desc: qsTr("1080×1920 Vertical · MP4 · VBR 10 Mbps"),
            container: "mp4", codec: "h264", width: 1080, height: 1920, fpsNum: 30, fpsDen: 1,
            rc: "vbr", bitrate: 10000, crf: 20, preset: "medium",
            audioCodec: "aac", audioBitrate: 192, sampleRate: 44100, channels: 2,
            colorMode: "sdr", sdrToHdr: false, peakNits: 1000
        },
        {
            id: "facebook",
            name: qsTr("Facebook"),
            desc: qsTr("1080p MP4 · H.264 · VBR 10 Mbps · AAC 160k"),
            container: "mp4", codec: "h264", width: 0, height: 1080, fpsNum: 30, fpsDen: 1,
            rc: "vbr", bitrate: 10000, crf: 20, preset: "medium",
            audioCodec: "aac", audioBitrate: 160, sampleRate: 48000, channels: 2,
            colorMode: "sdr", sdrToHdr: false, peakNits: 1000
        },
        {
            id: "master",
            name: qsTr("Professional Master"),
            desc: qsTr("Source · ProRes 10-bit MOV · WAV 24-bit"),
            container: "mov", codec: "prores", width: 0, height: 0, fpsNum: 0, fpsDen: 1,
            rc: "crf", bitrate: 40000, crf: 14, preset: "medium",
            audioCodec: "wav24", audioBitrate: 320, sampleRate: 48000, channels: 2,
            colorMode: "sdr", sdrToHdr: false, peakNits: 1000
        },
        {
            id: "hdr10",
            name: qsTr("HDR10 Master"),
            desc: qsTr("Source · H.264 10-bit MP4 · BT.2020 PQ 1000 nits"),
            container: "mp4", codec: "h264_10", width: 0, height: 0, fpsNum: 0, fpsDen: 1,
            rc: "crf", bitrate: 25000, crf: 16, preset: "medium",
            audioCodec: "aac", audioBitrate: 256, sampleRate: 48000, channels: 2,
            colorMode: "hdr10", sdrToHdr: true, peakNits: 1000
        },
        {
            id: "custom",
            name: qsTr("Custom"),
            desc: qsTr("Keep all manual settings across every tab"),
            container: "", codec: "", width: -1, height: -1, fpsNum: -1, fpsDen: 1,
            rc: "", bitrate: 0, crf: -1, preset: "",
            audioCodec: "", audioBitrate: 0, sampleRate: -1, channels: 0,
            colorMode: "", sdrToHdr: false, peakNits: 0
        }
    ]

    function applyPreset(preset) {
        if (!preset)
            return
        activePresetId = preset.id
        if (preset.id === "custom")
            return
        exportMode = "video"
        containerOverride = preset.container
        videoCodecId = firstAvailableId(videoCodecs, preset.codec)
        audioCodecId = firstAvailableId(audioCodecs, preset.audioCodec)
        includeAudio = true
        if (preset.width > 0 && preset.height > 0) {
            customResolution = true
            targetWidth = preset.width
            targetHeight = preset.height
            scaleId = "custom"
        } else {
            customResolution = false
            targetWidth = 0
            targetHeight = preset.height
            scaleId = preset.height === 0 ? "source" : (preset.height + "p")
        }
        fpsNum = preset.fpsNum
        fpsDen = preset.fpsDen
        frameRateId = frameRateIdFor(fpsNum, fpsDen)
        rateControl = preset.rc
        videoBitrateKbps = preset.bitrate
        crf = preset.crf
        videoPreset = preset.preset
        audioBitrateKbps = preset.audioBitrate
        audioSampleRate = preset.sampleRate
        audioChannels = preset.channels
        syncAudioBitrateChoice()
        setColorMode(preset.colorMode)
        sdrToHdr = preset.sdrToHdr
        hdrPeakNits = preset.peakNits
        refreshCodecMeta()
        syncComboIndices()
        if (hdrPreviewEnabled)
            refreshHdrPreview()
    }

    function setColorMode(mode) {
        colorMode = mode
        if (mode === "hdr10") {
            colorSpace = "bt2020"
            transferFunction = "pq"
            bitDepth = 10
            if (videoBitDepth < 10) {
                const ten = firstAvailableId(videoCodecs, "h264_10")
                if (ten === "h264_10" || (codecById(videoCodecs, ten)?.bitDepth || 8) >= 10) {
                    videoCodecId = ten
                    refreshCodecMeta()
                }
            }
        } else if (mode === "hlg") {
            colorSpace = "bt2020"
            transferFunction = "hlg"
            bitDepth = 10
        } else {
            colorSpace = "bt709"
            transferFunction = "bt709"
            bitDepth = videoBitDepth >= 10 ? 10 : 8
            sdrToHdr = false
        }
    }

    function refreshHdrPreview() {
        if (!visible)
            return
        const url = EditorState.exportHdrPreviewImage(
            hdrPreviewEnabled && (isHdrSelected || sdrToHdr),
            colorMode, hdrPeakNits, hdrDiffuseWhiteNits, hdrHighlightRolloff, hdrShadowLift)
        if (url && url.length > 0) {
            _previewRev += 1
            hdrPreviewUrl = url + "?r=" + _previewRev
        }
    }

    Timer {
        id: hdrPreviewTimer
        interval: 120
        onTriggered: root.refreshHdrPreview()
    }

    function codecById(list, id) {
        for (var i = 0; i < list.length; ++i) {
            if (list[i].id === id)
                return list[i]
        }
        return null
    }

    function firstAvailableId(list, preferred) {
        var pref = codecById(list, preferred)
        if (pref && pref.available)
            return preferred
        for (var i = 0; i < list.length; ++i) {
            if (list[i].available)
                return list[i].id
        }
        return preferred
    }

    readonly property var frameRateModel: {
        var list = []
        for (var i = 0; i < frameRateOptions.length; ++i)
            list.push(frameRateOptions[i])
        list.push({ id: "custom", label: qsTr("Custom…"), fpsNum: 0, fpsDen: 1 })
        return list
    }

    function frameRateIdFor(num, den) {
        if (!(num > 0) || !(den > 0))
            return "project"
        for (var i = 0; i < frameRateOptions.length; ++i) {
            var o = frameRateOptions[i]
            if (o.fpsNum === num && o.fpsDen === den)
                return o.id
        }
        return "custom"
    }

    function applyFrameRateChoice(entry) {
        if (!entry)
            return
        frameRateId = entry.id
        activePresetId = "custom"
        if (entry.id === "custom") {
            if (!(fpsNum > 0)) {
                fpsNum = EditorState.projectFile.projectFps
                fpsDen = 1
            }
        } else {
            fpsNum = entry.fpsNum
            fpsDen = entry.fpsDen
        }
    }

    function syncAudioBitrateChoice() {
        var s = String(audioBitrateKbps)
        for (var i = 0; i < audioBitratePresets.length; ++i) {
            if (audioBitratePresets[i] === audioBitrateKbps) {
                audioBitrateChoice = s
                return
            }
        }
        audioBitrateChoice = "custom"
    }

    function applyAudioBitrateChoice(choice) {
        audioBitrateChoice = choice
        activePresetId = "custom"
        if (choice !== "custom") {
            var n = parseInt(choice, 10)
            if (!isNaN(n))
                audioBitrateKbps = n
        }
    }

    function applyQualityTier(tier) {
        activePresetId = "custom"
        if (tier === "low") {
            crf = 28
            videoBitrateKbps = 4000
        } else if (tier === "medium") {
            crf = 23
            videoBitrateKbps = 8000
        } else if (tier === "high") {
            crf = 18
            videoBitrateKbps = 16000
        } else if (tier === "ultra") {
            crf = 14
            videoBitrateKbps = 35000
        }
    }

    function refreshCodecMeta() {
        currentVideoCodec = codecById(videoCodecs, videoCodecId) || {}
        currentAudioCodec = codecById(audioCodecs, audioCodecId) || {}
        if (videoLossless)
            rateControl = "crf"
        else if (!videoSupportsCrf && videoSupportsBitrate && rateControl === "crf")
            rateControl = "vbr"
        bitDepth = videoBitDepth >= 10 ? 10 : 8
    }

    function applyVideoCodecDefaults(codec) {
        if (!codec)
            return
        crf = codec.defaultCrf
        if (codec.defaultPreset)
            videoPreset = codec.defaultPreset
        if (codec.lossless)
            rateControl = "crf"
        else if (!codec.supportsCrf && codec.supportsBitrate)
            rateControl = "vbr"
        else if (codec.supportsCrf)
            rateControl = "crf"
    }

    function formatWorkAreaTime(seconds) {
        const clamped = Math.max(0, seconds)
        const m = Math.floor(clamped / 60)
        const s = clamped - m * 60
        const whole = Math.floor(s)
        const frac = Math.floor((s - whole) * 100)
        return String(m).padStart(2, "0") + ":" + String(whole).padStart(2, "0") + "."
               + String(frac).padStart(2, "0")
    }

    function applyGifDefaults() {
        if (!(fpsNum > 0) || frameRateId === "project") {
            fpsNum = 15
            fpsDen = 1
            frameRateId = frameRateIdFor(15, 1)
        }
        if (EditorState.workAreaActive)
            exportRangeMode = "workarea"
    }

    function openDialog() {
        containerOptions = EditorState.exportContainerOptions()
        videoCodecs = EditorState.exportVideoCodecs()
        audioCodecs = EditorState.exportAudioCodecs()
        scaleOptions = EditorState.exportScaleOptions()
        frameRateOptions = EditorState.exportFrameRateOptions()
        timelineChoices = EditorState.exportTimelineChoices()
        sequenceId = EditorState.activeSequenceId
        exportTimelineScope = "current"
        selectedSequenceIds = [EditorState.activeSequenceId]

        var defaults = EditorState.exportDefaultSettings()
        var remembered = EditorState.lastExportSettings()
        var hasRemembered = EditorState.hasLastExportSettings()
        var src = hasRemembered ? remembered : defaults

        exportMode = hasRemembered && src.gifExport ? "gif"
                : hasRemembered && src.audioOnly ? "audio" : "video"
        containerOverride = hasRemembered ? (src.containerOverride || "") : ""
        videoCodecId = firstAvailableId(videoCodecs, src.videoCodecId || defaults.videoCodecId || "h264")
        includeAudio = hasRemembered ? (src.includeAudio !== false) : true
        audioCodecId = firstAvailableId(audioCodecs, src.audioCodecId || defaults.audioCodecId || "aac")
        audioSampleRate = hasRemembered ? (src.audioSampleRate || 0) : 0
        audioChannels = hasRemembered && src.audioChannels === 1 ? 1 : 2
        rateControl = src.rateControl || defaults.rateControl || "crf"
        if (rateControl === "bitrate")
            rateControl = "vbr"
        crf = src.crf
        if (videoCodecId === "h264" || videoCodecId === "h264_10")
            crf = Math.max(1, crf)
        videoBitrateKbps = src.videoBitrateKbps || defaults.videoBitrateKbps || 12000
        videoPreset = src.videoPreset || defaults.videoPreset || "medium"
        audioBitrateKbps = src.audioBitrateKbps || defaults.audioBitrateKbps || 192
        syncAudioBitrateChoice()

        colorMode = hasRemembered && src.colorMode ? src.colorMode : "sdr"
        colorSpace = hasRemembered && src.colorSpace ? src.colorSpace : (isHdrSelected ? "bt2020" : "bt709")
        transferFunction = hasRemembered && src.transferFunction ? src.transferFunction
                           : (colorMode === "hdr10" ? "pq" : colorMode === "hlg" ? "hlg" : "bt709")
        sdrToHdr = hasRemembered ? (src.sdrToHdr === true) : false
        hdrPeakNits = hasRemembered && src.hdrPeakNits > 0 ? src.hdrPeakNits : 1000
        hdrDiffuseWhiteNits = hasRemembered && src.hdrDiffuseWhiteNits > 0 ? src.hdrDiffuseWhiteNits : 203
        hdrHighlightRolloff = hasRemembered ? src.hdrHighlightRolloff : 0.5
        hdrShadowLift = hasRemembered ? src.hdrShadowLift : 0.0
        hdrPreviewEnabled = false
        hdrPreviewUrl = ""

        targetWidth = hasRemembered ? (src.targetWidth || 0) : 0
        targetHeight = hasRemembered ? (src.targetHeight || 0) : 0
        customResolution = targetWidth > 0 && targetHeight > 0
        if (customResolution) {
            scaleId = "custom"
        } else {
            var restoredScale = false
            if (hasRemembered && src.scaleId && scaleOptions.length > 0) {
                for (var i = 0; i < scaleOptions.length; ++i) {
                    if (scaleOptions[i].id === src.scaleId) {
                        scaleId = scaleOptions[i].id
                        targetHeight = scaleOptions[i].targetHeight
                        restoredScale = true
                        break
                    }
                }
            }
            if (!restoredScale && scaleOptions.length > 0) {
                scaleId = scaleOptions[0].id
                targetHeight = scaleOptions[0].targetHeight
            }
        }

        var restoredNum = src.fpsNum
        var restoredDen = src.fpsDen
        if (!(restoredNum > 0) || !(restoredDen > 0)) {
            restoredNum = 0
            restoredDen = 1
        }
        fpsNum = restoredNum
        fpsDen = restoredDen
        frameRateId = frameRateIdFor(restoredNum, restoredDen)
        if (exportMode === "gif")
            applyGifDefaults()

        exportWorkAreaOnly = EditorState.workAreaActive && (remembered.exportWorkAreaOnly === true)
        exportRangeMode = exportWorkAreaOnly ? "workarea" : "timeline"
        embedChapters = remembered.embedChapters

        customFileName = Qt.platform.os === "android"
            ? EditorState.projectFile.projectName + "_" + Qt.formatDateTime(new Date(), "yyyyMMdd_HHmmss")
            : EditorState.projectFile.projectName

        var meta = EditorState.projectFile.projectMetadata
        tagTitleField.text = meta.title || EditorState.projectFile.projectName || ""
        tagArtistField.text = meta.author || ""
        tagAlbumField.text = ""
        tagCommentField.text = meta.description || ""

        activePresetId = "custom"
        activeTab = "video"
        refreshCodecMeta()
        syncComboIndices()
        open()
    }

    function openAudioOnly() {
        openDialog()
        exportMode = "audio"
        activeTab = "audio"
        syncComboIndices()
    }

    function syncComboIndices() {
        if (containerCombo)
            containerCombo.currentIndex = Math.max(0, containerCombo.indexOfValue(containerOverride))
        if (timelineCombo)
            timelineCombo.currentIndex = Math.max(0, timelineCombo.indexOfValue(sequenceId))
        if (frameRateCombo)
            frameRateCombo.currentIndex = Math.max(0, frameRateCombo.indexOfValue(frameRateId))
        if (videoCodecCombo)
            videoCodecCombo.currentIndex = Math.max(0, videoCodecCombo.indexOfValue(videoCodecId))
        if (audioCodecCombo)
            audioCodecCombo.currentIndex = Math.max(0, audioCodecCombo.indexOfValue(audioCodecId))
        if (audioBitrateCombo)
            audioBitrateCombo.currentIndex = Math.max(0, audioBitrateCombo.indexOfValue(audioBitrateChoice))
        if (sampleRateCombo)
            sampleRateCombo.currentIndex = Math.max(0, sampleRateCombo.indexOfValue(audioSampleRate))
        if (presetCombo && videoSupportsPreset && videoPresetList.length > 0) {
            var pi = videoPresetList.indexOf(videoPreset)
            presetCombo.currentIndex = pi >= 0 ? pi : Math.max(0, videoPresetList.indexOf(currentVideoCodec.defaultPreset || ""))
        }
    }

    function buildSettings() {
        var s = {
            "scaleId": scaleId,
            "targetWidth": customResolution ? targetWidth : 0,
            "targetHeight": targetHeight,
            "fpsNum": isAudioOnly ? 0 : fpsNum,
            "fpsDen": isAudioOnly ? 1 : fpsDen,
            "containerOverride": containerOverride,
            "videoCodecId": videoCodecId,
            "rateControl": videoLossless ? "crf" : rateControl,
            "crf": crf,
            "videoBitrateKbps": videoBitrateKbps,
            "videoPreset": videoPreset,
            "includeAudio": isAudioOnly ? true : includeAudio,
            "audioCodecId": audioCodecId,
            "audioBitrateKbps": audioBitrateKbps,
            "audioSampleRate": audioSampleRate,
            "audioChannels": audioChannels,
            "audioOnly": isAudioOnly,
            "gifExport": isGifExport,
            "colorMode": colorMode,
            "bitDepth": bitDepth,
            "colorSpace": colorSpace,
            "transferFunction": transferFunction,
            "sdrToHdr": sdrToHdr,
            "hdrPeakNits": hdrPeakNits,
            "hdrDiffuseWhiteNits": hdrDiffuseWhiteNits,
            "hdrHighlightRolloff": hdrHighlightRolloff,
            "hdrShadowLift": hdrShadowLift,
            "exportWorkAreaOnly": (exportRangeMode === "workarea") && EditorState.workAreaActive && exportsOpenTimeline,
            "bakes": useBakes ? "all" : "none",
            "embedChapters": embedChapters && !isGifExport,
            "sequenceId": sequenceId
        }
        if (exportRangeMode === "workarea" && EditorState.workAreaActive && exportsOpenTimeline) {
            s.startUs = Math.round(EditorState.workAreaInSeconds * 1000000)
            s.endUs = Math.round(EditorState.workAreaOutSeconds * 1000000)
        } else if (exportRangeMode === "selected" && hasSelectedClip && exportsOpenTimeline) {
            const clip = EditorState.tracks[EditorState.selectedTrack].clips[EditorState.selectedClip]
            s.startUs = Math.round(clip.start * 1000000)
            s.endUs = Math.round((clip.start + clip.duration) * 1000000)
        }
        if (isAudioOnly) {
            if (tagTitleField.text.length) s.metadataTitle = tagTitleField.text
            if (tagArtistField.text.length) s.metadataArtist = tagArtistField.text
            if (tagAlbumField.text.length) s.metadataAlbum = tagAlbumField.text
            if (tagCommentField.text.length) s.metadataComment = tagCommentField.text
        }
        return s
    }

    property var sceneCodeNext: null
    function withSceneCode(next) {
        if (EditorState.exportNeedsSceneCode(buildSettings())) {
            sceneCodeNext = next
            sceneCodeDialog.open()
            return
        }
        next()
    }

    onAccepted: {
        if (!compatInfo.ok) {
            Toasts.warning(compatInfo.errors.length > 0 ? compatInfo.errors[0] : qsTr("Incompatible export settings"))
            return
        }
        withSceneCode(checkBakes)
    }

    function checkBakes() {
        if (useBakes && exportsMainTimeline && !isAudioOnly && !isGifExport && exportRangeMode !== "selected") {
            const wholeRange = !(exportRangeMode === "workarea" && EditorState.workAreaActive && exportsOpenTimeline)
            staleBakes = EditorState.bakes.staleBakesIn(
                wholeRange ? 0 : EditorState.workAreaInSeconds,
                wholeRange ? EditorState.durationSeconds : EditorState.workAreaOutSeconds)
            if (staleBakes.length > 0) {
                staleBakesDialog.open()
                return
            }
        }
        startExport("all")
    }

    function pickOutput() {
        var container = isGifExport ? "gif"
                : containerOverride.length > 0 ? containerOverride
                : isAudioOnly ? EditorState.exportPreferredAudioOnlyContainer(audioCodecId)
                : EditorState.exportPreferredContainer(videoCodecId, audioCodecId)
        var filters = EditorState.exportSaveFilters(container, isAudioOnly)
        var suffix = EditorState.exportDefaultSuffix(container, isAudioOnly)
        var dialogTitle = isGifExport ? qsTr("Export GIF")
                : isAudioOnly ? qsTr("Export Audio") : qsTr("Export Video")
        var suggestedName = customFileName.trim().length > 0
                ? customFileName.trim()
                : EditorState.projectFile.projectName
        return FileDialogs.saveFile(dialogTitle, filters, suggestedName, suffix,
                                    EditorState.lastExportFolder())
    }

    function startExport(bakeMode) {
        if (exportTimelineScope === "linked" || exportTimelineScope === "selected") {
            const ids = exportTimelineScope === "linked"
                        ? EditorState.linkedTimelineIds()
                        : selectedSequenceIds
            if (!ids || ids.length === 0) {
                Toasts.warning(qsTr("Select at least one timeline to export."))
                return
            }
            const settings = buildSettings()
            settings.bakes = useBakes ? bakeMode : "none"
            EditorState.exportTimelinesBatch(ids, settings)
            Toasts.info(qsTr("Batch export started…"))
            return
        }
        var url = pickOutput()
        if (url != "") {
            const settings = buildSettings()
            settings.bakes = useBakes ? bakeMode : "none"
            EditorState.exportWithSettings(url, settings)
            Toasts.info(qsTr("Export started…"))
        } else {
            Toasts.info(qsTr("Export cancelled."))
        }
    }

    function queueExport(target) {
        var url = pickOutput()
        if (url == "")
            return
        const jobId = RenderQueue.addCurrent(url, buildSettings(), target)
        if (jobId === "")
            return
        Toasts.info(target === "farm" ? qsTr("Sent to the render farm")
                    : RenderQueue.autoStart ? qsTr("Added to the render queue")
                    : qsTr("Added to the render queue. Press Start there to render it."))
        root.close()
    }

    readonly property bool queueAvailable: Qt.platform.os !== "android" && Qt.platform.os !== "wasm"
    extraButtons: {
        if (!queueAvailable)
            return []
        const buttons = [{ id: "queue", text: qsTr("Add to queue") }]
        if (RenderFarm.running)
            buttons.push({ id: "farm", text: qsTr("Send to farm") })
        return buttons
    }
    onExtraClicked: (id) => withSceneCode(() => queueExport(id === "farm" ? "farm" : "local"))

    ThemedDialog {
        id: sceneCodeDialog
        title: qsTr("3D scenes are waiting for permission")
        preferredWidth: Theme.dialogWidthSm
        showFooter: false
        acceptOnReturn: false
        contentItem: Column {
            width: parent ? parent.width : Theme.dialogWidthSm
            spacing: Theme.spacingLg
            ThemedLabel {
                width: parent.width; size: "sm"; wrapMode: Text.Wrap
                text: qsTr("This project contains 3D scene code that hasn’t run on this device, and the export would miss those scenes.")
            }
            Row {
                spacing: Theme.spacingMd
                ThemedButton {
                    variant: "primary"; text: qsTr("Run scene code")
                    onClicked: { sceneCodeDialog.close(); EditorState.projectFile.acceptSceneCode(); root.sceneCodeNext() }
                }
                ThemedButton { variant: "ghost"; text: qsTr("Not now"); onClicked: sceneCodeDialog.close() }
            }
        }
    }

    ThemedDialog {
        id: staleBakesDialog
        title: qsTr("Some pre-rendered sections are out of date")
        preferredWidth: Theme.dialogWidthSm
        showFooter: false
        acceptOnReturn: false
        contentItem: Column {
            width: parent ? parent.width : Theme.dialogWidthSm
            spacing: Theme.spacingLg
            ThemedLabel {
                width: parent.width; size: "sm"; wrapMode: Text.Wrap
                text: qsTr("%n pre-rendered section(s) no longer match your edits.", "", root.staleBakes.length)
            }
            Flow {
                width: parent.width; spacing: Theme.spacingSm
                ThemedButton {
                    variant: "primary"; text: qsTr("Re-render first")
                    onClicked: { staleBakesDialog.close(); EditorState.bakes.rebakeAllStale(); Toasts.info(qsTr("Re-baking.")) }
                }
                ThemedButton { text: qsTr("Render live"); onClicked: { staleBakesDialog.close(); root.startExport("fresh") } }
                ThemedButton { text: qsTr("Export as is"); onClicked: { staleBakesDialog.close(); root.startExport("all") } }
                ThemedButton { variant: "ghost"; text: qsTr("Cancel"); onClicked: staleBakesDialog.close() }
            }
        }
    }

    contentItem: ColumnLayout {
        width: parent ? parent.width : 580
        implicitHeight: Math.min(Math.max(360, tabContent.implicitHeight + tabBar.implicitHeight + footerSummary.implicitHeight + 24),
                                 root.availableContentHeight)
        spacing: Theme.spacingSm

        // Compact DaVinci Resolve-style top tab bar
        Rectangle {
            id: tabBar
            Layout.fillWidth: true
            height: 34
            radius: Theme.radiusSm
            color: Theme.panelSecondaryBg
            border.width: 1
            border.color: Theme.panelBorder

            RowLayout {
                anchors.fill: parent
                anchors.margins: 2
                spacing: 2

                Repeater {
                    model: [
                        { id: "presets", label: qsTr("Presets") },
                        { id: "video", label: qsTr("Video") },
                        { id: "color", label: qsTr("Color / HDR") },
                        { id: "audio", label: qsTr("Audio") },
                        { id: "output", label: qsTr("Output") }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool selected: root.activeTab === modelData.id
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusXs
                        color: selected ? Theme.primary : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: modelData.label
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeXs
                            font.weight: selected ? Font.DemiBold : Font.Normal
                            color: selected ? Theme.primaryForeground : Theme.mutedForeground
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.activeTab = modelData.id
                                if (modelData.id === "color" && root.hdrPreviewEnabled)
                                    root.refreshHdrPreview()
                            }
                        }
                    }
                }
            }
        }

        // Scrollable compact tab body
        Flickable {
            id: bodyFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: tabContent.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            property int dragLocks: 0
            interactive: contentHeight > height && dragLocks === 0
            ScrollBar.vertical: AppScrollBar { policy: ScrollBar.AsNeeded }

            Column {
                id: tabContent
                width: bodyFlick.width
                spacing: Theme.spacingSm

                // ================= PRESETS TAB =================
                Column {
                    width: parent.width
                    spacing: Theme.spacingSm
                    visible: root.activeTab === "presets"

                    ThemedLabel {
                        width: parent.width; size: "xs"; tone: "muted"; wrapMode: Text.Wrap
                        text: qsTr("Select a starting preset. Every setting remains fully editable on the other tabs.")
                    }

                    GridLayout {
                        width: parent.width
                        columns: width >= 460 ? 2 : 1
                        columnSpacing: Theme.spacingSm
                        rowSpacing: Theme.spacingSm

                        Repeater {
                            model: root.exportPresetsList
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: root.activePresetId === modelData.id
                                Layout.fillWidth: true
                                implicitHeight: presetCol.implicitHeight + 16
                                radius: Theme.radiusSm
                                color: selected ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.16)
                                                : Theme.panelSecondaryBg
                                border.width: 1
                                border.color: selected ? Theme.primary : Theme.panelBorder

                                Column {
                                    id: presetCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: 10
                                    spacing: 2

                                    ThemedLabel {
                                        size: "sm"
                                        text: modelData.name
                                        tone: selected ? "default" : "default"
                                    }
                                    ThemedLabel {
                                        width: parent.width
                                        size: "xs"
                                        tone: "muted"
                                        wrapMode: Text.Wrap
                                        text: modelData.desc
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.applyPreset(modelData)
                                }
                            }
                        }
                    }
                }

                // ================= VIDEO TAB =================
                Column {
                    width: parent.width
                    spacing: Theme.spacingSm
                    visible: root.activeTab === "video"

                    ThemedLabel {
                        width: parent.width; size: "sm"; tone: "muted"
                        visible: root.isAudioOnly
                        text: qsTr("Audio-only mode is active. Switch to Video on the Output tab to edit video settings.")
                    }

                    ExportDialogGifSection {
                        id: gifSection
                        dialog: root
                        visible: root.isGifExport
                    }

                    GridLayout {
                        width: parent.width
                        columns: 2
                        columnSpacing: Theme.spacingMd
                        rowSpacing: Theme.spacingSm
                        visible: root.exportMode === "video"

                        // Container
                        ThemedLabel { text: qsTr("Format"); size: "sm"; Layout.preferredWidth: 110 }
                        ThemedComboBox {
                            id: containerCombo
                            Layout.fillWidth: true
                            textRole: "label"
                            valueRole: "id"
                            model: root.containerOptions
                            onActivated: function (i) {
                                root.containerOverride = root.containerOptions[i].id
                                root.activePresetId = "custom"
                            }
                        }

                        // Video Codec
                        ThemedLabel { text: qsTr("Codec"); size: "sm" }
                        ThemedComboBox {
                            id: videoCodecCombo
                            Layout.fillWidth: true
                            textRole: "label"
                            valueRole: "id"
                            model: root.videoCodecs
                            onActivated: function (index) {
                                var item = root.videoCodecs[index]
                                if (!item || !item.available) {
                                    currentIndex = Math.max(0, indexOfValue(root.videoCodecId))
                                    return
                                }
                                root.videoCodecId = item.id
                                root.activePresetId = "custom"
                                root.applyVideoCodecDefaults(item)
                                root.refreshCodecMeta()
                                root.syncComboIndices()
                            }
                        }

                        // Resolution
                        ThemedLabel { text: qsTr("Resolution"); size: "sm" }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 4
                            Repeater {
                                model: root.scaleOptions
                                delegate: ThemedChip {
                                    required property var modelData
                                    text: modelData.id === "source" ? qsTr("Source") : modelData.label.split(" · ")[0]
                                    selected: !root.customResolution && root.scaleId === modelData.id
                                    tooltip: qsTr("%1×%2").arg(modelData.width).arg(modelData.height)
                                    onClicked: {
                                        root.customResolution = false
                                        root.scaleId = modelData.id
                                        root.targetWidth = 0
                                        root.targetHeight = modelData.targetHeight
                                        root.activePresetId = "custom"
                                        if (modelData.videoBitrateKbps)
                                            root.videoBitrateKbps = modelData.videoBitrateKbps
                                    }
                                }
                            }
                            ThemedChip {
                                text: qsTr("Custom")
                                selected: root.customResolution
                                onClicked: {
                                    root.customResolution = true
                                    root.scaleId = "custom"
                                    if (root.targetWidth <= 0) root.targetWidth = EditorState.projectFile.projectWidth
                                    if (root.targetHeight <= 0) root.targetHeight = EditorState.projectFile.projectHeight
                                    root.activePresetId = "custom"
                                }
                            }
                        }

                        // Custom Width x Height row
                        ThemedLabel { text: qsTr("Custom size"); size: "sm"; visible: root.customResolution }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.spacingSm
                            visible: root.customResolution
                            ThemedNumberField {
                                Layout.fillWidth: true
                                from: 128; to: 7680; step: 2; unit: "px"
                                value: root.targetWidth > 0 ? root.targetWidth : EditorState.projectFile.projectWidth
                                onEdited: function (v) { root.targetWidth = Math.round(v); root.activePresetId = "custom" }
                            }
                            ThemedLabel { text: "×"; size: "sm" }
                            ThemedNumberField {
                                Layout.fillWidth: true
                                from: 128; to: 4320; step: 2; unit: "px"
                                value: root.targetHeight > 0 ? root.targetHeight : EditorState.projectFile.projectHeight
                                onEdited: function (v) { root.targetHeight = Math.round(v); root.activePresetId = "custom" }
                            }
                        }

                        // Frame rate
                        ThemedLabel { text: qsTr("Frame rate"); size: "sm" }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.spacingSm
                            ThemedComboBox {
                                id: frameRateCombo
                                Layout.fillWidth: true
                                textRole: "label"
                                valueRole: "id"
                                model: root.frameRateModel
                                onActivated: function (index) {
                                    root.applyFrameRateChoice(root.frameRateModel[index])
                                }
                            }
                            ThemedNumberField {
                                Layout.preferredWidth: 100
                                visible: root.frameRateCustom
                                from: 1; to: 240; step: 1; unit: "fps"
                                value: root.fpsNum > 0 ? root.fpsNum : EditorState.projectFile.projectFps
                                onEdited: function (v) { root.fpsNum = Math.round(v); root.fpsDen = 1 }
                            }
                        }

                        // Quality quick tier
                        ThemedLabel { text: qsTr("Quality"); size: "sm"; visible: !root.videoLossless }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            visible: !root.videoLossless
                            Repeater {
                                model: [
                                    { id: "low", label: qsTr("Low") },
                                    { id: "medium", label: qsTr("Medium") },
                                    { id: "high", label: qsTr("High") },
                                    { id: "ultra", label: qsTr("Ultra") }
                                ]
                                delegate: ThemedChip {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    text: modelData.label
                                    onClicked: root.applyQualityTier(modelData.id)
                                }
                            }
                        }

                        // Rate Control
                        ThemedLabel { text: qsTr("Rate control"); size: "sm"; visible: !root.videoLossless }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            visible: !root.videoLossless
                            ThemedToggleButton {
                                Layout.fillWidth: true
                                text: qsTr("CRF")
                                checked: root.rateControl === "crf"
                                enabled: root.videoSupportsCrf
                                onClicked: { root.rateControl = "crf"; root.activePresetId = "custom" }
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true
                                text: qsTr("VBR")
                                checked: root.rateControl === "vbr"
                                enabled: root.videoSupportsBitrate
                                onClicked: { root.rateControl = "vbr"; root.activePresetId = "custom" }
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true
                                text: qsTr("CBR")
                                checked: root.rateControl === "cbr"
                                enabled: root.videoSupportsBitrate
                                onClicked: { root.rateControl = "cbr"; root.activePresetId = "custom" }
                            }
                        }

                        // CRF Slider
                        ThemedLabel {
                            text: qsTr("CRF (%1)").arg(root.crf)
                            size: "sm"
                            visible: !root.videoLossless && root.rateControl === "crf" && root.videoSupportsCrf
                        }
                        ThemedSlider {
                            Layout.fillWidth: true
                            visible: !root.videoLossless && root.rateControl === "crf" && root.videoSupportsCrf
                            from: (root.videoCodecId === "h264" || root.videoCodecId === "h264_10") ? 1 : 0
                            to: 51; stepSize: 1
                            value: root.crf
                            valueFormatter: function (v) { return qsTr("RF %1").arg(Math.round(v)) }
                            onMoved: { root.crf = Math.round(value); root.activePresetId = "custom" }
                        }

                        // Bitrate (kbps)
                        ThemedLabel {
                            text: root.rateControl === "cbr" ? qsTr("CBR Bitrate") : qsTr("Target Bitrate")
                            size: "sm"
                            visible: !root.videoLossless && root.rateControl !== "crf" && root.videoSupportsBitrate
                        }
                        ThemedNumberField {
                            Layout.fillWidth: true
                            visible: !root.videoLossless && root.rateControl !== "crf" && root.videoSupportsBitrate
                            from: 100; to: 150000; step: 500; unit: "kbps"
                            value: root.videoBitrateKbps
                            onEdited: function (v) { root.videoBitrateKbps = Math.round(v); root.activePresetId = "custom" }
                        }

                        // Encoder preset
                        ThemedLabel {
                            text: qsTr("Encode speed")
                            size: "sm"
                            visible: root.videoSupportsPreset && root.videoPresetList.length > 0
                        }
                        ThemedComboBox {
                            id: presetCombo
                            Layout.fillWidth: true
                            visible: root.videoSupportsPreset && root.videoPresetList.length > 0
                            model: root.videoPresetList
                            onActivated: function (index) {
                                if (index >= 0 && index < root.videoPresetList.length) {
                                    root.videoPreset = root.videoPresetList[index]
                                    root.activePresetId = "custom"
                                }
                            }
                        }
                    }

                    ThemedLabel {
                        width: parent.width; size: "xs"; tone: "muted"; wrapMode: Text.Wrap
                        visible: root.exportMode === "video"
                        text: qsTr("Encoder: %1 (%2-bit %3). Unavailable software codecs (e.g. x265) are disabled in this Android build.")
                            .arg(root.currentVideoCodec.label || root.videoCodecId)
                            .arg(root.videoBitDepth)
                            .arg(root.currentVideoCodec.hardware ? qsTr("Hardware") : qsTr("Software"))
                    }
                }

                // ================= COLOR / HDR TAB =================
                Column {
                    width: parent.width
                    spacing: Theme.spacingSm
                    visible: root.activeTab === "color"

                    GridLayout {
                        width: parent.width
                        columns: 2
                        columnSpacing: Theme.spacingMd
                        rowSpacing: Theme.spacingSm

                        ThemedLabel { text: qsTr("Dynamic range"); size: "sm"; Layout.preferredWidth: 120 }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("SDR (709)")
                                checked: root.colorMode === "sdr"
                                onClicked: { root.setColorMode("sdr"); root.activePresetId = "custom"; hdrPreviewTimer.restart() }
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("HDR10 (PQ)")
                                checked: root.colorMode === "hdr10"
                                onClicked: { root.setColorMode("hdr10"); root.activePresetId = "custom"; hdrPreviewTimer.restart() }
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("HLG HDR")
                                checked: root.colorMode === "hlg"
                                onClicked: { root.setColorMode("hlg"); root.activePresetId = "custom"; hdrPreviewTimer.restart() }
                            }
                        }

                        ThemedLabel { text: qsTr("Color space"); size: "sm" }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("Rec.709")
                                checked: root.colorSpace === "bt709"
                                onClicked: { root.colorSpace = "bt709"; root.activePresetId = "custom" }
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("Rec.2020")
                                checked: root.colorSpace === "bt2020"
                                onClicked: { root.colorSpace = "bt2020"; root.activePresetId = "custom" }
                            }
                        }

                        ThemedLabel { text: qsTr("Transfer"); size: "sm" }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("BT.709")
                                checked: root.transferFunction === "bt709"
                                onClicked: { root.transferFunction = "bt709"; root.activePresetId = "custom" }
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("PQ")
                                checked: root.transferFunction === "pq"
                                onClicked: { root.transferFunction = "pq"; root.activePresetId = "custom" }
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("HLG")
                                checked: root.transferFunction === "hlg"
                                onClicked: { root.transferFunction = "hlg"; root.activePresetId = "custom" }
                            }
                        }

                        ThemedLabel { text: qsTr("SDR → HDR"); size: "sm" }
                        RowLayout {
                            Layout.fillWidth: true
                            ThemedSwitch {
                                checked: root.sdrToHdr
                                enabled: root.isHdrSelected || root.colorSpace === "bt2020"
                                onToggled: {
                                    root.sdrToHdr = checked
                                    root.activePresetId = "custom"
                                    hdrPreviewTimer.restart()
                                }
                            }
                            ThemedLabel {
                                Layout.fillWidth: true; size: "xs"; tone: "muted"
                                text: qsTr("Real BT.709 → BT.2020 gamut & tone-mapping (%1-bit)").arg(root.videoBitDepth)
                            }
                        }

                        ThemedLabel {
                            text: qsTr("Peak luminance")
                            size: "sm"
                            visible: root.isHdrSelected || root.sdrToHdr
                        }
                        ThemedSlider {
                            Layout.fillWidth: true
                            visible: root.isHdrSelected || root.sdrToHdr
                            from: 200; to: 4000; stepSize: 50
                            value: root.hdrPeakNits
                            valueFormatter: function (v) { return Math.round(v) + " nits" }
                            onMoved: { root.hdrPeakNits = Math.round(value); hdrPreviewTimer.restart() }
                        }

                        ThemedLabel {
                            text: qsTr("Diffuse white")
                            size: "sm"
                            visible: root.isHdrSelected || root.sdrToHdr
                        }
                        ThemedSlider {
                            Layout.fillWidth: true
                            visible: root.isHdrSelected || root.sdrToHdr
                            from: 100; to: 400; stepSize: 1
                            value: root.hdrDiffuseWhiteNits
                            valueFormatter: function (v) { return Math.round(v) + " nits" }
                            onMoved: { root.hdrDiffuseWhiteNits = Math.round(value); hdrPreviewTimer.restart() }
                        }

                        ThemedLabel {
                            text: qsTr("Highlight roll-off")
                            size: "sm"
                            visible: root.isHdrSelected || root.sdrToHdr
                        }
                        ThemedSlider {
                            Layout.fillWidth: true
                            visible: root.isHdrSelected || root.sdrToHdr
                            from: 0; to: 1; stepSize: 0.05
                            value: root.hdrHighlightRolloff
                            valueFormatter: function (v) { return Math.round(v * 100) + "%" }
                            onMoved: { root.hdrHighlightRolloff = value; hdrPreviewTimer.restart() }
                        }

                        ThemedLabel {
                            text: qsTr("Shadow lift")
                            size: "sm"
                            visible: root.isHdrSelected || root.sdrToHdr
                        }
                        ThemedSlider {
                            Layout.fillWidth: true
                            visible: root.isHdrSelected || root.sdrToHdr
                            from: -0.5; to: 0.5; stepSize: 0.05
                            value: root.hdrShadowLift
                            valueFormatter: function (v) { return (v >= 0 ? "+" : "") + v.toFixed(2) }
                            onMoved: { root.hdrShadowLift = value; hdrPreviewTimer.restart() }
                        }
                    }

                    // SDR vs HDR Preview comparison box
                    Rectangle {
                        width: parent.width
                        visible: root.isHdrSelected || root.sdrToHdr
                        radius: Theme.radiusSm
                        color: Theme.panelSecondaryBg
                        border.width: 1
                        border.color: Theme.panelBorder
                        implicitHeight: prevCol.implicitHeight + 12

                        Column {
                            id: prevCol
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 6

                            RowLayout {
                                width: parent.width
                                ThemedLabel { text: qsTr("Conversion Preview"); size: "xs"; Layout.fillWidth: true }
                                ThemedToggleButton {
                                    text: qsTr("SDR")
                                    checked: !root.hdrPreviewEnabled
                                    onClicked: { root.hdrPreviewEnabled = false; root.refreshHdrPreview() }
                                }
                                ThemedToggleButton {
                                    text: qsTr("HDR Sim")
                                    checked: root.hdrPreviewEnabled
                                    onClicked: { root.hdrPreviewEnabled = true; root.refreshHdrPreview() }
                                }
                            }

                            Image {
                                width: parent.width
                                height: 140
                                visible: root.hdrPreviewUrl.length > 0
                                fillMode: Image.PreserveAspectFit
                                cache: false
                                source: root.hdrPreviewUrl
                            }

                            ThemedLabel {
                                width: parent.width; size: "xs"; tone: "muted"; wrapMode: Text.Wrap
                                text: qsTr("Note: SDR sources do not carry real native HDR highlight detail. This converter applies exact Rec.709 → Rec.2020 gamut mapping, PQ/HLG transfer, and mastering/CLL metadata.")
                            }
                        }
                    }
                }

                // ================= AUDIO TAB =================
                Column {
                    width: parent.width
                    spacing: Theme.spacingSm
                    visible: root.activeTab === "audio"

                    GridLayout {
                        width: parent.width
                        columns: 2
                        columnSpacing: Theme.spacingMd
                        rowSpacing: Theme.spacingSm

                        ThemedLabel { text: qsTr("Include audio"); size: "sm"; Layout.preferredWidth: 110; visible: !root.isAudioOnly }
                        ThemedSwitch {
                            visible: !root.isAudioOnly
                            checked: root.includeAudio
                            onToggled: root.includeAudio = checked
                        }

                        ThemedLabel { text: qsTr("Audio codec"); size: "sm"; enabled: root.includeAudio || root.isAudioOnly }
                        ThemedComboBox {
                            id: audioCodecCombo
                            Layout.fillWidth: true
                            enabled: root.includeAudio || root.isAudioOnly
                            textRole: "label"
                            valueRole: "id"
                            model: root.audioCodecs
                            onActivated: function (index) {
                                var item = root.audioCodecs[index]
                                if (!item || !item.available) {
                                    currentIndex = Math.max(0, indexOfValue(root.audioCodecId))
                                    return
                                }
                                root.audioCodecId = item.id
                                root.activePresetId = "custom"
                                root.refreshCodecMeta()
                            }
                        }

                        ThemedLabel { text: qsTr("Sample rate"); size: "sm"; enabled: root.includeAudio || root.isAudioOnly }
                        ThemedComboBox {
                            id: sampleRateCombo
                            Layout.fillWidth: true
                            enabled: root.includeAudio || root.isAudioOnly
                            textRole: "label"
                            valueRole: "value"
                            model: root.sampleRateModel
                            onActivated: function (index) {
                                root.audioSampleRate = root.sampleRateModel[index].value
                                root.activePresetId = "custom"
                            }
                        }

                        ThemedLabel { text: qsTr("Channels"); size: "sm"; enabled: root.includeAudio || root.isAudioOnly }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            enabled: root.includeAudio || root.isAudioOnly
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("Stereo (2.0)")
                                checked: root.audioChannels === 2
                                onClicked: { root.audioChannels = 2; root.activePresetId = "custom" }
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("Mono (1.0)")
                                checked: root.audioChannels === 1
                                onClicked: { root.audioChannels = 1; root.activePresetId = "custom" }
                            }
                        }

                        ThemedLabel {
                            text: qsTr("Bitrate")
                            size: "sm"
                            visible: !root.audioLossless
                            enabled: root.includeAudio || root.isAudioOnly
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.spacingSm
                            visible: !root.audioLossless
                            enabled: root.includeAudio || root.isAudioOnly
                            ThemedComboBox {
                                id: audioBitrateCombo
                                Layout.fillWidth: true
                                textRole: "label"
                                valueRole: "value"
                                model: root.audioBitrateModel
                                onActivated: function (index) {
                                    root.applyAudioBitrateChoice(root.audioBitrateModel[index].value)
                                }
                            }
                            ThemedNumberField {
                                Layout.preferredWidth: 100
                                visible: root.audioBitrateChoice === "custom"
                                from: 32; to: 512; step: 16; unit: "kbps"
                                value: root.audioBitrateKbps
                                onEdited: function (v) { root.audioBitrateKbps = Math.round(v) }
                            }
                        }
                    }

                    // Audio-only metadata tags
                    Column {
                        width: parent.width
                        spacing: Theme.spacingXs
                        visible: root.isAudioOnly

                        ThemedLabel { text: qsTr("Audio Metadata Tags"); size: "xs"; tone: "muted" }
                        GridLayout {
                            width: parent.width
                            columns: 2
                            columnSpacing: Theme.spacingSm
                            rowSpacing: 4
                            ThemedLabel { text: qsTr("Title"); size: "xs" }
                            ThemedTextField { id: tagTitleField; Layout.fillWidth: true }
                            ThemedLabel { text: qsTr("Artist"); size: "xs" }
                            ThemedTextField { id: tagArtistField; Layout.fillWidth: true }
                            ThemedLabel { text: qsTr("Album"); size: "xs" }
                            ThemedTextField { id: tagAlbumField; Layout.fillWidth: true }
                            ThemedLabel { text: qsTr("Comment"); size: "xs" }
                            ThemedTextArea { id: tagCommentField; Layout.fillWidth: true; height: 56 }
                        }
                    }

                    ThemedLabel {
                        width: parent.width; size: "xs"; tone: "muted"; wrapMode: Text.Wrap
                        text: qsTr("Supported on this Android build: AAC, WAV (16/24-bit), Opus, AC3, FLAC. MP3 encoder is not bundled.")
                    }
                }

                // ================= OUTPUT TAB =================
                Column {
                    width: parent.width
                    spacing: Theme.spacingSm
                    visible: root.activeTab === "output"

                    GridLayout {
                        width: parent.width
                        columns: 2
                        columnSpacing: Theme.spacingMd
                        rowSpacing: Theme.spacingSm

                        ThemedLabel { text: qsTr("Export type"); size: "sm"; Layout.preferredWidth: 110 }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("Video")
                                checked: root.exportMode === "video"
                                onClicked: { root.exportMode = "video"; root.syncComboIndices() }
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("Audio Only")
                                checked: root.exportMode === "audio"
                                onClicked: { root.exportMode = "audio"; root.syncComboIndices() }
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("GIF")
                                enabled: EditorState.exportGifAvailable()
                                checked: root.exportMode === "gif"
                                onClicked: { root.exportMode = "gif"; root.applyGifDefaults(); root.syncComboIndices() }
                            }
                        }

                        ThemedLabel { text: qsTr("Export range"); size: "sm" }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("Entire Timeline")
                                checked: root.exportRangeMode === "timeline"
                                onClicked: root.exportRangeMode = "timeline"
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("In/Out")
                                enabled: EditorState.workAreaActive && root.exportsOpenTimeline
                                checked: root.exportRangeMode === "workarea"
                                onClicked: root.exportRangeMode = "workarea"
                            }
                            ThemedToggleButton {
                                Layout.fillWidth: true; text: qsTr("Selected Clip")
                                enabled: root.hasSelectedClip && root.exportsOpenTimeline
                                checked: root.exportRangeMode === "selected"
                                onClicked: root.exportRangeMode = "selected"
                            }
                        }

                        ThemedLabel { text: qsTr("File name"); size: "sm" }
                        ThemedTextField {
                            Layout.fillWidth: true
                            text: root.customFileName
                            placeholderText: EditorState.projectFile.projectName
                            onTextEdited: root.customFileName = text
                        }

                        ThemedLabel { text: qsTr("Timeline"); size: "sm"; visible: root.timelineChoices.length > 1 }
                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: root.timelineChoices.length > 1
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                ThemedChip {
                                    text: qsTr("Current")
                                    selected: root.exportTimelineScope === "current"
                                    onClicked: root.exportTimelineScope = "current"
                                }
                                ThemedChip {
                                    text: qsTr("All Linked")
                                    selected: root.exportTimelineScope === "linked"
                                    onClicked: root.exportTimelineScope = "linked"
                                }
                                ThemedChip {
                                    text: qsTr("Selected")
                                    selected: root.exportTimelineScope === "selected"
                                    onClicked: root.exportTimelineScope = "selected"
                                }
                            }

                            ThemedComboBox {
                                id: timelineCombo
                                Layout.fillWidth: true
                                visible: root.exportTimelineScope === "current"
                                textRole: "name"
                                valueRole: "id"
                                model: root.timelineChoices
                                onActivated: function (index) {
                                    root.sequenceId = root.timelineChoices[index].id
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                visible: root.exportTimelineScope === "selected"
                                spacing: 2

                                Repeater {
                                    model: root.timelineChoices
                                    delegate: ThemedCheckBox {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        text: modelData.name + " (" + modelData.width + "×" + modelData.height
                                              + (modelData.aspectLabel ? " · " + modelData.aspectLabel : "")
                                              + (modelData.linkedToMaster ? " · Linked" : (modelData.id === "" ? " · Master" : "")) + ")"
                                        checked: root.selectedSequenceIds.indexOf(modelData.id) >= 0
                                        onToggled: {
                                            const copy = root.selectedSequenceIds.slice()
                                            const idx = copy.indexOf(modelData.id)
                                            if (checked && idx < 0)
                                                copy.push(modelData.id)
                                            else if (!checked && idx >= 0)
                                                copy.splice(idx, 1)
                                            root.selectedSequenceIds = copy
                                        }
                                    }
                                }
                            }
                        }
                    }

                    ThemedCheckBox {
                        width: parent.width
                        visible: !root.isGifExport && EditorState.bookmarks.length > 0
                        text: qsTr("Embed %n bookmark(s) as chapters", "", EditorState.bookmarks.length)
                        checked: root.embedChapters
                        onToggled: root.embedChapters = checked
                    }

                    ThemedCheckBox {
                        width: parent.width
                        visible: root.exportMode === "video" && EditorState.bakes.bakes.length > 0
                        enabled: root.exportsMainTimeline && root.exportRangeMode !== "selected"
                        text: qsTr("Use pre-rendered sections")
                        checked: root.useBakes
                        onToggled: root.useBakes = checked
                    }

                    ThemedLabel {
                        width: parent.width; size: "xs"; tone: "muted"; wrapMode: Text.Wrap
                        text: qsTr("Save location is chosen when you tap Export. For a single PNG still, use Export Current Frame from the project menu. Image sequence export requires a desktop folder picker.")
                    }
                }
            }
        }

        // Compact compatibility warnings + file size footer
        Column {
            id: footerSummary
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: root.compatInfo.errors || []
                delegate: Rectangle {
                    required property string modelData
                    width: parent.width
                    implicitHeight: errTxt.implicitHeight + 8
                    radius: Theme.radiusXs
                    color: Qt.rgba(Theme.destructive.r, Theme.destructive.g, Theme.destructive.b, 0.16)
                    border.width: 1
                    border.color: Theme.destructive
                    ThemedLabel {
                        id: errTxt
                        anchors.fill: parent
                        anchors.margins: 4
                        size: "xs"
                        wrapMode: Text.Wrap
                        text: modelData
                    }
                }
            }

            Repeater {
                model: root.compatInfo.warnings || []
                delegate: Rectangle {
                    required property string modelData
                    width: parent.width
                    implicitHeight: warnTxt.implicitHeight + 8
                    radius: Theme.radiusXs
                    color: Qt.rgba(Theme.warning.r, Theme.warning.g, Theme.warning.b, 0.14)
                    border.width: 1
                    border.color: Theme.warning
                    ThemedLabel {
                        id: warnTxt
                        anchors.fill: parent
                        anchors.margins: 4
                        size: "xs"
                        wrapMode: Text.Wrap
                        text: modelData
                    }
                }
            }

            ExportDialogSizeEstimate {
                width: parent.width
                dialog: root
            }
        }
    }
}
