<p align="center">
  <img src="resources/drift.png" alt="Drift Studio logo" width="128" height="128">
</p>

<h1 align="center">Drift Studio</h1>

<p align="center">
  <strong>Customized Android tablet video editor built for Xiaomi Pad 8 (Android 17)</strong>
</p>

<p align="center">
  <a href="https://github.com/sansudam/Drift-Studio/releases"><img src="https://img.shields.io/badge/release-v1.0.0--drift--studio-F5B942?style=flat&labelColor=101318" alt="Release v1.0.0-drift-studio" height="24"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-22D3EE?style=flat&labelColor=101318" alt="License: GPL-3.0" height="24"></a>
  <img src="https://img.shields.io/badge/platform-Android%20arm64--v8a%20(Tablet)-34D399?style=flat&labelColor=101318" alt="Platform: Android arm64-v8a" height="24">
</p>

---

## Download

- **Latest Release:** [Releases — `sansudam/Drift-Studio`](https://github.com/sansudam/Drift-Studio/releases)
- **Package:** `org.cutwire.drift.debug` (`arm64-v8a`, `versionName 1.0.0`, `minSdk 28`, `targetSdk 36`)
- **Latest APK:** `drift-studio-arm64-v8a-debug.apk` (`98 MB`, SHA-256: `50f074cbed5c4e3f9357be029ab02fad0090c39e052932a67311524ca00a18a8`)
- **Source Code:** Click **`<> Code`** → **`Download ZIP`** or clone with `git clone https://github.com/sansudam/Drift-Studio.git`

---

## What We Built (Stages 1–19)

Drift Studio is a heavily customized build for **Xiaomi Pad 8 (Android 17)**, focused on documentary editing, professional color grading, and smooth tablet touch workflows.

### Brand & Tablet Workspace
- **New Drift Studio Logo & Adaptive Icons:** Metallic shutter-`S` emblem applied across the in-app splash screen, About dialog, window icon (`resources/drift.png`), Android legacy/round mipmaps, adaptive foreground/background (`#101318`), and Android 13–17 themed monochrome icon.
- **Immersive Fullscreen Mode:** Hides status/navigation bars on launch with edge-swipe reveal, cutout-safe margins, and a manual Fullscreen ON/OFF header toggle.
- **Touch & Tablet Optimization:** Enlarged video preview viewport with compact single-row transport bar, neon/dark-gray separated toolbar styling, horizontal media category navigation, and touch-safe clip trimming vs. scrolling.

### DaVinci Resolve-Style Color Grading & CST
- **Unified Color Inspector:** Combined **Color Grading**, **LUTs / Looks**, **Effects**, and **Inspector** tabs in one right-side panel with compact accordion sections.
- **Color Space Transform (CST):** Full mathematical RGB→XYZ→RGB pipeline in `effects/color_grade/main.frag` with NaN-safe `cstPow()` for Adreno/Mali OpenGL ES 3.00 GPUs, synced ON/OFF/Bypass bindings, and camera-specific presets:
  - **DJI:** D-Log to Rec.709, D-Log M to Rec.709, D-Gamut to Rec.709
  - **Sony:** S-Log2 (S-Gamut) to Rec.709, S-Log3 (S-Gamut3.Cine) to Rec.709
  - **Canon:** C-Log, C-Log2, and C-Log3 (Canon Cinema Gamut) to Rec.709
  - **Panasonic:** V-Log (V-Gamut) to Rec.709
  - **ARRI & Blackmagic:** ARRI LogC3 to Rec.709, Blackmagic Film Gen 5 to Rec.709
  - **HDR Outputs:** HDR PQ (ST 2084) and HLG (Rec.2020)
- **Manual Single-Scope Video Scopes:** Displays one scope at a time (**Histogram**, **Waveform**, **RGB Parade**, or **Vectorscope**) driven by the actual graded/LUT-processed frames.
- **Third-Party `.cube` LUT Import:** Import, validate, preview, search, adjust intensity (`0–100%`), and manage custom 1D/3D `.cube` LUTs.

### Professional Multi-Track Timeline
- **Track-Based Independent Adjustment Layers:** CapCut-style golden-yellow `Adjustment - <Track Name>` rows placed directly **above** their assigned video track (`parentTrackId`-scoped), isolating grading per camera track identically in Preview, Scopes, and Export.
- **Fixed Long-Press Context Menu (500 ms):** Cleanly separates short-tap selection, 500 ms stationary long-press menu, horizontal drag-to-move, and trim handles. Fixed the `1.03×` horizontal lift-shift visual glitch on long clips. Includes all 12 actions: **Cut**, **Copy**, **Paste**, **Duplicate**, **Delete**, **Split clip**, **Extract audio**, **Detach audio**, **Rename clip**, **Properties**, **Speed**, and **Volume**.
- **Extract Audio & Detach Audio:** Non-destructive audio extraction (zero re-encoding) placed on an audio track directly below its source video track with synchronized waveform.
- **Linked Multi-Timeline System:** Master → Child linked timelines (16:9, 9:16, 1:1, 4:5, 4:3, custom) with automatic edit/grade sync and fixed tab deletion reactivity.
- **Smart Secondary Track Lifecycle:** Anchored Main Track drop preview (`New Layer – Drop Here`) and automatic pruning of emptied secondary video tracks (with atomic Undo/Redo).
- **Default 100% Transform Zoom & Faster Import:** Newly added clips default to `100%` Transform Zoom; kernel `sendfile` URI copy and split cover/filmstrip decoding speed up gallery video imports.

### Compact Inspector & Professional Export
- **Compact DaVinci Resolve-Style Inspector:** Docked top-right with Video, Audio, Effects, Transition, Image, and File tabs, keyframe controls, and tight card-based alignment.
- **Export System:** Tabbed dialog (`Presets | Video | Color / HDR | Audio | Output`) supporting custom resolution/FPS, CBR/VBR/CRF rate control, **Pause / Resume / Cancel**, batch linked-timeline export, and a real **SDR → HDR10 / HLG** BT.709→BT.2020 conversion pipeline.

For full technical details, see [DRIFT_STUDIO_CHANGELOG.md](DRIFT_STUDIO_CHANGELOG.md).

---

## Building from Source (Android `arm64-v8a`)

Built with **C++23**, **Qt 6.11.1**, **Android NDK 27.2**, **FFmpeg n9.1**, **Skia**, and **OpenGL ES 3.0**.

```bash
# Build native dependencies & Skia once
./third_party/build-android.sh arm64-v8a
./third_party/build-skia.sh android-arm64-v8a

# Build Drift Studio APK
cmake --build build/android-arm64-v8a --target drift apk -- -j"$(nproc)"
```

---

## Upstream Attribution & License

Drift Studio is distributed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE).

Based on upstream [CutWire-Studios/Drift](https://github.com/CutWire-Studios/Drift).
