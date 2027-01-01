# Drift Studio Changelog

Tracks customizations made on top of upstream [`CutWire-Studios/Drift`](https://github.com/CutWire-Studios/Drift) commit `b9875318` (GNU GPLv3).

> **License note:** All modifications remain licensed under the GNU General Public License v3.0 (see [`LICENSE`](LICENSE)). Modified files are documented below to satisfy GPLv3 notice requirements and keep upstream `CHANGELOG.md` untouched.

## Unreleased — Stage 15: Timeline Tab Deletion Fix & Upgraded Extract Audio

### Fixed / Improved
- **Timeline deletion tab-bar reactivity bug (`src/qml/components/timeline/TimelineSequenceTabs.qml`, `src/app/editor/appcontroller/AppControllerTimeline.cpp`):**
  - **Root cause:** `TimelineSequenceTabs.allTabs` called the non-reactive `Q_INVOKABLE` `EditorState.compositeSequences()`, so deleting Timeline 2/3 removed it from project state but left its stale tab visible in the tab bar.
  - Added reactive `tabRevision` bumped on `EditorState.onSequenceTabsChanged()` and `onActiveSequenceIdChanged()`, cleared `tabMenu.targetSeq` on delete, and emitted `sequenceTabsChanged()` inside `AppController::settleUndoRefresh()` so deletes, adds, renames, and Undo/Redo update the tab bar immediately.
  - Verified deleting an active timeline switches straight to Master (`""`), deleting Timeline 2 keeps Timeline 3 accessible, and deleted timelines never reappear after saving/reopening.
- **Extract Audio placement, feedback & context menu (`src/app/editor/appcontroller/AppControllerComposite.cpp`, `src/qml/components/timeline/TimelineClipContextMenu.qml`):**
  - Updated `AppController::extractAudioFromClip()` to place the extracted independent audio clip on an audio track **directly below the original video track** (skipping adjustment lanes pinned to that track, reusing an unlocked non-overlapping audio row right below or inserting a new one immediately beneath the video track), preserving exact start/duration/sync with zero re-encoding and zero duplicated video file size.
  - Added graceful missing-audio error warning when a clip has no embedded audio stream, plus processing/success toast notifications in the menu.
  - Added a labeled **`Duplicate`** item right below `Paste` and highlighted **`Extract audio`** with cyan styling and the `audioLines` icon alongside `Cut`, `Copy`, `Paste`, `Delete`, `Split clip`, `Rename clip…`, and `Properties` (working on both desktop right-click and Android long-press).

## Unreleased — Stage 14: Smart Automatic Video Track Creation & Clip-Count Deletion

### Added / Fixed
- **Clip-count-based automatic secondary video track deletion (`src/app/editor/AppController.h`, `src/app/editor/appcontroller/AppControllerTracks.cpp`, `src/app/editor/appcontroller/AppControllerTimeline.cpp`):**
  - Added `AppController::pruneEmptiedSecondaryTracks(before, touchedTrackIds)` with `mainVideoTrackId()` protecting the bottom-most top-level video track (**Main Video Track / V1**).
  - Always runs inside `deleteSelection()` (both UI deletions and `deleteClipsById()`, regardless of `ripple` mode) **before** `pushProjectEdit(before, ...)`:
    - Deleting the sole or final clip in a secondary video track (`V2`, `V3`, …) removes that empty track inside the same undo step (`remainingClipCount == 0`).
    - Deleting one clip when `remainingClipCount > 0` leaves the track, remaining clips, unique track ID, and sync untouched.
    - Strictly preserves **Main Video Track (`V1`)**, **Audio tracks**, **locked tracks**, **active recording track**, and unrelated overlay tracks (text/subtitle/shape).
    - **Undo** restores both the deleted clip and its original parent track (exact ID and index); **Redo** removes both again.
- **Anchored Main Track Drop Preview & V2 Reuse (`src/qml/TimelinePanel.qml`, `src/qml/components/timeline/TrackHeaderColumn.qml`, `src/qml/components/timeline/TimelineNewTrackGhost.qml`):**
  - Kept `trackRowTop()` and `totalTracksHeight()` completely unchanged during `dropCreatesNewTrack` so the **Main Track (`V1`)** and all existing track headers remain anchored at their exact screen Y position during a B-Roll drag.
  - Anchored the temporary **`New Layer – Drop Here`** ghost lane (and matching `+ New Layer` header pill) immediately above the target boundary (`dropNewTrackIndex === 0` sits flush above Main Track); canceling removes it with zero shift.
  - Tightened the top edge hit zone on `V2+` when a second video track already exists so dropping another B-Roll into `V2` **reuses `V2`** instead of creating unnecessary tracks (while keeping the generous `40%` top zone on `V1` when no `V2` exists yet).

## Unreleased — Stage 13: Faster Video Import, Enlarged Preview Panel, 100% Default Zoom & One-Way Linked Multi-Timeline System

### Added / Improved
- **Faster Android video import (`src/engine/platform/AndroidUri.h`, `src/engine/platform/AndroidUri.cpp`, `src/app/bin/AssetLibrary.cpp`):**
  - Added kernel-level **`AndroidUri::copyFdFast()`** (`sendfile(2)` in 64 MiB chunks with 8 MiB fallback) so any Android `content://` fallback copy runs at storage speed instead of Qt's buffered `QFile` IPC loop.
  - Split cover thumbnail emission from multi-frame filmstrip decode inside `startThumbJob()` so video thumbnails light up in the Media Library immediately without blocking on full filmstrip extraction.
  - Streamed multi-file imports (`total > 1`) directly into the bin as each file resolves instead of blocking the entire batch on the slowest file.
- **Enlarged Video Preview Panel (`src/qml/PreviewPanel.qml`, `src/qml/components/preview/PreviewTransportBar.qml`):**
  - Compacted `PreviewTransportBar` to stay on **one sleek ~32 px row** across tablet/desktop widths (eliminating the wasted double-row height below the picture) while keeping timecode, transport controls, transform-overlay toggle, and fullscreen button cleanly aligned with zero overlap.
  - Reduced non-fullscreen `panelViewport` outer margins from `Theme.spacingLg` to `4 px` (just enough gutter for corner handles), giving significantly more vertical and horizontal room to the actual video frame at native aspect ratio.
- **Default Clip Transform Zoom = 100% (`src/qml/components/properties/TransformInspector.qml`):**
  - Explicitly initialized `value: 1.0` on both `scaleSlider` and `scaleSliderPhone` (preventing uninitialized pre-binding readout), added a subtle **`100%` gold detent tick** on the track, and enabled double-tap reset to `100%` on the Zoom readout while preserving all manually saved clip zoom values.
- **One-Way Linked Multi-Timeline System (`src/core/project/Project.h`, `src/core/project/Project.cpp`, `src/core/project/ProjectJson.h`, `src/core/project/parts/SaveParts.cpp`, `src/app/editor/TimelineViews.h`, `src/app/editor/ProjectFileController.cpp`, `src/app/editor/AppController.h`, `src/app/editor/appcontroller/AppControllerComposite.cpp`, `src/app/editor/appcontroller/AppControllerTimeline.cpp`, `src/qml/components/timeline/TimelineSequenceTabs.qml`, `src/qml/TimelinePanel.qml`, `src/qml/components/timeline/TimelineToolbar.qml`):**
  - Extended `drift::Sequence` with per-timeline `width`/`height`, `linkedToMaster`, and clip-level conflict/local tracking lists (`syncedMasterClipIds`, `localFramingClipIds`, `locallyModifiedClipIds`, `localAddedClipIds`, `localDeletedClipIds`), persisted across `.drift` JSON, multi-part saves, recovery, and undo/redo (`detachedCopy()`).
  - Swapped active canvas dimensions inside `Project::activateSequence()` so preview, compositor, safe guides, and export automatically render each timeline at its own exact resolution and aspect ratio.
  - Implemented **strict one-way synchronization (`Master → Linked Child Timelines`)** directly inside `AppController::pushProjectEdit()`:
    - Edits on **Master (`""`)** incrementally sync added/removed/moved/trimmed/split clips, tracks, transitions, color grading, CST, LUTs, effects, keyframes, speed, opacity, rotation, and audio to every linked child timeline while preserving each child's independent aspect-ratio framing and protecting local non-framing edits (conflict indicator + `Resync from Master`).
    - Edits on **secondary/child timelines** stay strictly local and **never** propagate back to Master or sibling timelines.
  - Added dedicated always-visible `28 px` **`TimelineSequenceTabs`** strip right above `TimelineToolbar` showing `[Timeline 1 — Master 16:9] [Linked 9:16] [+ Add Timeline]`, with presets (`16:9`, `9:16`, `1:1`, `4:5`, `4:3`, `Custom W×H`), **Fit / Fill (Smart Reframe)**, rename, change aspect ratio, duplicate independent, enable/disable one-way sync, resync, and delete.
- **Multi-Timeline Batch Export (`src/app/editor/appcontroller/AppControllerProject.cpp`, `src/qml/components/dialogs/ExportDialog.qml`):**
  - Added **Current / All Linked / Selected** export scope controls in `ExportDialog.qml` with per-timeline resolution & aspect-ratio checklist.
  - Implemented `AppController::exportTimelinesBatch()` to sequentially export each timeline using `exportView(seqId)` at its own independent resolution and framing.

## Unreleased — Stage 12: DJI D-Log / D-Log M Input Options in Color Space Transform (CST)

### Added
- **DJI D-Log & D-Log M in Color Space Transform (`effects/color_grade/effect.json`, `effects/color_grade/main.frag`, `src/app/color/ColorController.cpp`, `src/qml/components/panels/ColorPanel.qml`):**
  - Expanded `cstInputSpace` (`0..10`): added **`9: DJI D-Gamut`** (official DJI Cinema Color System whitepaper, D65, `wp_err = 2.22e-16`) and **`10: DJI D-Log M Gamut`** (measured fit to official DJI D-Log M conversion LUTs, D65, `wp_err = 1.11e-16`).
  - Expanded `cstInputGamma` (`0..13`): added **`12: DJI D-Log`** (official whitepaper curve, continuous at `0.14`, 18% grey `0.3988`) and **`13: DJI D-Log M`** (measured fit to DJI's official LUTs, continuous toe below `0.09`, 18% grey `0.407`).
  - Added two one-tap CST presets: **`DJI D-Log to Rec.709`** (`dlog`) and **`DJI D-Log M to Rec.709`** (`dlogm`).
- **Bundled LUTs skipped per user request:** Removed the draft `looks/dji_pocket4_dlog_normal/` and `looks/dji_pocket4_dlog_vivid/` files and reverted `CMakeLists.txt` `looks/` QRC bundling. Users can still import any `.cube` LUT manually via **`Import LUT`** into **`My LUTs`** (e.g., from [dji.com/global/lut](https://www.dji.com/global/lut)).

## Unreleased — Stage 11: CapCut-Inspired Unified Timeline Redesign

### Added / Changed
- **Unified Video + Original Audio Clips (`src/app/editor/appcontroller/AppControllerTimeline.cpp`):**
  - Reversed Stage 9e's automatic split on import/add by removing the 4 automatic `attachLinkedAudioCompanion()` calls (`addClipFromAsset`, `addClipsFromAssets`, `addClipFromAssetOnNewTrackAt`, `addClipFromAssetAt`). Imported videos now keep both picture and original embedded audio inside **one synchronized clip** on the video track (`suppressEmbeddedAudio = false`) without spawning an extra audio track.
  - Existing projects with separated linked video/audio tracks remain fully compatible and playable.
- **Extract Audio (zero re-encode), Restore Audio & Recombine Audio (`src/app/editor/AppController.h`, `src/app/editor/appcontroller/AppControllerComposite.cpp`, `src/qml/components/timeline/TimelineClipContextMenu.qml`):**
  - Added `extractAudioFromClip()` — creates an **independent unlinked audio-only clip** referencing the exact same source file and audio stream (zero re-encoding, exact start/duration/trim synchronization) on an audio track and sets `suppressEmbeddedAudio = true` on the video clip to prevent duplicate playback.
  - Added `canRestoreEmbeddedAudio()` / `restoreEmbeddedAudio()` — re-enables the original embedded audio stream on a video clip in one undo step.
  - Added `canRecombineLinkedAudio()` / `recombineLinkedAudio()` — safe migration action to merge legacy separated linked audio back into its video clip and clean up emptied audio tracks in one undo step.
  - Reorganized the right-click / long-press clip context menu with **Select**, **Copy**, **Cut**, **Paste**, **Copy attributes**, **Paste attributes**, **Split clip**, **Extract audio**, **Separate audio (linked)**, **Restore original audio**, **Combine audio into video**, **Delete**, **Rename clip…**, and **Properties** while preserving all existing Drift tools and submenus.
- **CapCut-Style Visuals, Sharp Adaptive Thumbnails & Distinct Waveforms (`src/ui/timeline/TimelineTrackItem.cpp`, `src/ui/timeline/ClipThumbnailStore.h`, `src/ui/timeline/ClipThumbnailStore.cpp`):**
  - Styled video clip headers with a crisp **teal/turquoise band** (`#0F5E63`) displaying filename + duration (`MM:SS` / `HH:MM:SS`), tighter `96 px` multi-frame filmstrip tiles, and a clear dark-teal lower waveform strip (`#072A2E`) with turquoise peaks (`#2DD4BF`) visible down to `20 px` body height (distinct from purple `#8F5DBA` extracted audio-only clips).
  - Made thumbnail decode height scale dynamically with rendered track height and DPR (`36–160 px`) so Short tracks stay fast while Default/Tall tracks decode sharply; tracked `requestedHeight` in `ClipThumbnailStore` so growing a track re-decodes sharper frames asynchronously with zero flicker (and keyed GPU `QSGTexture` by `path@height` for dangling-node safety).
  - Raised Android `ClipThumbnailStore` LRU budget from `16 MiB` to `32 MiB`.
- **Track Height Presets, Touch Bottom-Edge Resize, Duplicate Track & Track Header Menu (`src/app/editor/appcontroller/AppControllerTracks.cpp`, `src/qml/components/timeline/TrackHeaderContextMenu.qml`, `src/qml/components/timeline/TrackHeaderControls.qml`, `src/qml/components/timeline/TrackHeaderBottomResize.qml`, `src/qml/TimelinePanel.qml`):**
  - Added `resetTrackHeight()`, `setAllTracksHeightScale()`, and `duplicateTrack()` (single-step undo).
  - Added a global **Track Height presets** dropdown (**Short `0.65`**, **Default `1.0`**, **Tall `1.65`**, **Reset track heights**) in the top-left corner of the track header column, and updated per-track height submenu labels to **Short / Default / Tall / Reset track height** (persisted with the project via `track.heightScale`).
  - Enabled **touch vertical drag resizing** on track bottom edges (`touchHitSize: width`, `touchHitHeight: 16`, `forcePreventStealing: true`).
  - Disabled aggressive `trackAutoFitScale` shrinking so explicit Short/Default/Tall heights take effect cleanly with vertical scrolling across 10–20+ tracks (keeping the manual **Fit tracks to panel** button available).
  - Kept the **three-dot (`…`) menu** always visible and right-aligned on every track header with **Rename**, **Track height**, **Duplicate track**, **Lock/Unlock**, **Hide/Show**, and **Delete track**, reserving its slot in `TrackHeaderControls.fit` so icons never overlap track names.

## Unreleased — Stage 10: Professional Color Space Transform (CST) in Color Tab

### Added / Changed
- **32-bit float GPU Color Space Transform pipeline (`effects/color_grade/effect.json`, `effects/color_grade/main.frag`):**
  - Added 9 CST parameters under `group: "CST"` (`cstEnabled`, `cstBypass`, `cstInputSpace`, `cstInputGamma`, `cstOutputSpace`, `cstOutputGamma`, `cstToneMap`, `cstGamutMap`, `cstMaxNits`) executed directly inside the `color.grade` GPU fragment shader for exact parity across **Preview, Scopes, Thumbnails, and Export**, plus automatic Undo/Redo, project save/load, and `resetGroup("CST")`.
  - When `cstEnabled == false` or `cstBypass == true`, the original grading pipeline executes untouched with zero double transformations.
  - When active, executes: Input Gamma EOTF decode → RGB-to-XYZ (D65) matrix (Bradford-adapted for DCI-P3 D63) → Rec.709 linear working space (unclamped) → linear Exposure / Planckian WB → existing grade stack in extended sRGB (preserving `> 1.0` highlights & negative out-of-gamut chroma even with LUTs active) → Luminance-preserving Tone Mapping (`DaVinci-style`, `Reinhard`, `Hable`, `Simple`, `None`) → XYZ (D65) → Output Color Space → Gamut Mapping (`None`, `Saturation Compression` C1 knee at 80% chroma, `Luminance-Preserving` constant-luma projection) → Output Gamma OETF encode.
  - Supported **9 input spaces:** Rec.709, Rec.2020, DCI-P3, sRGB, DaVinci Wide Gamut, ARRI Wide Gamut 3, Sony S-Gamut3.Cine, Canon Cinema Gamut, Blackmagic Wide Gamut Gen 4/5.
  - Supported **12 input gammas:** Rec.709, Gamma 2.4, Gamma 2.2, sRGB, Cineon Film Log, ARRI LogC3, ARRI LogC4, Sony S-Log3, Canon Log 2, Canon Log 3, Blackmagic Film Gen 5, DaVinci Intermediate.
  - Supported **5 output spaces:** Rec.709, Rec.2020, DCI-P3, sRGB, DaVinci Wide Gamut.
  - Supported **6 output gammas:** Gamma 2.4, Gamma 2.2, Rec.709, sRGB, PQ (SMPTE ST 2084), HLG (ITU-R BT.2100). Diffuse white `1.0` maps to `203 nits` (`PQ=0.5807`, `HLG=0.7500` per ITU-R BT.2408).
- **Video color metadata auto-suggestion & documentary presets (`src/engine/decode/probe/MediaProbe.h`, `src/engine/decode/probe/MediaProbe.cpp`, `src/app/color/ColorController.h`, `src/app/color/ColorController.cpp`):**
  - Added `colorPrimaries` and `colorTransfer` to `StreamInfo`, populated from `AVCodecParameters` via `av_color_primaries_name` / `av_color_transfer_name`.
  - Added `ColorController::suggestCstFromMetadata()` (cached per file path + size + mtime; never forces a preset when unknown) and `ColorController::applyCstPreset()` (atomic single-step undo) for all 7 presets: `Standard Rec.709`, `Sony S-Log3 to Rec.709`, `Canon Log to Rec.709`, `ARRI LogC to Rec.709`, `Blackmagic Film to Rec.709`, `HDR PQ Output`, and `HDR HLG Output`.
- **Compact CST UI section (`src/qml/components/panels/ColorPanel.qml`):**
  - Added a collapsible **`Color Space Transform`** section right below `Basic Correction` and before `Color Wheels`, matching the Stage 9d neutral dark grey pill + neon cyan label style.
  - Controls in order: Enable / Bypass / Reset header, Preset dropdown + optional Detected Metadata chip (with one-tap `Apply`), `Input Space`, `Input Gamma`, `Output Space`, `Output Gamma`, `Tone Mapping`, `Gamut Mapping`, plus conditional `Peak (nits)` slider (`100–4000` nits) and an honest SDR-to-HDR note when PQ/HLG output is selected.
  - Added `Reset Color Space Transform` entry to the panel's reset menu.
- **Verification:** Python math suite verified all 9 forward / 5 inverse GLSL matrices (`max_id_err = 2.06e-07`, `max_wp_err = 7.29e-08`), ES 3.0 heuristics, strict monotonicity & peak bounds across all 5 tone mappers, constant-luminance skin-tone-safe gamut mapping, and ITU-R BT.2408 PQ/HLG white levels. `qmllint` reported zero syntax/binding errors in the new CST section.

## Unreleased — Stage 9h: Live New-Layer Drop Space Preview When Dragging B-Roll / Images

### Added / Improved
- **Live second-layer opening preview (`src/qml/TimelinePanel.qml`, `src/qml/components/timeline/TrackHeaderColumn.qml`, `src/qml/components/timeline/TimelineNewTrackGhost.qml`, `src/qml/components/timeline/TimelineNewTrackGhostLane.qml`):**
  - Dragging a video, image, sticker, graphic, or emoji above the main video track (generous upper `40%` zone of the topmost track) now **physically opens a visible empty layer gap** (`dropGhostSpacerHeight`, `30–48 px`), pushing existing tracks and left headers down together and showing a clear neutral dark grey + neon gold **`+ Layer`** / **`+ New Layer — Drop here`** slot.
  - Zero-flicker hysteresis keeps the opened space rock-solid while the pointer remains inside it, and un-shifts `y` below it so dragging back down onto `Video 1`, exiting the timeline, or canceling automatically collapses/deactivates the temporary layer space immediately. Dropping inside creates the new layer cleanly right there (with its linked audio layer mirrored below `Audio 1`).

## Unreleased — Stage 9g: Instant Zero-Copy Android Gallery Video Import

### Fixed / Improved
- **Eliminated slow multi-gigabyte copy on Android Gallery video import (`android/AndroidManifest.xml`, `src/engine/platform/AndroidUri.h`, `src/engine/platform/AndroidUri.cpp`, `src/app/bin/AssetLibrary.cpp`, `src/app/platform/FileDialogs.cpp`):**
  - **Root cause:** `materializeImportUrl()` previously copied every picked Android `content://` video file byte-by-byte in 1 MiB `QFile` chunks into app internal storage (`Location::Imports`), taking 30–90+ seconds for large 4K DJI videos and doubling storage usage.
  - Added `READ_MEDIA_VIDEO`, `READ_MEDIA_IMAGES`, `READ_MEDIA_AUDIO`, and `READ_EXTERNAL_STORAGE` (`maxSdkVersion="32"`) permissions and scheduled a single non-blocking permission request at startup (`FileDialogs` singleton).
  - Implemented `AndroidUri::resolveReadableLocalPath()` to resolve real POSIX-readable filesystem paths across direct `_data`, `com.android.externalstorage.documents`, `com.android.providers.downloads.documents` (`raw:`), `com.android.providers.media.documents`, Android 13–17 Photo Picker `/media/<id>`, and an exact `_display_name + _size` MediaStore match (zero bytes copied, instant import, zero extra disk usage).
  - Upgraded the fallback copy path (used only for cloud/virtual URIs or when permission is denied) to **4 MiB** reusable buffers with file pre-allocation while preserving the original `1 MiB + size` SHA-1 dedup key.

## Unreleased — Stage 9f: Mirrored Video / Audio Track Stack Order (V3, V2, V1 | A1, A2, A3)

### Fixed
- **Mirrored Video/Audio track alignment (`src/app/editor/appcontroller/AppControllerInternal.cpp`, `src/app/editor/appcontroller/AppControllerInternal.h`):**
  - **Root cause:** `audioTrackInsertIndexForVideoTrack()` checked `ownerOrdinal > sourceOrdinal` instead of `ownerOrdinal < sourceOrdinal`, placing the newest/highest video layer's audio **at the top** of the audio stack (touching `Video 1`) and pushing `Video 1`'s audio down to the bottom (`V3, V2, V1 | A3, A2, A1`). In addition, `attachLinkedAudioCompanion()` previously reused the first non-overlapping audio track regardless of owner video track.
  - Flipped the comparison to `ownerOrdinal < sourceOrdinal` so linked tracks always mirror outward from the `Video 1` / `Audio 1` center seam: **`Video 3, Video 2, Video 1 | Audio 1, Audio 2, Audio 3`**.
  - Updated `attachLinkedAudioCompanion()` to only reuse an existing unlocked Audio track whose `ownerVideoOrdinalForAudioTrack()` matches `sourceOrdinal` so `Video 1`'s audio stays on `Audio 1`, `Video 2`'s audio goes on `Audio 2` below `Audio 1`, and `Video 3`'s audio goes on `Audio 3` below `Audio 2`.

## Unreleased — Stage 9e: Instant Split at Playhead, Auto-Fit Active Tracks & Auto-Separated Linked Video/Audio Tracks

### Added / Improved
- **Instant Split at Playhead (`src/qml/components/timeline/TimelineToolbar.qml`, `src/qml/components/timeline/TimelineToolbarActions.qml`, `src/app/editor/appcontroller/AppControllerTimeline.cpp`):**
  - Tapping the Scissors (`cut`) button now immediately calls `EditorState.splitAtPlayheadForSelection()` and clears any active cut mode instead of requiring a second tap on the timeline.
  - Updated `splitAtPlayheadForSelection()` so if the current selection doesn't span the playhead, it falls back cleanly to splitting whatever unlocked clip(s) sit under the playhead (keeping linked Video + Audio pairs split together and preserving single-step Undo/Redo).
- **Auto-Fit All Active Timeline Tracks Simultaneously (`src/qml/TimelinePanel.qml`, `src/qml/components/timeline/TrackHeaderColumn.qml`):**
  - Added `trackAutoFitScale` computed from `flick.height` and total visible track heights so 1 active track keeps its full comfortable height while 2, 3, 4+ active tracks proportionally shrink together (down to a `24 px` readable minimum) so all active layers stay visible at once without vertical scrolling.
  - Shared `autoFitScale` with `TrackHeaderColumn` so left track headers and right clip lanes stay 100% pixel-aligned.
- **Auto-Separate Video & Audio into Linked Tracks + Always-Visible Link/Unlink (`src/app/editor/appcontroller/AppControllerInternal.h`, `src/app/editor/appcontroller/AppControllerInternal.cpp`, `src/app/editor/appcontroller/AppControllerTimeline.cpp`, `src/qml/components/timeline/TimelineToolbar.qml`, `src/qml/components/timeline/TimelineToolbarActions.qml`):**
  - Added `attachLinkedAudioCompanion()`, wired into all four add-media paths (`addClipFromAsset`, `addClipsFromAssets`, `addClipFromAssetOnNewTrackAt`, `addClipFromAssetAt`): videos with embedded audio automatically place picture on the Video track and audio on a separate Audio track, **linked** via `linkId` (`suppressEmbeddedAudio = true`), reusing an existing non-overlapping unlocked Audio track when available so sequential clips stay neatly organized on one Video + one Audio layer.
  - Undo removes both the video clip and its linked audio companion (and any auto-created Audio track) in a single step.
  - Moved `unlink` and `link` directly after `undo`/`redo` in the default toolbar layout and kept them always shown on the toolbar (disabled when not applicable) so users can link/unlink separated Video and Audio layers anytime with one tap.

## Unreleased — Stage 9d: Unified Neutral Grey Pills + Neon Text Across All Pages & Timeline Toolbar Overlap Fix

### Fixed
- **Timeline Toolbar icon overlap/clipping (`src/qml/components/timeline/TimelineToolbar.qml`, `src/qml/components/timeline/TimelineSequenceTabs.qml`, `src/qml/components/timeline/TimelineToolbarZoomSlider.qml`, `src/qml/components/timeline/TimelineToolbarToolButton.qml`):**
  - **Root cause:** `leftControls` (`clip: true`) ran out of horizontal width directly through the middle of the `Slip` (`↔`) icon right next to `rightControls`'s `Overlap` (`⌥`) button, cutting `Slip` in half and clipping `deleteLeft`, `deleteRight`, `separateAudio`, `unlink`, `link`, `saveFrame`, `copyFrame`, and the `…` Overflow button.
  - Wrapped `leftControls` inside a horizontally scrollable `Flickable` (`leftFlick`, `HorizontalFlick`, `StopAtBounds`, `interactive: contentWidth > width`), pinned `overflowButton` (`…`) **outside** `leftFlick` beside `rightControls` so it is always visible, fixed `TimelineSequenceTabs.gapStart` to use `leftGroup.x`, compacted icon-only pill width (`26 px`) + row spacing (`3 px`), and made `TimelineToolbarZoomSlider` responsive (`72 px` below `1200 px`).

### Improved
- **Unified Neutral Grey Pill + Neon Text Design System across ALL pages, tabs, columns, and menus:**
  - **#1 Scopes (`src/qml/components/panels/ScopesPanel.qml`):** Preserved the existing grey/white button backgrounds (`preserveBackground: true`) while coloring `Histogram`, `Waveform`, `RGB Parade`, and `Vectorscope` labels in distinct neon colors (with automatic luminance darkening on bright/white selected fills so contrast stays crisp).
  - **#2 Right Inspector (`src/qml/PropertiesPanel.qml`, `src/qml/components/properties/TransformInspector.qml`, `src/qml/components/PropertyKeyframeRow.qml`, `src/qml/components/properties/ShapeCropSection.qml`):** Replaced tinted colored pill washes with clean neutral dark grey separated pills (`Theme.panelAccent`, `1 px` `Theme.panelBorder` border), preserving all neon text/icon colors and Stage 9 5-column alignment. Enabled neutral grey pills + deterministic neon labels automatically for all dense `PropertyKeyframeRow` controls (`Audio`, `Video`, `Speed`, `Effects`, `Text`, `Shape`, `3D`).
  - **#3 Timeline Toolbar (`TimelineToolbarToolButton.qml`, `TimelineToolbarTimecode.qml`, `TimelineToolbarZoomReadout.qml`, `TimelineSequenceTabs.qml`):** Switched all toolbar pills to neutral dark grey separated backgrounds/borders with neon icons and text.
  - **Global pages, Color, Looks, Audio, Transition, Effects, Media & Menus:**
    - `AssetsPanelTabButton.qml` & `AssetCategoryChips.qml` — neutral grey separated pills + neon icons/text across all Media/Effects/Transitions/LUTs categories.
    - `WorkspaceSlot.qml` — converted all workspace tab strips (`Color Grading | LUTs / Looks | Effects | Inspector`, Edit, Audio, 3D, etc.) into separated neutral grey pills with distinct neon text.
    - `ColorPanel.qml`, `GradeSlider.qml`, `LooksPanel.qml` — neutral grey separated pills + neon labels across Color Grading sections, sliders, `Input LUT`, and `Import LUT`.
    - `CollapsibleSectionHeader.qml`, `CollapsibleSection.qml` — globally styled all section headers as separated neutral grey pills with neon text/chevrons (hairlines hidden).
    - `ThemedChip.qml`, `ThemedButton.qml` (`secondary` / `neonColor`), `ThemedSwitch.qml`, `ThemedMenuItem.qml`, `EditorHeaderWorkspaceButton.qml` — applied neutral grey separated pill + neon text globally while leaving primary `Export` / `Import media` and destructive buttons intact.

## Unreleased — Stage 9c: Separated Neon Pill Styling for Right Inspector (Area 2) & Timeline Toolbar (Area 3)

### Improved
- **Area 2 — Right Inspector (`src/qml/PropertiesPanel.qml`, `src/qml/components/properties/CollapsibleSectionHeader.qml`, `src/qml/components/CollapsibleSection.qml`, `src/qml/components/PropertyKeyframeRow.qml`, `src/qml/components/properties/TransformInspector.qml`, `src/qml/components/properties/ShapeCropSection.qml`, `src/qml/components/controls/ThemedSwitch.qml`, `src/qml/components/controls/ThemedButton.qml`, `src/qml/components/controls/ThemedChip.qml`):**
  - Applied the same separated dark rounded pill aesthetic (`radius: Theme.radiusSm`, `0.08/0.16/0.24` translucent fills, `1 px` / `1.5 px` neon borders, neon icons, and `Qt.lighter(color, 1.2–1.25)` labels) from the left Media tab bar (**Area 1**) across the entire right Inspector column.
  - Styled all top Inspector tabs (`Video`, `Audio`, `Effects`, `Transition`, `Image`, `File`, plus context-aware extra tabs) and every `CollapsibleSection` header (`Transform`, `Composite`, `Speed`, `Stabilization`, `Audio`, `Audio Effects`, `Effects`, `Masks`, `File Info`, `Clip & Crop`) with distinct per-item neon colors.
  - Styled all Transform controls (`Record keyframes`, `Position`, `X`, `Y`, `Scale`, `Zoom`, unlinked `Width`/`Height`, `Opacity`, `Rotation`, `Rotate`, `Flip`, `3D layer`, `Ignore camera`, `Orient.`, `Motion blur`, `Shape`, `Fit`, `Fill`, `Reset all`) in flush-aligned separated neon pills while preserving Stage 9's exact 5-column alignment (`Label 54 px | Slider | Value 48 px | Reset 20 px | Keyframe 22 px`).
  - Added opt-in `neonColor` (`"transparent"` default) to `ThemedSwitch`, `ThemedButton`, `ThemedChip`, and `accentColor` to `ShapeCropSection`, keeping all other app screens unchanged.
- **Area 3 — Timeline Toolbar (`src/qml/components/timeline/TimelineToolbarToolButton.qml`, `src/qml/components/timeline/TimelineToolbarActionSlot.qml`, `src/qml/components/timeline/TimelineToolbarTimecode.qml`, `src/qml/components/timeline/TimelineToolbarOverflowButton.qml`, `src/qml/components/timeline/TimelineToolbarZoomReadout.qml`, `src/qml/components/timeline/TimelineToolbarZoomControl.qml`, `src/qml/components/timeline/TimelineToolbar.qml`):**
  - Converted every timeline toolbar control (`Play`, `Timecode`, `Select`, `Cut`, `Delete`, `Undo`, `Redo`, `Slip`, `Trim Left/Right`, `Bookmark`, `Link/Unlink`, `Overflow`, `Overlap`, `Auto-select`, `Snapping`, `Ripple`, `Zoom Out`, zoom readout, `Zoom In`, `Fit`, `Mixer`, `Keyframe strip`, and `Overview`) into clearly separated rounded neon-bordered pills with distinct per-action colors and `4 px` spacing.

## Unreleased — Stage 9b: Preview Transport Auto-Arrange, Auto-Remove Empty B-Roll Tracks & Separated Colored Media Tabs

### Fixed / Improved
- **Bug #1 — Preview transport bar clipping on resize (`src/qml/components/preview/PreviewTransportBar.qml`):**
  - Replaced the overflowing single-row `RowLayout` with a responsive 1-row / 2-row anchored layout (`twoRow: width < singleRowNeeded`, zero circular bindings) whose `implicitHeight` updates cleanly inside `PreviewPanel.qml`.
  - When wide, keeps Timecode left, all 8 transport buttons optically centered, and Overlay Eye + Fullscreen right on a single row. When narrowed, automatically wraps to two balanced rows (Timecode + Eye/Fullscreen on top; all 8 transport controls centered below) and smoothly scales button size/spacing down to fit ultra-narrow widths so no icon ever clips off-screen.
- **Bug #2 — Empty B-roll track left behind after deleting its last clip (`src/app/editor/appcontroller/AppControllerTimeline.cpp`):**
  - Inside `deleteSelection()` (before `pushProjectEdit`), when `!ripple.has_value()`, automatically removes non-primary tracks emptied by that delete using the existing `removableEmptyTrackIndices()` helper.
  - Preserves undo symmetry (Undo restores both the track and the deleted clip in one step), keeps untouched empty tracks, locked tracks, the active recording track, and at least one remaining track.
- **Bug #3 — Separated colored pill buttons in left Media tab bar (`src/qml/components/assets/AssetsPanelTabButton.qml`, `src/qml/components/assets/AssetsPanelTabRail.qml`):**
  - Converted each horizontal category tab (`Media`, `Text`, `Subtitles`, `Captions`, `Speech`, `Stickers`, `Shapes`, etc.) into a clearly separated bordered rounded button (`spacing: 6 px`, `radius: Theme.radiusSm`, `1 px` border / `1.5 px` when active) matching the `New Folder` / `New timeline` / `Import` button style, with a distinct per-category dark-theme accent color (`tabAccentColor()`).

## Unreleased — Stage 9: Tablet UI/UX Bug Fixes (Xiaomi Pad 8 / Android 17)

### Fixed / Changed
- **#1 — Timeline clip trimming vs horizontal scrolling conflict (`src/qml/TimelinePanel.qml`, `src/qml/components/manip/HandleKnob.qml`, `src/qml/components/timeline/TimelineTrimHandle.qml`, `src/qml/components/timeline/TimelineClipItem.qml`):**
  - **Root cause:** `TimelinePanel.qml` (tablet desktop shell) lacked `scrollLocked`, `setScrollLocked(bool)`, `timelineViewX`, and `timelineViewW` (only the phone shell implemented them), so trim lock calls were no-ops and the timeline flick area kept panning horizontally during trim drags. Additionally, `HandleKnob.qml` disabled `preventStealing` for finger touch (`!pressedByTouch`), the right trim handle had a small outward hit area, and cancel paths did not release the lock.
  - Added `scrollLocked`, `timelineViewX`, `timelineViewW`, and `setScrollLocked(locked)` (cancels active flick/scroll animations) to `TimelinePanel.qml` and bound `flick.interactive: !root.scrollLocked`.
  - Added `forcePreventStealing` to `HandleKnob.qml` and enabled it in `TimelineTrimHandle.qml`, released the trim lock inside `onCanceled` / `onCancelled`, expanded symmetric touch trim hit zones (`outward` + `inward`), softened edge auto-scroll, and tightened `edgeGestureScrolled()` in `TimelineClipItem.qml` (`dy > dx * 1.4`) so slightly diagonal finger drags stay locked to trimming.
- **#2 — Left Media Panel vertical → horizontal top navigation (`src/qml/components/assets/AssetsPanelTabButton.qml`, `src/qml/components/assets/AssetsPanelTabRail.qml`, `src/qml/AssetsPanel.qml`):**
  - Converted the vertical category rail (`Media`, `Text`, `Subtitles`, `Captions`, `Speech`, `Stickers`, etc.) into a horizontally scrollable top navigation bar (`horizontal: true`, `42 px` touch height, yellow/gold active underline accent) above a full-width content area, freeing substantial horizontal space on tablets.
  - Updated `emojiPicker.x` in `AssetsPanel.qml` to clamp inside `assetsContent` (`Math.max(0, ...)`) instead of offsetting by `-tabRail.width`.
- **#3 — Right Inspector 5-column alignment (`src/qml/components/PropertyKeyframeRow.qml`, `src/qml/components/properties/TransformInspector.qml`):**
  - Standardized dense Inspector rows onto 5 aligned columns: **Label (`54 px`) | Slider (fill) | Numerical Value (`48 px` min, right-aligned with `4 px` right padding) | Reset slot (always reserved `20 px`) | Keyframe diamond (`22 px`)**.
  - Added `compactResetSlot` in `PropertyKeyframeRow.qml` so rows without inline reset (`X`, `Y`) no longer shift readouts right relative to `Opacity`/`Rotation`, raised dense `readoutBox.minFloor` to `48 px`, and hid the `0×` turns badge in dense mode until non-zero or actively typing so `Rotation` matches `Opacity`/`Scale`.
  - Aligned `TransformInspector.qml` labels (`X`, `Y`, `Zoom`, `Opacity`, `Rotation`, `Rotate`, `Flip`, `Orient.`) to `54 px`, aligned `Position`/`Scale` header buttons to columns 4 and 5 (`20 px` / `22 px`), moved linked `Scale` reset inline into column 4 of the `Zoom` row, matched `scaleReadout` (`48 px`, `rightPadding: 4`), and replaced `scaleKey`'s icon button with a matching `9×9` rotated diamond keyframe control.
- **#4 — Separate frames per Inspector property group:** **Deferred** per user instruction — awaiting the additional reference screenshot before finalizing card/frame styling.
- **#5 — Top toolbar `Export` button clipping fix (`src/qml/EditorHeader.qml`, `src/qml/components/shell/EditorHeader{Downloads,Settings,Help,Extras,Video,Projects}Button.qml`):**
  - Added `compact` icon-only mode (preserving `tooltip` and `Accessible.name`) to secondary header buttons and capped compact project pill width to `170 px` (with `projectsButton.maxWidth` elision).
  - Added `compactHeader: Qt.platform.os === "android" || root.width < 1380` in `EditorHeader.qml`, rendering `Save`, `Video`, `Marketplace`, `Settings`, `Help`, `Extras`, `Agent`, `Inspector`, and `Fullscreen` icon-only on tablets/narrow windows while keeping **`Export` always full icon + `"Export"` label** completely visible inside the right safe area. Lowered `searchField` minimum width to `96 px` and added narrow breakpoints (`Help < 900`, `Agent < 820`, `searchField < 760`).

## Unreleased — Stage 7: Third-Party `.cube` LUT Import (Android SAF) & Professional Video Scopes

### Fixed / Added
- **Fixed Android third-party `.cube` LUT import (`src/app/color/ColorController.cpp`, `src/engine/color/CubeLut.cpp`, `src/engine/packages/looks/LookImport.cpp`):**
  - **Root cause:** `ColorController::importLooks()` checked `url.isLocalFile()` and silently dropped every `content://` SAF URI returned by Android's document picker — importing nothing and showing zero feedback.
  - Added `stageLutUrlIfNeeded()` using `AndroidUri::isContentUri()` / `openForRead()` / `displayName()` and `storage::Location::Staged` to stage Android `content://` files with their real filename stem, enforce the 32 MiB size limit, validate `.cube` extension and 1D/3D contents, report detailed errors via `setLastMessage()`, clean up temporary staged copies immediately, and trigger `requestThumbnails()` right after import. Also updated `importLookFile()` to handle `content://` URIs.
  - Updated `CubeLut.cpp` (`parseCube`) to accept lowercase and mixed-case `.cube` keywords (`TITLE`, `LUT_1D_SIZE`, `LUT_3D_SIZE`, `DOMAIN_MIN`, `DOMAIN_MAX`).
  - Changed imported LUT category metadata in `LookImport.cpp` from `"My Looks"` to `"My LUTs"` so imported LUTs always group cleanly under **My LUTs** and persist across projects and sessions (applied identically to live preview and final export via Drift's tiled 1089×33 GPU LUT pipeline).
- **Prominent LUT import & touch management (`src/qml/components/panels/LooksPanel.qml`):**
  - Replaced the tiny unnamed arrow icon inside the search bar with a clearly visible primary **`Import LUT`** button (`Theme.icons.download` + label) beside the search bar.
  - Added automatic thumbnail refresh on `colorState.looksChanged` while the panel is shown.
  - Added a one-tap manage icon button (`ellipsis`) on `userInstalled` LUT cards to open Rename/Remove on tablets (in addition to long-press and right-click).
- **Professional DaVinci Resolve-grade Video Scopes (`src/engine/color/ScopeAnalysis.cpp`, `src/qml/components/panels/ColorPanel.qml`):**
  - Confirmed `GpuCompositor.cpp` reads `scopeImage` directly from the final composited GPU render target (`canvas.texture()`) **after** Color Grade, LUTs, and Finishing effects, and `PlaybackEngine::playbackRenderOptions` requests scope readback on every paused edit and every `100 ms` during playback.
  - Upgraded **Waveform Monitor** with BT.709 luminance density trace, **highlight clipping** (`Y >= 254` in red/amber), and **crushed shadow** (`Y <= 1` in cyan/blue) indicators plus `0/25/50/75/100` graticules.
  - Upgraded **RGB Parade** with independent R/G/B traces, vertical channel dividers, crisp `R`/`G`/`B` top labels, and per-channel highlight clipping flash.
  - Upgraded **Histogram** with RGB additive channels, combined Luminance outline, vertical `25/50/75%` gridlines, and edge **shadow/highlight clipping bars** (bins `0–1` cyan, bins `254–255` red/amber).
  - Upgraded **Vectorscope** with concentric `25/50/75/100%` rings, labeled 75% target boxes (`R`, `Mg`, `B`, `Cy`, `G`, `Yl`), and a warm-highlighted **skin-tone reference line**.
  - Added a **`Playhead is outside this clip`** warning banner with a one-tap **`Jump`** button in `ColorPanel.qml` when the selected clip does not overlap the current playhead (preventing confusion when editing a clip on another track/time such as `Video 2` while paused over `Video 1` at `00:00:00:00`).

## Unreleased — Stage 6: Unified DaVinci Resolve-Style Color Grading Workspace

### Changed
- **Unified full-height right-side Color Inspector panel (`resources/workspaces/color.json`, `src/app/editor/WorkspaceStore.cpp`, `src/qml/components/shell/workspaces/WorkspaceSlot.qml`):**
  - Removed the separate stacked `Looks` over `Color` two-panel layout on the right side of the `Color` workspace. All four tools now live inside **one unified, resizable, full-height right-side tabbed panel** (`0.33` width) next to `Scopes` (`0.23`), `Preview` (`0.44`), and the full-width bottom `Timeline` (`0.38`).
  - Renamed workspace tab labels in `WorkspaceStore.cpp` (`kPanelTypes`) to **`Color Grading`**, **`LUTs / Looks`**, and **`Inspector`**, and dropped the redundant `" · Inspector"` suffix on `Effects` in `WorkspaceSlot.qml` when `Inspector` is a sibling tab — keeping `"color"`, `"looks"`, `"properties.effects"`, and `"properties"` valid for `tests/tst_workspacestore.cpp`.
  - Replaced `WorkspaceSlot.qml`'s chunky pill chip strip with a sleek `30 px` DaVinci Resolve-style **underline top tab bar** with clear active accent highlight and equal-width distribution.
  - Bumped one-time migration flag from `ui/workspaces/migratedColorLayoutV2` to `ui/workspaces/migratedColorLayoutV3` so existing installs immediately pick up the unified layout.
- **Compact single-line color grading sliders (`src/qml/components/color/GradeSlider.qml`):**
  - Added `compact` mode (`24 px` horizontal row with extended `32 px` touch hit mask, `46 px` editable numeric field, gradient track support, bipolar center tick, keyframe diamond indicator, double-tap reset).
- **DaVinci Resolve accordion `ColorPanel.qml` (`src/qml/components/panels/ColorPanel.qml`):**
  - Replaced the tall `AssetsPanelHeader`, `Flow` action bar, and `Basic | Wheels | Curves | HSL | Finishing` chip strip with a **`26 px` compact top bar** (clip name left; Compare/bypass `eye`, `Apply to all…`, and `Reset` menu right).
  - Organized all real Drift color grading controls into compact collapsible `CollapsibleSection` accordions:
    1. **Basic Correction** (expanded by default): inline **Input LUT** selector (`colorState.looks` + compact `Intensity` slider when active), **Color** (`Temperature`, `Tint`, `Saturation`, `Vibrance`), and **Light** (`Exposure`, `Contrast`, `Highlights`, `Shadows`, `Whites`, `Blacks`).
    2. **Color Wheels** (Lift / Gamma / Gain).
    3. **Curves** (RGB Curves with live histogram + Hue Curves).
    4. **HSL Secondary** (8-band HSL swatches + compact Hue/Sat/Lum sliders + Qualifier color selection with Enable/Invert/Show matte).
    5. **Finishing** (Film Grain, Glow, Chromatic Aberration, Vignette, Halation with per-effect enable/disable switches, remove buttons, and compact sliders).
  - Preserved all existing color grading logic, live preview, undo/redo, keyframes, compare/bypass, reset menus, and legacy `panelRequest` tab mapping.
  - **Rule 6 compliance (no fake controls):** Controls absent from Drift's core color model (`Color Boost`, `Shadow Tint`, `Highlight Tint`, `Offset` wheel, standalone `Sharpen`/`Blur` inside Color Grade) are intentionally omitted rather than stubbed (Sharpen/Blur remain available as video effects in the **Effects** tab).
- **Compact `LooksPanel.qml` (`src/qml/components/panels/LooksPanel.qml`):**
  - Removed the redundant `"Looks"` header bar (now labeled by the unified **`LUTs / Looks`** top tab), tightened vertical gaps, and enabled `compact: true` on the LUT `Intensity` slider so the search bar, import button, category chips, LUT browser grid, and intensity slider get maximum room.

## Unreleased — Stage 5: Compact DaVinci Resolve-Style Inspector Density

### Changed
- **Root cause fixed — eliminated stacked 2-line tablet slider rows (`src/qml/components/PropertyKeyframeRow.qml`, `src/qml/components/android/AndroidSliderRow.qml`):**
  - Previously, on tablets (`Theme.touchInput === true`, `Theme.phone === false`), `PropertyKeyframeRow` fell into a bloated 2-line stacked layout (`phoneLayout`) with `48 px` key buttons and `AndroidSliderRow` rendered a separate header line above a `48 px` slider — causing ~90–100 px per parameter and forcing constant scrolling.
  - Updated `PropertyKeyframeRow` to render a crisp single-line horizontal DaVinci Resolve layout on desktop and tablet (`~24 px` visual row height with extended invisible `32 px` touch hit mask): **label left, slider middle, numeric value right, reset and keyframe diamond (`‹ ◆ ›` shown only when animated) aligned right**. Added `compactLabelWidth` override (e.g., `18 px` for `X`/`Y`) and compact dB readout on narrow tablet widths (`< 290 px`).
  - Added `compact` single-line mode to `AndroidSliderRow` (`24 px` visual row height, `32 px` touch hit mask, `20 px` reset button) used by `Pan`, `Speed`, and `Stabilization` smoothing.
- **Compact section headers & Resolve top bar (`src/qml/components/CollapsibleSection.qml`, `src/qml/components/properties/CollapsibleSectionHeader.qml`, `src/qml/PropertiesPanel.qml`):**
  - Added `compact` mode to `CollapsibleSection` and `CollapsibleSectionHeader` (`24 px` header height, `4 px` body spacing, tight `3–5 px` vertical padding) and enabled it on every section across the Resolve tabs (`Video`, `Image`, `Audio`, `Effects`, `File`).
  - Tightened `resolveClipBar` (`26 px`), `resolveTabBar` (`40 px`, primary tabs distributed evenly across panel width down to `44 px` minimum so all visible primary tabs fit cleanly), and `tabColumn` margins/spacing (`8 px` side padding, `2 px` section gap, `4 px` top padding).
- **Compact horizontal Inspector layouts (all existing functionality, keyframes, undo/redo, and reset actions preserved):**
  - `src/qml/components/properties/TransformInspector.qml`: Enabled `compact` / `dense` mode — hid redundant multi-line instructional prose (keeping the `AndroidInfoButton` tooltip), shrunk `Position (px)` and `Scale` headers to `20 px` with `20 px` inline Reset/Link buttons, hid the duplicate inline X-row link button on tablets, switched `Scale`/`Zoom` to the compact `24 px` row (hiding prev/next/clear keyframe buttons until keyframes exist), hid the duplicate `"Opacity & rotation"` header, and placed **Rotate (`0°/90°/180°/-90°`)**, **Flip (`Flip H / Flip V`)**, and **Orient. (`0°/90°/180°/270°`)** labels and chips on single horizontal rows.
  - `src/qml/components/properties/AudioInspector.qml`: Tightened spacing to `4 px`, removed duplicate `Pan` heading/desktop `Centre` button redundancy, switched `Pan` to the single-line compact `AndroidSliderRow`, placed `Mixer ↗` compactly below `Volume`/`Pan`, and tightened `Noise` / `Voice` sections.
  - `src/qml/components/properties/SpeedFadeInspector.qml`: Single-line compact `Speed` slider row, compact `22 px` preset chips (`0.25×`–`4×`), `4 px` spacing, and hidden duplicate heading.
  - `src/qml/components/properties/StabilizeInspector.qml`: Horizontal `Mode` label + combo row (fixing a self-referencing width expression), single-line compact `Smoothing` slider row, and hidden verbose prose (preserved inside `AndroidInfoButton` tooltip).
  - `src/qml/components/properties/ShapeCropSection.qml`: Inline `Shape` label + combo box row with `4 px` spacing.
  - `src/qml/components/properties/BlendingInspector.qml` & `src/qml/components/properties/EffectsInspector.qml`: Tightened outer vertical spacing from `Theme.spacingXl` to `Theme.spacingSm`.

## Unreleased — Stage 4: Manual Single-Scope Selection & Full-Width Color Timeline

### Changed
- **Strict manual single-scope selection (`src/qml/components/panels/ScopesPanel.qml`):**
  - Removed `All` mode completely; the panel now displays **strictly one scope at a time** (`Histogram`, `Waveform`, `RGB Parade`, or `Vectorscope`) and never enables or renders multiple scopes simultaneously.
  - Replaced the wrapping `Flow` selector with a balanced `GridLayout` (`4` columns when wide, `2×2` when compact) using highlighted `ThemedChip` buttons so all four scope labels stay legible on tablets without orphan wrapping (falls back to short labels below `210 px`).
  - Persisted the last selected scope via `LayoutMemory` (`color/scopeMode`, defaulting to `"waveform"`) and automatically normalized any stale/invalid saved value (such as `"all"`) back to `"waveform"`.
  - Kept the single scope tile compact and top-aligned under the selector with aspect-preserving dimensions (`1.8:1` Histogram, `1.55:1` Waveform/RGB Parade, `1:1` circular Vectorscope) so it never stretches vertically. Preserved `0..100` scale labels on Waveform and RGB Parade, `scopes.acquire()`/`release()`, and empty-state prompt.
- **Instant paused switching between Waveform and RGB Parade (`src/app/color/ScopesController.cpp`):**
  - Published dedicated `image://color/scope/waveform` (luma) and `image://color/scope/parade` (RGB parade) textures on every analyzed frame alongside `scope/histogram` and `scope/vectorscope` so switching between all four scopes updates immediately even while paused. Kept existing `ScopesController::parade` property and calculation engines intact (Curves background histogram in `ColorPanel.qml` continues working).
- **Full-width bottom Timeline in Color workspace (`resources/workspaces/color.json`, `src/app/editor/WorkspaceStore.cpp`):**
  - Changed the `color` workspace root to a vertical split (`[0.62, 0.38]`): top row holds `scopes` (`0.23`), `preview` (`0.46`), and stacked `looks` (`0.42`) + `color` / `properties.effects` (`0.58`) (`0.31`); bottom row extends `timeline` across **100% of the window width** left-to-right.
  - Bumped the one-time Color migration flag in `WorkspaceStore::migrateColorLayout()` from `ui/workspaces/migratedColorLayout` to `ui/workspaces/migratedColorLayoutV2` so existing installs drop any stale Stage 2 cached override and pick up the new layout automatically.

## Unreleased — Stage 3: DaVinci Resolve-Style Top-Right Inspector Panel

### Added / Changed
- **Top-right Inspector ON/OFF toggle:**
  - `src/app/editor/PreferencesController.h`, `src/app/editor/PreferencesController.cpp`: Added `Q_PROPERTY(bool inspectorVisible READ inspectorVisible WRITE setInspectorVisible NOTIFY inspectorVisibleChanged FINAL)` (defaults to `true`, persisted under `QSettings` key `ui/inspectorVisible`).
  - `src/qml/EditorHeader.qml`: Added an **Inspector** toggle button (`Theme.icons.sliders`) in the upper-right toolbar group before Export.
  - `src/qml/components/shell/workspaces/WorkspaceHost.qml`, `src/qml/components/shell/workspaces/WorkspaceCell.qml`: Marked leaf cells hosting the full `properties` panel (`holdsInspector`) and hid them when `inspectorVisible` is `false`, letting `Preview` automatically expand horizontally while preserving the bottom `Timeline` and leaving locked Color workspace tabs untouched.
- **DaVinci Resolve-style Inspector layout (`src/qml/PropertiesPanel.qml`):**
  - Added `resolveMode` (`!sheetMode && !locked`) while preserving phone `sheetMode` and Color workspace `lockedTab` unchanged.
  - Replaced the vertical left unlabelled rail with a top **clip name bar** and horizontally scrollable **icon-over-label tab bar** featuring accent underline indicators for the 6 context-aware tabs: **Video**, **Audio**, **Effects**, **Transition**, **Image**, **File**, plus any specialized Drift clip tabs (`Text`, `Shape`, `Motion`, `3D Model`, `PDF`, `3D scene`, `Generator`, `Subtitles`, `Captions`, `Camera`, `Light`, `Environment`, `Animation`).
  - Grouped existing real inspectors into expandable `CollapsibleSection` blocks (preserving real-time preview, keyframes, undo/redo, project save, and reset buttons):
    - **Video:** `TransformInspector`, `BlendingInspector` (Composite), `SpeedFadeInspector` (Speed), `StabilizeInspector` (Stabilization).
    - **Audio:** `AudioInspector` (Volume, Pan, Fade, Track, Noise Removal, Voice Isolation, Auto Subtitles), `AudioEffectsInspector` (Audio FX / EQ).
    - **Effects:** `EffectsInspector` (applied stack, params, enable/disable, reset, remove, reorder, presets), `MasksInspector`.
    - **Transition:** `TransitionInspector`.
    - **Image:** `TransformInspector`, `BlendingInspector`.
    - **File:** Real `AssetView` metadata (`name`, `width × height`, `fps`, `sampleRate`, `duration`, `path`) + `GeneralInspector` (name, label, type, crop, duration, trim, loop).
  - Guarded overlapping single-tab loaders with `!root.showingResolveTab` so no inspector instantiates twice.
  - Mapped legacy `ShellBridge.panelRequest` tab IDs cleanly onto the corresponding Resolve tabs.
- **Rule 6 compliance (honest omissions — no fake controls):** Features not backed by Drift's core engine (`Dynamic Zoom`, `Lens Correction` on regular clips, `Retime Process / Optical Flow`, `Super Scale`, standalone `Pitch` slider separate from speed `preservePitch`, container `codec`/`fileSize` fields absent from `AssetView`) are intentionally omitted rather than stubbed.

## Unreleased — Stage 2: Timeline Toolbar, Preview Overlay Toggle & Color Workspace Layout

### Added / Changed
- **Timeline toolbar — Delete, Undo & Redo visibility and gating:**
  - `src/qml/components/timeline/TimelineToolbarActions.qml`: Reordered `defaultToolbarItems` so `"delete"`, `"undo"`, and `"redo"` sit immediately after `"select", "cut"` (preventing `"delete"` from clipping off the right edge of `leftControls` on tablet widths).
  - `src/qml/components/timeline/TimelineToolbar.qml`: Added `case "delete": return EditorState.selectionCount > 0 || EditorState.selectedClip >= 0` inside `actionEnabled(id)` so Delete is properly disabled when no clip is selected (while Undo/Redo remain wired to `EditorState.undoAvailable` / `EditorState.redoAvailable`).
- **Preview panel transform overlay ON/OFF toggle:**
  - `src/ui/preview/PreviewController.h`, `src/ui/preview/PreviewController.cpp`: Added `Q_PROPERTY(bool transformOverlayVisible READ transformOverlayVisible WRITE setTransformOverlayVisible NOTIFY transformOverlayVisibleChanged FINAL)` (defaults to `true`, persisted under `QSettings` key `preview/transformOverlayVisible`).
  - `src/qml/components/preview/PreviewToolHost.qml`: Gated the `transform` tool loader with `EditorState.preview.transformOverlayVisible`, hiding the selection box, corner/edge handles, rotation/pivot handles, and floating touch chip bar when OFF without affecting video preview rendering or playback.
  - `src/qml/PreviewPanel.qml`: Gated `DepthEffectOverlay` visibility with `EditorState.preview.transformOverlayVisible`.
  - `src/qml/components/preview/PreviewTransportBar.qml`: Added a compact `IconButton` toggle (`Theme.icons.eye` / `Theme.icons.eyeOff`) next to the fullscreen button.
- **Color workspace panel layout rearrangement:**
  - `resources/workspaces/color.json`: Moved `scopes` (Waveform, Histogram, Parade, Vectorscope, All) to the full-height **left** column (`0.24`), kept `preview` center-top (`0.58`), combined `looks` (top `0.42`) and `color` / `properties.effects` (bottom `0.58`) into a vertically stacked, resizable **right** column (`0.42`), and kept `timeline` in the **bottom-right** (`0.38`).
  - `src/app/editor/WorkspaceStore.h`, `src/app/editor/WorkspaceStore.cpp`: Added one-time `migrateColorLayout()` (`ui/workspaces/migratedColorLayout`) so existing installs drop any stale saved `"color"` workspace override and pick up the new layout automatically.

## Unreleased — Xiaomi Pad 8 (Android 17) Tablet Touch & Stylus Upgrades

### Changed
- **Desktop tablet timeline touch mode:**
  - Enabled `touchMode: Theme.touchInput` on `TimelineViewState`, `TrackHeaderColumn`, and `TimelineTrackArea` in `src/qml/TimelinePanel.qml` (previously hardcoded `false`), giving tablets without a mouse touch-sized trim handles, wider edge hotspots, edge gesture arbitration (trim vs. scroll), and safer track-header button spacing (`12 px` vs `8 px`).
- **Timeline Slip tool & stylus handling in C++:**
  - Updated `src/ui/timeline/TimelineTrackItem.cpp` (`mousePressEvent`) to detect `QInputDevice::DeviceType::Stylus` / `Airbrush` explicitly so stylus presses are not misclassified as synthesized touch events when `touchMode` is off, and removed the `!touch` block that disabled the Slip tool on tablets.
- **Cut transition button reachable on pure touch:**
  - Updated `src/qml/components/timeline/TimelineCutButton.qml` to reveal the `"+"` transition button on touch when either neighbouring clip is selected (using reactive `EditorState.selectionRevision` + `EditorState.selectionContains`), instead of requiring mouse/pen hover.
- **Long-press context menus for right-click-only controls:**
  - `src/qml/components/timeline/TimelineRegionBar.qml`: Added `pressAndHoldInterval: 450` and `onPressAndHold` (with `leftPress` guard on `onReleased` to prevent duplicate `endPlayheadSeek()`) so touch users can open the region menu ("Loop playback in region", "Clear region") without a right-click.
  - `src/qml/components/timeline/TimelineBakeStrip.qml`: Expanded invisible touch hit margins (`topMargin: Theme.touchUi ? -12 : -2`, `bottomMargin: Theme.touchUi ? -4 : 0`) and added a `TouchScreen` `TapHandler` inside `segMouse` to open `bakeMenu` on long-press.
  - `src/qml/components/panels/sourcelab/SourceLabRangeRow.qml`: Added a `TouchScreen` `TapHandler` calling `contextRequested()` on long-press.
- **Android stylus (Xiaomi Focus Pen) precision parity:**
  - Added `PointHandler` (`acceptedDevices: PointerDevice.Stylus | PointerDevice.Airbrush`, matching the existing `MaskBrushOverlay.qml` convention) so Android synthesized stylus events keep pointer precision instead of falling back to finger touch offsets/hits in:
    - `src/qml/components/manip/PathEditor.qml`
    - `src/qml/components/preview/masking/TrackerOverlay.qml`
    - `src/qml/components/manip/CurveGraphView.qml`

### Reviewed (no changes required)
- **Android 17 & tablet layout readiness:**
  - `PreferencesController::resolveInterfaceShell` (`src/app/editor/PreferencesController.cpp`) already selects the full desktop shell on tablets with smallest logical side ≥ 600 dp.
  - `android/AndroidManifest.xml` already declares `android:screenOrientation="unspecified"`, `configChanges` covering orientation/size/density/layout, `android:enableOnBackInvokedCallback="false"` (required by Drift's QML back-stack handler), `glEsVersion="0x00030000"`, SAF-only storage access, and `ExportService` foreground service.
  - `src/qml/Main.qml` already applies `window.contentItem.SafeArea.margins` (`_safeMargin`) to `editorScope` and the `StartScreen` loader for display cutouts and HyperOS gesture bars.
  - `CMakeLists.txt` currently targets `minSdk 28` / `targetSdk 36` (Android 16), matching installed SDK platform 36 / build-tools `36.0.0` and Qt `6.11.1`; left at API 36 because API 37 SDK platform is not installed in this environment.
  - `android/res/values/themes.xml` and `android/res/values-v31/themes.xml` retain `statusBarColor` / `navigationBarColor` for API 28–34 compatibility (ignored by Android 15+ edge-to-edge).

### Modified Files (cumulative across Stages 1–7)
- `src/qml/TimelinePanel.qml`
- `src/ui/timeline/TimelineTrackItem.cpp`
- `src/qml/components/timeline/TimelineCutButton.qml`
- `src/qml/components/timeline/TimelineRegionBar.qml`
- `src/qml/components/timeline/TimelineBakeStrip.qml`
- `src/qml/components/panels/sourcelab/SourceLabRangeRow.qml`
- `src/qml/components/manip/PathEditor.qml`
- `src/qml/components/preview/masking/TrackerOverlay.qml`
- `src/qml/components/manip/CurveGraphView.qml`
- `src/qml/components/timeline/TimelineToolbarActions.qml`
- `src/qml/components/timeline/TimelineToolbar.qml`
- `src/ui/preview/PreviewController.h`, `src/ui/preview/PreviewController.cpp`
- `src/qml/components/preview/PreviewToolHost.qml`
- `src/qml/PreviewPanel.qml`
- `src/qml/components/preview/PreviewTransportBar.qml`
- `resources/workspaces/color.json`
- `src/app/editor/WorkspaceStore.h`, `src/app/editor/WorkspaceStore.cpp`
- `src/app/editor/PreferencesController.h`, `src/app/editor/PreferencesController.cpp`
- `src/qml/EditorHeader.qml`
- `src/qml/components/shell/workspaces/WorkspaceHost.qml`, `src/qml/components/shell/workspaces/WorkspaceCell.qml`
- `src/qml/components/shell/workspaces/WorkspaceSlot.qml`
- `src/qml/PropertiesPanel.qml`
- `src/qml/components/panels/ScopesPanel.qml`
- `src/app/color/ScopesController.cpp`
- `src/qml/components/PropertyKeyframeRow.qml`
- `src/qml/components/android/AndroidSliderRow.qml`
- `src/qml/components/CollapsibleSection.qml`
- `src/qml/components/properties/CollapsibleSectionHeader.qml`
- `src/qml/components/properties/TransformInspector.qml`
- `src/qml/components/properties/AudioInspector.qml`
- `src/qml/components/properties/SpeedFadeInspector.qml`
- `src/qml/components/properties/StabilizeInspector.qml`
- `src/qml/components/properties/ShapeCropSection.qml`
- `src/qml/components/properties/BlendingInspector.qml`
- `src/qml/components/properties/EffectsInspector.qml`
- `src/qml/components/color/GradeSlider.qml`
- `src/qml/components/panels/ColorPanel.qml`
- `src/qml/components/panels/LooksPanel.qml`
- `src/app/color/ColorController.cpp`
- `src/engine/color/CubeLut.cpp`
- `src/engine/packages/looks/LookImport.cpp`
- `src/engine/color/ScopeAnalysis.cpp`
- `android/src/org/cutwire/drift/DriftActivity.java`
- `android/res/values/themes.xml`
- `android/res/values-v31/themes.xml`
- `src/app/editor/PreferencesController.h`
- `src/app/editor/PreferencesController.cpp`
- `src/qml/Main.qml`
- `src/qml/EditorHeader.qml`
- `src/engine/encode/export/Exporter.h`
- `src/engine/encode/export/Exporter.cpp`
- `src/app/editor/ExportGadgets.h`
- `src/app/editor/AppController.h`
- `src/app/editor/appcontroller/AppControllerProject.cpp`
- `src/qml/components/dialogs/ExportDialog.qml`
- `src/qml/components/dialogs/ExportProgressDialog.qml`
- `DRIFT_STUDIO_CHANGELOG.md` (new)

## Stage 8 — Android Fullscreen / Immersive Mode & Complete Professional Export System
- **Android Sticky Immersive Fullscreen Mode:**
  - Updated `DriftActivity.java` to use `androidx.core.view.WindowCompat` and `WindowInsetsControllerCompat` (`androidx.core:core:1.17.0` already bundled) with `BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE` and `LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES` (plus legacy `SYSTEM_UI_FLAG_IMMERSIVE_STICKY` fallback).
  - Status bar and navigation bar hide immediately on launch, restore on focus/resume, and temporarily reveal when swiping from the edge without blocking system gestures.
  - Updated `android/res/values/themes.xml` and `values-v31/themes.xml` for transparent bar backgrounds and `shortEdges` cutout mode.
  - Added persisted `PreferencesController.immersiveFullscreen` (`QSettings("ui/immersiveFullscreen")`, default `true`) bridged via JNI to `DriftActivity.setImmersiveMode(boolean)`.
  - Updated `Main.qml` `_safeMargin()` to eliminate the top/bottom safe-area gap while `immersiveFullscreen` is active on Android.
  - Added a manual **Fullscreen** ON/OFF toggle button to `EditorHeader.qml` on Android, and tightened header spacing / `searchField.Layout.minimumWidth` so **Inspector**, **Fullscreen**, and **Export** buttons stay visible on tablet widths without clipping.
- **Complete Professional Export Engine (`Exporter.h/.cpp`, `ExportGadgets.h`, `AppController`):**
  - Registered real Android FFmpeg encoders that were already compiled into `libavcodec.a`: `av1_mediacodec`, `vp9_mediacodec`, `wav` (`pcm_s16le`), and `wav24` (`pcm_s24le`), and exposed `bitDepth` on `ExportVideoCodec`.
  - Enabled explicit `h264_10` (`AV_PROFILE_H264_HIGH_10` / `high10`) using the bundled dual-depth `libx264.a` (`x264_10_encoder_open`).
  - Added `targetWidth` / `targetHeight` custom resolution support (`resolveOutputSize()`), expanded `scalePresets()` to include `2K (1440p)` and `4K UHD (2160p)`, added `containerOverride` (`Auto`, `MP4`, `MOV`, `MKV`, `WebM`), real `CBR` / `VBR` / `CRF` rate control (including `nal-hrd=cbr:force-cfr=1` for x264 and `bitrate_mode` for MediaCodec), `includeAudio` mute-video export, `audioSampleRate` (`Project default`, `44.1 kHz`, `48 kHz`, `96 kHz`), and `audioChannels` (`Stereo` / `Mono` downmix + `AV_SAMPLE_FMT_S32` 24-bit WAV packing).
  - Implemented a **real SDR → HDR10 / HLG conversion pipeline** (`convertRgbaToHdrFrame`): linearizes BT.709/sRGB, applies shadow lift and smooth highlight headroom expansion from `hdrDiffuseWhiteNits` (ITU-R BT.2408 default `203` nits) toward `hdrPeakNits` (`200–4000`), transforms via the exact **ITU-R BT.709 → BT.2020** linear matrix, encodes **SMPTE ST 2084 PQ** (HDR10) or **ARIB STD-B67 HLG** into limited-range BT.2020 NCL (`YUV420P10LE` / `YUV422P10LE` / 8-bit fallback), forces the CPU path so GPU SDR BT.709 shaders cannot bypass conversion, and attaches `AVMasteringDisplayMetadata` + `AVContentLightMetadata` side data.
  - Added `Exporter::checkCompatibility()` (real warnings/errors for missing codecs, container mismatches, >4K tablet warning, 8-bit HDR warning, and honest SDR-source highlight detail notice) and `Exporter::previewSdrToHdr()` (cached playhead frame tone-mapping simulation for live SDR vs HDR preview).
  - Added thread-safe **Pause / Resume / Cancel** (`m_exportPaused` + `QWaitCondition` inside `report()` waking immediately on resume or cancel) and `lastExportSummary` (file name, path/URI, resolution, FPS, codec, color mode, duration, and file size).
- **Compact DaVinci Resolve-Style Tabbed Export UI (`ExportDialog.qml`, `ExportProgressDialog.qml`):**
  - Redesigned `ExportDialog.qml` into 5 compact tabs (`Presets | Video | Color / HDR | Audio | Output`) with editable presets (`YouTube`, `YouTube Shorts`, `Instagram Reels`, `TikTok`, `Facebook`, `Professional Master`, `HDR10 Master`, `Custom`), quality tier chips, real rate-control switches, HDR conversion sliders + live `SDR | HDR Sim` preview, Selected Clip export range, custom filename, and real-time compatibility warnings/errors footer.
  - Upgraded `ExportProgressDialog.qml` with a **Pause / Resume** button and a post-export summary card showing file location and encoded video details.
- **Honest limitations documented (no fake controls):** `libmp3lame` (MP3 encoder) and software `libx265` / `libsvtav1` / `libvpx-vp9` are not compiled into this Android FFmpeg build (disabled/marked honestly in the UI); multi-file PNG/JPEG image sequence export requires a desktop folder picker (`FileDialogs::supportsDirectoryPicker()` returns `false` on Android).

### Verification Status
- **JSON & Qt `6.11.1` `qmllint` syntax checks:**
  - `resources/workspaces/color.json` validated cleanly with `jq empty`.
  - All modified QML files passed `qmllint 6.11.1` with zero syntax errors (including `Main.qml`, `EditorHeader.qml`, `ExportDialog.qml`, and `ExportProgressDialog.qml` in Stage 8).
- **Android `arm64-v8a` native dependencies & Skia:** Built cleanly via `third_party/build-android.sh arm64-v8a` (`FFmpeg n9.1`, `x264` 8/10-bit, `dav1d 1.5.4`, `vid.stab v1.1.1`, `zstd v1.5.7`, `OpenSSL 3.6.3`, `SoundTouch 2.4.1`) and `third_party/build-skia.sh android-arm64-v8a` (`108M`).
- **Android `arm64-v8a` compilation & QML cachegen (Stage 8):** `libdriftengine.a`, `libdriftapp.a`, and `libdrift_arm64-v8a.so` compiled and linked with zero errors under Qt `6.11.1` / NDK `27.2.12479018` (`[1015/1015] Linking CXX shared module libdrift_arm64-v8a.so`).
- **APK packaging & signing:** Gradle `assembleRelease` succeeded in 52s (using GCS Maven Central mirror with self-cleaning init script). Zipaligned and debug-signed with the existing debug keystore (updates cleanly over prior `Drift Debug` installs). Verified with `apksigner verify` and `aapt2 dump badging`:
  - Output: `build/android-arm64-v8a/drift-studio-arm64-v8a-debug.apk`
  - Package: `org.cutwire.drift.debug` (`versionCode=10000`, `versionName=1.0.0`, `targetSdkVersion=36`, `native-code=arm64-v8a`)
  - Cert SHA-256: `3e0440e1c76b3c5e0c8b7557eab65375266fa0c56bbcfd92c53639af1896f792`
- **Not yet tested on device:** Fullscreen immersive mode, edge swipe bar reveal, manual Fullscreen toggle, tablet header Export visibility, tabbed Export dialog, CBR/VBR/CRF & custom resolutions, Pause/Resume, and real 10-bit SDR→HDR10/HLG export playback still require physical testing on the Xiaomi Pad 8 (Android 17).
- **Note (build warnings):** `DriftActivity.java` shows expected deprecation warnings on the legacy API 28–29 fallback branch (`setSystemUiVisibility`), alongside pre-existing warnings in unmodified `MidiBridge.java:48` and `Haptics.java:271`. Left untouched to preserve API 28 compatibility and minimal diff scope.

## Stage 16 — Track-Based Independent Adjustment Layers (CapCut-Style Golden Rows)

### Summary
Implemented per-video-track independent adjustment layers bound strictly by `parentTrackId` (not visual position or global canvas compositing), rendered as compact golden-yellow CapCut-style rows directly above their assigned video track:
- **Track data model & serialization (`Track.h`, `ProjectJson.h`, `TimelineViews.h`, `AppController.cpp`):**
  - Added `bool showAsRow = false;` to `drift::Track` (persisted via Glaze JSON, skipped when `false` for backward compatibility) and exposed it on `TrackView`.
- **Track-scoped layout & creation (`TimelineOps.cpp`, `AppController.h`, `AppControllerAdjustments.cpp`, `AppControllerTracks.cpp`):**
  - Updated `normalizeAdjustmentLanes()` so `showAsRow == true` adjustment lanes stay ordered directly **above** their parent video track (while hidden per-clip nested lanes stay directly below).
  - Updated `ensureAdjustmentLane()` to never reuse `showAsRow` golden rows for hidden per-clip nested effects/masks.
  - Updated `visibleAdjustmentLanes()` to exclude `showAsRow` lanes (preventing duplicate nested strips or added height inside parent video rows) and updated `trackRowHeight()` so `showAsRow` rows get their own compact height.
  - Implemented `AppController::addTrackAdjustmentLayer(int videoTrackIndex = -1)`: resolves the target video track (or falls back to the selected clip's parent video track, then Main Video Track V1), reuses an existing non-overlapping `showAsRow` row for that track or inserts a new `Adj - <Track Name>` golden row directly above it, creates an unlinked `VideoEffects` adjustment clip named `Adjustment - <Track Name>` (applying to all overlapping clips on `parentTrackId` and **zero** clips on any other track), supports multiple adjustment layers per track, trimming, moving, duplicating, deleting (auto-removing emptied rows cleanly with atomic Undo/Redo), enable/disable, and keyframes.
- **Compositor & Color Grading parity (reused native engine):**
  - Reuses `FrameCompositor::laneAdjustmentEffects()` (`drift::adjustmentLaneIndexes(project, trackIndex)`), applying adjustments strictly to clips of `parentTrackId` *before* compositing with other tracks — identical across Preview, Scopes, and Export.
  - Selecting a golden adjustment layer opens the right-side Color Grading / Inspector panel directly with all existing grading controls (Basic Correction, Color Space Transform, Color Wheels, Curves, HSL Secondary, LUTs, Finishing, and Keyframes).
- **Golden UI & actions (`TimelineTrackItem.cpp`, `TimelinePanel.qml`, `AndroidTimeline.qml`, `TrackHeaderColumn.qml`, `TrackHeaderRow.qml`, `TrackHeaderTypeStrip.qml`, `TrackHeaderContextMenu.qml`, `TimelineToolbar.qml`, `TimelineDropRouter.qml`):**
  - Rendered `videoEffects` adjustment bars in warm golden yellow (`#D4A22A` fill, `#F5CE5E` outline via `appendOutline`, `#181308` high-contrast label text) with a golden `#E8B93C` left-edge track header strip.
  - Added **Add Adjustment Layer** to every video track header context menu (`TrackHeaderContextMenu.qml`) calling `EditorState.addTrackAdjustmentLayer(header.index)`.
  - Routed the timeline toolbar `adjustmentLayer` action (`TimelineToolbar.qml`) to `EditorState.addTrackAdjustmentLayer(EditorState.selectedTrack)` so it creates a track-scoped adjustment layer instead of a global one.
  - Updated `trackOccupiesARow()` and `TimelineDropRouter.qml` across desktop and Android timeline panels to keep headers, rows, and drag/drop geometry aligned for `showAsRow` rows.

## Stage 17 — Fix Missing Timeline Video Clip Long-Press Context Menu

### Root Cause
In `src/ui/timeline/TimelineTrackItem.cpp`, the `m_longPress` timeout lambda only armed drag-lift (`m_drag.armed = true`) on touch and returned early on non-touch pointers — it **never emitted `contextMenuRequested(m_drag.clipIndex)`**. Additionally, `TimelineTrackArea.qml::openContextMenu()` did not retry if the `TimelineClipItem` overlay delegate was still materializing after `selectClip()`, and `TimelineClipItem.qml::popupContextMenu()` skipped anchoring at `dragPointer` when `touchMode` was `true`.

### Changes
- **`src/ui/timeline/TimelineTrackItem.cpp`:**
  - Updated `m_longPress` timeout lambda to emit `contextMenuRequested(m_drag.clipIndex)` after selecting the clip, synchronously calling `updateActiveSet()`, storing `m_drag.pointer` at the press point, setting `m_drag.menuOpened = true`, holding grab until release (so release never cancels/closes/re-triggers tap), and firing subtle `pickUp` haptics.
  - Set long-press threshold to **500 ms** on touch (`600 ms` on pointer hold). Right-click continues opening instantaneously.
  - Updated `mouseMoveEvent` so sub-slop finger jitter does not prematurely abort a hold, movement past `startDragDistance()` immediately cancels the long-press timer, horizontal drag on an already-selected touch clip smoothly triggers `beginMove()`, and vertical/unselected drags ignore cleanly so timeline `Flickable` scrolling still works.
  - Removed the unintended context-menu trigger on second short tap of an already-selected touch clip so short taps strictly manage selection.
- **`src/qml/components/timeline/TimelineTrackArea.qml`:**
  - Added a single `Qt.callLater` retry in `openContextMenu(clipIndex, retried)` so the floating menu never silently drops if the overlay `Repeater` delegate is still materializing after selection.
- **`src/qml/components/timeline/TimelineClipItem.qml`:**
  - Removed `&& !touchMode` in `popupContextMenu(menu)` so touch-triggered menus always anchor right next to the press point in both tablet (`Main.qml`) and phone (`AndroidTimeline.qml`) shells while clamping inside window bounds via `ThemedContextMenu`.
- **`src/qml/components/timeline/TimelineClipContextMenu.qml`:**
  - Renamed `"Separate audio (linked)"` to **`Detach audio`** so all 12 requested actions (`Cut`, `Copy`, `Paste`, `Duplicate`, `Delete`, `Split clip`, `Extract audio`, `Rename clip…`, `Properties`, `Speed and reverse…`, `Volume…`, `Detach audio`) are clearly labeled and connected to the real editing engine (`AppController::extractAudioFromClip` extracts independent audio directly below its video track with exact sync, zero re-encoding, and waveform generation).
- **Screenshot root-cause fix (`BEFORE` → `AFTER` unintended segment at `00:00:00`):**
  - On the prior APK, `m_longPress` set `m_drag.armed = true`, which caused `TimelineTrackItem::rebuild()` to **double-draw** the held clip (skipping it only when `m_drag.moving`, not `m_drag.armed`), AND `appendClip(..., lifted=true)` scaled `rect.width()` by **1.03× from `rect.center()`**. On a 5:12 documentary clip, that 1.5% grow shoved the rendered copy **~4.7 seconds to the left** — past `00:00:00` and behind the yellow left trim handle (`||`), creating the illusion of a new clip segment at the start of the timeline.
  - Fixed by skipping `(m_drag.moving || m_drag.armed)` in the base pass and replacing the horizontal `1.03×` scaling in `appendClip` with a vertical-only 1 px lift (`rect.adjust(0.0, -1.0, 0.0, 1.0)`) so clip start/end edges and trim handles stay pixel-exact at all clip durations.

## Stage 18 — Fix Color Space Transform (CST) Mobile GPU NaN Safety, Switch Sync, and Camera Presets

### Root Causes Identified
1. **Timeline track targeting mismatch in screenshot (`photo-20261231-222026-fzpp9o.jpg`):**
   - At playhead `00:00:01.24`, `Video 1` was empty (its clip starts at `~00:00:02.5`), so the visible Preview frame came from `Video 2` below. `Adj - Video 1` is bound strictly to `Video 1` (`parentTrackId`), so it intentionally did not grade `Video 2`. (The screenshot was also taken on the pre-Stage-16 APK before `normalizeAdjustmentLanes()` moved `Adj - Video 1` directly above `Video 1`.)
2. **UI switch desync in `ColorPanel.qml` (`Off` beside a yellow/ON switch):**
   - `QtQuick.Controls.Basic.Switch` imperatively overwrote `cstEnableSwitch.checked` on tap, breaking the declarative `checked: cstSection.cstOn` binding. This allowed the switch to show yellow/ON while `cstSection.cstOn` stayed `false` (`Off` text, disabled `Bypass` button, dimmed rows).
3. **Mobile OpenGL ES 3.00 `pow(0.0, y)` undefined/NaN risk (`effects/color_grade/main.frag`):**
   - GLSL ES 3.00 §8.2 treats `pow(0.0, y)` as undefined on some mobile drivers (e.g. Adreno/Mali). Replaced all CST `pow(max(x, 0.0), p)` calls with NaN-safe `cstPow(float x, float p)`.

### Changes
- **`effects/color_grade/main.frag` & `effects/color_grade/effect.json`:**
  - Added NaN-safe `cstPow()` across all CST decode/encode/extended-sRGB transfer functions.
  - Added exact CIE D65 primaries matrices for **Sony S-Gamut (`11`)** and **Panasonic V-Gamut (`12`)** (verified white point `[0.950456, 1.0, 1.089058]`), and official log decode curves for **Sony S-Log2 (`14`)**, **Canon Log (`15`)**, and **Panasonic V-Log (`16`)**.
  - Updated `effect.json` parameter bounds (`cstInputSpace` max `12`, `cstInputGamma` max `16`).
- **`src/app/color/ColorController.cpp` & `src/qml/components/panels/ColorPanel.qml`:**
  - Added all requested camera-specific presets: **DJI D-Log**, **DJI D-Log M**, **DJI D-Gamut**, **Sony S-Log2**, **Sony S-Log3**, **Canon C-Log**, **Canon C-Log2**, **Canon C-Log3**, **Panasonic V-Log**, **ARRI LogC**, **Blackmagic Film**, **HDR PQ Output**, and **HDR HLG Output**.
  - Replaced `checked:` binding on `cstEnableSwitch` and `cstBypassBtn` with `Binding { restoreMode: Binding.RestoreNone }` so the switch, `Active`/`Bypassed`/`Off` status text, `Bypass` button, and row opacity stay strictly locked to the real engine state.
  - Auto-cleared `cstBypass = 0` whenever enabling CST or changing any CST dropdown, and dimmed CST rows when bypassed.

## Stage 19 — Replace App Logo & Android Adaptive Icons

### Changes
- Extracted the new metallic silver shutter-'S' emblem cleanly from the user-supplied logo (`photo-20270101-065921-jws0c0.jpg`) with supersampled antialiased circular masking (removing the outer dark noise frame).
- Replaced **`resources/drift.png`** (`512x512` RGBA rounded dark slate square) used by the startup splash screen, About dialog, and app window icon.
- Replaced all Android legacy and round launcher mipmaps (**`android/res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png`** and **`ic_launcher_round.png`** at `48/72/96/144/192` px).
- Replaced Android 26+ adaptive foreground and Android 13–17 themed monochrome layers with **`android/res/drawable-nodpi/ic_launcher_foreground.png`** and **`ic_launcher_monochrome.png`** (`432x432`, emblem scaled to 60% inside the 66% safe zone) and updated **`android/res/drawable/ic_launcher_background.xml`** to solid `#101318`.
- Removed the superseded yellow vector `ic_launcher_foreground.xml` and `ic_launcher_monochrome.xml`.

## Stage 20 — Rebrand App & GitHub Repository to PAD Studio

### Changes
- Renamed user-facing branding to **PAD Studio**:
  - `CMakeLists.txt`: `DRIFT_ANDROID_APP_NAME` default changed to `"PAD Studio"`.
  - `src/app/StartupSplash.cpp`: splash title changed to `"PAD Studio"`.
  - `src/qml/Main.qml`: window title changed to `"PAD Studio"`.
  - `src/qml/components/dialogs/AboutDialog.qml`: title/header changed to `"About PAD Studio"` / `"PAD Studio"` with GPLv3 attribution to CutWire Studios' Drift.
  - `README.md`: updated headings, badges, links, and repo references to **`sansudam/PAD-Studio`**.
- Preserved internal `QCoreApplication::setApplicationName("CutWire Drift")` and `org.cutwire.drift.debug` package ID so existing projects, imported `.cube` LUTs, settings, and upgrades remain intact on Xiaomi Pad 8.
- Renamed GitHub repository from `sansudam/Drift-Studio` to **`sansudam/PAD-Studio`**.

## Stage 21 — Replace PAD Studio Logo with Neon Clapperboard Icon

### Changes
- Replaced **`resources/drift.png`** and **`Drift_icon.png`** (`512x512` rounded squircle RGBA) with the new amber/blue neon glowing clapperboard emblem (`photo-20270101-080703-vd50nh.png`).
- Regenerated all Android legacy (`ic_launcher.png`) and round (`ic_launcher_round.png`) mipmaps across `mdpi`–`xxxhdpi` (`48–192 px`).
- Updated Android adaptive foreground **`android/res/drawable-nodpi/ic_launcher_foreground.png`** (`432x432`, inset at 66% with soft edge blend), themed monochrome **`ic_launcher_monochrome.png`**, and **`android/res/drawable/ic_launcher_background.xml`** (`#02060E`).
- Updated `README.md` logo description and pushed to `sansudam/PAD-Studio`.
