#include "app/editor/appcontroller/AppControllerInternal.h"
#include "core/project/ProjectJson.h"
#include <QCoreApplication>
#include <numeric>
#include "engine/packages/animations/AnimationCatalog.h"
#include "engine/decode/probe/MediaProbe.h"
#include "app/mcp/McpController.h"
#include "app/bin/MediaBinController.h"
#include "app/editor/ProjectFileController.h"

#include "engine/compositor/layers/TransformLayer.h"
#include "engine/encode/export/Exporter.h"
// Engine-internal by its own header comment, and included here only for releaseCaches(): the GPU
// caches have no other owner outside src/engine to ask. A one-line forwarder on GpuCompositor
// would restore the boundary.
#include "engine/encode/MediaEditor.h"


using namespace drift::appdetail;
using drift::mcpdetail::findClipById;
using drift::mcpdetail::runBeatAnalysis;
using namespace drift::appcontroller_detail;

namespace {

// Split every embedded audio stream onto dedicated, consecutive audio tracks.
//
// All streams from the same video stay together, and that group follows the
// source video's position relative to the other video tracks.
bool detachAllAudioTracksFromVideo(drift::Project &project,
                                   AssetLibrary *library,
                                   int videoTrackIndex,
                                   int videoClipIndex)
{
    if (videoTrackIndex < 0
        || videoTrackIndex >= project.tracks().size())
        return false;

    if (videoClipIndex < 0
        || videoClipIndex >= project.tracks().at(videoTrackIndex).clips.size())
        return false;

    drift::Clip &videoClip =
        project.tracks()[videoTrackIndex].clips[videoClipIndex];

    if (!clipHasEmbeddedAudio(project, library, videoClip))
        return false;

    const QList<StreamInfo> streams =
        cachedAudioStreams(videoClip.path);

    if (streams.isEmpty()) {
        return detachEmbeddedAudioFromVideo(
            project,
            library,
            videoTrackIndex,
            videoClipIndex);
    }

    const QString linkId =
        videoClip.linkId.isEmpty()
            ? QUuid::createUuid().toString(QUuid::WithoutBraces)
            : videoClip.linkId;

    videoClip.linkId = linkId;
    videoClip.suppressEmbeddedAudio = true;

    const QString videoClipId = videoClip.id;
    // The effects were applied to the stream the clip was actually playing, so they follow that
    // companion rather than whichever one happens to come first.
    const int effectStreamIndex = videoClip.audioStreamIndex;

    QList<drift::Clip> companions;
    companions.reserve(streams.size());

    for (int i = 0; i < streams.size(); ++i) {
        const StreamInfo &stream = streams.at(i);

        QString trackName = videoClip.name;

        if (!stream.title.isEmpty()) {
            trackName =
                QStringLiteral("%1 (%2)")
                    .arg(videoClip.name, stream.title);
        } else if (streams.size() > 1) {
            trackName =
                QStringLiteral("%1 (Audio %2)")
                    .arg(videoClip.name)
                    .arg(i + 1);
        }

        companions.append(
            makeAudioCompanionFromVideo(
                videoClip,
                linkId,
                i,
                trackName));
    }

    const int insertAt =
        audioTrackInsertIndexForVideoTrack(
            project,
            videoTrackIndex);

    QString effectCompanionId;
    for (int i = 0; i < companions.size(); ++i) {
        drift::Track audioTrack;
        audioTrack.type = drift::TrackType::Audio;
        audioTrack.clips.append(companions.at(i));

        if (companions.at(i).audioStreamIndex == effectStreamIndex)
            effectCompanionId = companions.at(i).id;

        project.tracks().insert(
            insertAt + i,
            audioTrack);
    }

    if (!effectCompanionId.isEmpty())
        migrateAudioEffectsToCompanion(project, videoClipId, effectCompanionId);

    return true;
}

} // namespace

bool AppController::canMergeSelection() const
{
    int leftTrack = -1;
    int leftClip = -1;
    int rightTrack = -1;
    int rightClip = -1;

    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));

    if (!subtitleMergeIndices(pairs).isEmpty())
        return true;

    if (pairs.size() == 2) {
        leftTrack = pairs[0].first;
        leftClip = pairs[0].second;
        rightTrack = pairs[1].first;
        rightClip = pairs[1].second;
        if (leftTrack != rightTrack || !isValidClipIndex(leftTrack, leftClip)
            || !isValidClipIndex(rightTrack, rightClip))
            return false;
        const drift::Clip &a = m_project.tracks().at(leftTrack).clips.at(leftClip);
        const drift::Clip &b = m_project.tracks().at(rightTrack).clips.at(rightClip);
        if (a.timelineStart <= b.timelineStart)
            return drift::clipsCanMerge(a, b);
        return drift::clipsCanMerge(b, a);
    }

    if (pairs.size() == 1) {
        const int trackIndex = pairs[0].first;
        const int clipIndex = pairs[0].second;
        if (!isValidClipIndex(trackIndex, clipIndex))
            return false;
        const drift::Track &track = m_project.tracks().at(trackIndex);
        const drift::Clip &left = track.clips.at(clipIndex);
        // Prefer merging with the clip that starts at this clip's end.
        for (int i = 0; i < track.clips.size(); ++i) {
            if (i == clipIndex)
                continue;
            if (drift::clipsCanMerge(left, track.clips.at(i)))
                return true;
        }
        return false;
    }

    return false;
}

void AppController::mergeSelectedClips()
{
    int trackIndex = -1;
    int leftIndex = -1;
    int rightIndex = -1;

    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));

    const QList<int> subtitleIndices = subtitleMergeIndices(pairs);
    if (!subtitleIndices.isEmpty()) {
        mergeSubtitleClipsAt(pairs.first().first, subtitleIndices);
        return;
    }

    if (pairs.size() == 2) {
        if (pairs[0].first != pairs[1].first)
            return;
        trackIndex = pairs[0].first;
        if (!isValidClipIndex(trackIndex, pairs[0].second) || !isValidClipIndex(trackIndex, pairs[1].second))
            return;
        const drift::Clip &a = m_project.tracks().at(trackIndex).clips.at(pairs[0].second);
        const drift::Clip &b = m_project.tracks().at(trackIndex).clips.at(pairs[1].second);
        if (a.timelineStart <= b.timelineStart) {
            leftIndex = pairs[0].second;
            rightIndex = pairs[1].second;
        } else {
            leftIndex = pairs[1].second;
            rightIndex = pairs[0].second;
        }
    } else if (pairs.size() == 1) {
        trackIndex = pairs[0].first;
        leftIndex = pairs[0].second;
        if (!isValidClipIndex(trackIndex, leftIndex))
            return;
        const drift::Track &track = m_project.tracks().at(trackIndex);
        const drift::Clip &left = track.clips.at(leftIndex);
        for (int i = 0; i < track.clips.size(); ++i) {
            if (i == leftIndex)
                continue;
            if (drift::clipsCanMerge(left, track.clips.at(i))) {
                rightIndex = i;
                break;
            }
        }
        if (rightIndex < 0)
            return;
    } else {
        return;
    }

    drift::Track &track = m_project.tracks()[trackIndex];
    const drift::Clip &left = track.clips.at(leftIndex);
    const drift::Clip &right = track.clips.at(rightIndex);
    if (!drift::clipsCanMerge(left, right))
        return;

    const drift::Project before = m_project;
    drift::Clip merged = drift::mergeClips(left, right);
    // Remove right first if its index is higher so leftIndex stays valid.
    if (rightIndex > leftIndex) {
        track.clips.removeAt(rightIndex);
        track.clips[leftIndex] = merged;
    } else {
        track.clips.removeAt(leftIndex);
        track.clips[rightIndex] = merged;
        leftIndex = rightIndex;
    }

    pushProjectEdit(before, tr("Clips merged"));
    finishEdit(tr("Clips merged"));
    selectClip(trackIndex, leftIndex);
}

// Clip indices of a selection that is two or more subtitle clips on one track; empty otherwise.
QList<int> AppController::subtitleMergeIndices(const QList<QPair<int, int>> &pairs) const
{
    if (pairs.size() < 2)
        return {};
    const int trackIndex = pairs.first().first;
    QList<int> indices;
    QList<drift::Clip> clips;
    for (const QPair<int, int> &pair : pairs) {
        if (pair.first != trackIndex || !isValidClipIndex(pair.first, pair.second))
            return {};
        if (indices.contains(pair.second))
            continue;
        indices.append(pair.second);
        clips.append(m_project.tracks().at(trackIndex).clips.at(pair.second));
    }
    if (!drift::subtitleClipsCanMerge(clips))
        return {};
    return indices;
}

bool AppController::canMergeAllSubtitlesOnTrack(int trackIndex) const
{
    if (trackIndex < 0 || trackIndex >= m_project.tracks().size())
        return false;
    int count = 0;
    for (const drift::Clip &clip : m_project.tracks().at(trackIndex).clips) {
        if (clip.type == drift::ClipType::Subtitle)
            ++count;
    }
    return count >= 2;
}

void AppController::mergeAllSubtitlesOnTrack(int trackIndex)
{
    if (!canMergeAllSubtitlesOnTrack(trackIndex))
        return;
    QList<int> indices;
    const QList<drift::Clip> &clips = m_project.tracks().at(trackIndex).clips;
    for (int i = 0; i < clips.size(); ++i) {
        if (clips.at(i).type == drift::ClipType::Subtitle)
            indices.append(i);
    }
    mergeSubtitleClipsAt(trackIndex, indices);
}

void AppController::mergeSubtitleClipsAt(int trackIndex, QList<int> clipIndices)
{
    std::sort(clipIndices.begin(), clipIndices.end());
    drift::Track &track = m_project.tracks()[trackIndex];
    QList<drift::Clip> clips;
    for (int index : clipIndices)
        clips.append(track.clips.at(index));

    const drift::Project before = m_project;
    const drift::Clip merged = drift::mergeSubtitleClips(clips);
    for (int i = clipIndices.size() - 1; i >= 0; --i)
        track.clips.removeAt(clipIndices.at(i));
    const int insertAt = clipIndices.first();
    track.clips.insert(insertAt, merged);

    pushProjectEdit(before, tr("Subtitles merged"));
    finishEdit(tr("Subtitles merged"));
    selectClip(trackIndex, insertAt);
}

void AppController::convertSubtitleToTextClips(int trackIndex, int clipIndex)
{
    if (!isValidClipIndex(trackIndex, clipIndex))
        return;
    const drift::Clip subtitle = m_project.tracks().at(trackIndex).clips.at(clipIndex);
    if (subtitle.type != drift::ClipType::Subtitle)
        return;

    QList<drift::SubtitleCue> cues = subtitle.subtitleCues;
    drift::sortSubtitleCues(cues);
    QList<drift::Clip> texts;
    for (const drift::SubtitleCue &cue : cues) {
        if (cue.text.trimmed().isEmpty())
            continue;
        const drift::TimeUs startUs = qMax<drift::TimeUs>(cue.startUs, 0);
        const drift::TimeUs endUs = qMin(cue.endUs, subtitle.timelineDuration);
        if (endUs <= startUs)
            continue;

        // Built by hand rather than with sliceClipToTimelineRange: its split refuses cuts closer
        // than one frame to an edge, which would drop cues that start right at the clip's
        // head or are very short.
        drift::Clip text = subtitle;
        text.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
        text.type = drift::ClipType::Text;
        text.subtitleCues.clear();
        text.textContent = cue.text;
        text.name = cue.text.left(32);
        text.timelineStart = subtitle.timelineStart + startUs;
        text.timelineDuration = endUs - startUs;
        text.srcIn = 0;
        text.srcOut = text.timelineDuration;
        drift::rebaseKeyframesForSplitTail(text, startUs);
        // The subtitle's own fades and intro/outro belong to its outer edges only.
        if (startUs > 0) {
            text.fadeInUs = 0;
            text.animIn = drift::ClipAnimation{};
        }
        if (endUs < subtitle.timelineDuration) {
            text.fadeOutUs = 0;
            text.animOut = drift::ClipAnimation{};
        }
        text.fadeInUs = qMin(text.fadeInUs, text.timelineDuration);
        text.fadeOutUs = qMin(text.fadeOutUs, text.timelineDuration);
        texts.append(text);
    }
    if (texts.isEmpty()) {
        setLastMessage(tr("This subtitle clip has no captions"), QStringLiteral("warning"));
        return;
    }

    setPlaying(false);
    const drift::Project before = m_project;
    m_project.tracks()[trackIndex].clips.removeAt(clipIndex);
    for (drift::Track &track : m_project.tracks()) {
        for (int i = track.transitions.size() - 1; i >= 0; --i) {
            const drift::Transition &transition = track.transitions.at(i);
            if (transition.fromClipId == subtitle.id || transition.toClipId == subtitle.id)
                track.transitions.removeAt(i);
        }
    }

    const int textTrack = drift::ensureFreeTrackForClipType(
        m_project, drift::ClipType::Text, subtitle.timelineStart, subtitle.timelineDuration, true);
    if (textTrack < 0)
        return;
    drift::Track &track = m_project.tracks()[textTrack];
    const int firstIndex = track.clips.size();
    track.clips.append(texts);

    pushProjectEdit(before, tr("Subtitles converted to text"));
    clearSelection();
    finishEdit(tr("Subtitles converted to text"));
    selectClip(textTrack, firstIndex);
    setLastMessage(tr("Created %n text clips", "", int(texts.size())), QStringLiteral("success"));
}

bool AppController::canConvertSelectionToSubtitle() const
{
    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));
    if (pairs.isEmpty())
        return false;
    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second)
            || m_project.tracks().at(pair.first).clips.at(pair.second).type != drift::ClipType::Text)
            return false;
    }
    return true;
}

void AppController::convertSelectionToSubtitle()
{
    if (!canConvertSelectionToSubtitle())
        return;

    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty())
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));

    QList<drift::Clip> texts;
    QSet<QString> ids;
    for (const QPair<int, int> &pair : pairs) {
        const drift::Clip &clip = m_project.tracks().at(pair.first).clips.at(pair.second);
        if (ids.contains(clip.id))
            continue;
        ids.insert(clip.id);
        texts.append(clip);
    }
    std::stable_sort(texts.begin(), texts.end(), [](const drift::Clip &a, const drift::Clip &b) {
        return a.timelineStart < b.timelineStart;
    });

    const drift::Clip &first = texts.first();
    drift::TimeUs endUs = first.timelineEnd();
    for (const drift::Clip &text : texts)
        endUs = qMax(endUs, text.timelineEnd());

    QList<drift::SubtitleCue> cues;
    for (const drift::Clip &text : texts) {
        drift::SubtitleCue cue;
        cue.startUs = text.timelineStart - first.timelineStart;
        cue.endUs = text.timelineEnd() - first.timelineStart;
        cue.text = text.textContent.isEmpty() ? text.name : text.textContent;
        cues.append(cue);
    }

    drift::Clip subtitle = first;
    subtitle.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    subtitle.type = drift::ClipType::Subtitle;
    subtitle.textContent.clear();
    subtitle.subtitleCues = cues;
    subtitle.name = drift::subtitleClipName(cues);
    subtitle.timelineDuration = endUs - first.timelineStart;
    subtitle.srcIn = 0;
    subtitle.srcOut = subtitle.timelineDuration;

    setPlaying(false);
    const drift::Project before = m_project;
    for (drift::Track &track : m_project.tracks()) {
        for (int i = track.clips.size() - 1; i >= 0; --i) {
            if (ids.contains(track.clips.at(i).id))
                track.clips.removeAt(i);
        }
        for (int i = track.transitions.size() - 1; i >= 0; --i) {
            const drift::Transition &transition = track.transitions.at(i);
            if (ids.contains(transition.fromClipId) || ids.contains(transition.toClipId))
                track.transitions.removeAt(i);
        }
    }

    const int subtitleTrack = drift::ensureFreeTrackForClipType(
        m_project, drift::ClipType::Subtitle, subtitle.timelineStart, subtitle.timelineDuration, true);
    if (subtitleTrack < 0)
        return;
    drift::Track &track = m_project.tracks()[subtitleTrack];
    track.clips.append(subtitle);
    const int subtitleIndex = track.clips.size() - 1;

    pushProjectEdit(before, tr("Text converted to subtitles"));
    clearSelection();
    finishEdit(tr("Text converted to subtitles"));
    selectClip(subtitleTrack, subtitleIndex);
}

bool AppController::canSeparateAudioSelection() const
{
    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));

    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second))
            continue;
        if (clipHasEmbeddedAudio(m_project, m_assetLibrary,
                                 m_project.tracks().at(pair.first).clips.at(pair.second)))
            return true;
    }
    return false;
}

bool AppController::canSeparateAudioClip(int trackIndex, int clipIndex) const
{
    return isValidClipIndex(trackIndex, clipIndex)
           && clipHasEmbeddedAudio(m_project, m_assetLibrary,
                                   m_project.tracks().at(trackIndex).clips.at(clipIndex));
}

void AppController::separateAudioFromClip(int trackIndex, int clipIndex)
{
    if (!canSeparateAudioClip(trackIndex, clipIndex))
        return;

    const QString videoId = m_project.tracks().at(trackIndex).clips.at(clipIndex).id;
    const drift::Project before = m_project;
    if (!detachEmbeddedAudioFromVideo(m_project, m_assetLibrary, trackIndex, clipIndex))
        return;

    // Inserting an audio track can shift indexes; restore selection by identity.
    if (findClipById(m_project, videoId, &trackIndex, &clipIndex)) {
        m_selectedTrack = trackIndex;
        m_selectedClip = clipIndex;
        m_selection = selectionWithLinkedPartners(m_project, trackIndex, clipIndex);
    }
    pushProjectEdit(before, tr("Audio separated"));
    finishEdit(tr("Audio separated"));
}

void AppController::extractAudioFromClip(int trackIndex, int clipIndex)
{
    if (!isValidClipIndex(trackIndex, clipIndex))
        return;
    if (!canSeparateAudioClip(trackIndex, clipIndex)) {
        setLastMessage(tr("Cannot extract audio: this clip has no embedded audio stream"),
                       QStringLiteral("warning"));
        return;
    }

    const drift::Clip &srcVideo = m_project.tracks().at(trackIndex).clips.at(clipIndex);
    const QString videoId = srcVideo.id;
    const QString videoTrackId = m_project.tracks().at(trackIndex).id;
    const drift::Project before = m_project;

    drift::Clip &videoClip = m_project.tracks()[trackIndex].clips[clipIndex];
    videoClip.suppressEmbeddedAudio = true;

    // Independent unlinked audio-only clip referencing the exact same source file & audio stream
    // (zero re-encoding, zero duplicate video file size, exact start/duration/trim sync).
    drift::Clip audioClip = makeAudioCompanionFromVideo(videoClip, QString(), videoClip.audioStreamIndex);
    audioClip.linkId.clear();
    audioClip.sourceVideoClipId = videoId;
    audioClip.name = videoClip.name;

    const drift::TimeUs aStart = audioClip.timelineStart;
    const drift::TimeUs aEnd = audioClip.timelineStart + audioClip.timelineDuration;

    // Place directly below the original video track (skipping any adjustment lanes pinned to it).
    int directBelow = trackIndex + 1;
    while (directBelow < m_project.tracks().size()
           && m_project.tracks().at(directBelow).isAdjustmentLane()
           && m_project.tracks().at(directBelow).parentTrackId == videoTrackId) {
        ++directBelow;
    }

    int targetAudioTrack = -1;
    if (directBelow < m_project.tracks().size()) {
        const drift::Track &below = m_project.tracks().at(directBelow);
        if (below.type == drift::TrackType::Audio && !below.locked) {
            bool overlaps = false;
            for (const drift::Clip &existing : below.clips) {
                if (existing.timelineStart < aEnd && existing.timelineEnd() > aStart) {
                    overlaps = true;
                    break;
                }
            }
            if (!overlaps)
                targetAudioTrack = directBelow;
        }
    }

    int finalAudioTrack = targetAudioTrack;
    if (targetAudioTrack >= 0) {
        m_project.tracks()[targetAudioTrack].clips.append(audioClip);
    } else {
        drift::Track audioTrack;
        audioTrack.type = drift::TrackType::Audio;
        audioTrack.clips.append(audioClip);
        m_project.tracks().insert(directBelow, audioTrack);
        finalAudioTrack = directBelow;
    }

    migrateAudioEffectsToCompanion(m_project, videoId, audioClip.id);

    int vt = -1, vc = -1;
    if (findClipById(m_project, audioClip.id, &finalAudioTrack, &vc)) {
        m_selectedTrack = finalAudioTrack;
        m_selectedClip = vc;
        m_selection = {qMakePair(finalAudioTrack, vc)};
    } else if (findClipById(m_project, videoId, &vt, &vc)) {
        m_selectedTrack = vt;
        m_selectedClip = vc;
        m_selection = {qMakePair(vt, vc)};
    }
    pushProjectEdit(before, tr("Extract audio"));
    finishEdit(tr("Audio extracted"));
    setLastMessage(tr("Audio extracted — %1").arg(audioClip.name), QStringLiteral("success"));
}

bool AppController::canRestoreEmbeddedAudio(int trackIndex, int clipIndex) const
{
    if (!isValidClipIndex(trackIndex, clipIndex))
        return false;
    const drift::Clip &clip = m_project.tracks().at(trackIndex).clips.at(clipIndex);
    if (clip.type != drift::ClipType::Video || !clip.suppressEmbeddedAudio)
        return false;
    if (const drift::MediaAsset *asset = clip.assetId.isEmpty() ? nullptr : m_project.asset(clip.assetId)) {
        if (asset->hasAudioKnown && !asset->hasAudio)
            return false;
    }
    return true;
}

void AppController::restoreEmbeddedAudio(int trackIndex, int clipIndex)
{
    if (!canRestoreEmbeddedAudio(trackIndex, clipIndex))
        return;

    const drift::Project before = m_project;
    drift::Clip &videoClip = m_project.tracks()[trackIndex].clips[clipIndex];
    videoClip.suppressEmbeddedAudio = false;
    pushProjectEdit(before, tr("Restore audio"));
    finishEdit(tr("Original audio restored"));
}

bool AppController::canRecombineLinkedAudio(int trackIndex, int clipIndex) const
{
    if (!isValidClipIndex(trackIndex, clipIndex))
        return false;
    const drift::Clip &videoClip = m_project.tracks().at(trackIndex).clips.at(clipIndex);
    if (videoClip.type != drift::ClipType::Video || !videoClip.suppressEmbeddedAudio
        || videoClip.linkId.isEmpty())
        return false;
    for (int t = 0; t < m_project.tracks().size(); ++t) {
        const drift::Track &track = m_project.tracks().at(t);
        if (track.type != drift::TrackType::Audio)
            continue;
        for (const drift::Clip &c : track.clips) {
            if (c.linkId == videoClip.linkId && c.path == videoClip.path)
                return true;
        }
    }
    return false;
}

void AppController::recombineLinkedAudio(int trackIndex, int clipIndex)
{
    if (!canRecombineLinkedAudio(trackIndex, clipIndex))
        return;

    const drift::Project before = m_project;
    const QString videoId = m_project.tracks().at(trackIndex).clips.at(clipIndex).id;
    const QString linkId = m_project.tracks().at(trackIndex).clips.at(clipIndex).linkId;
    const QString videoPath = m_project.tracks().at(trackIndex).clips.at(clipIndex).path;

    drift::Clip &videoClip = m_project.tracks()[trackIndex].clips[clipIndex];
    videoClip.suppressEmbeddedAudio = false;

    for (int t = m_project.tracks().size() - 1; t >= 0; --t) {
        drift::Track &track = m_project.tracks()[t];
        if (track.type != drift::TrackType::Audio)
            continue;
        for (int c = track.clips.size() - 1; c >= 0; --c) {
            if (track.clips.at(c).linkId == linkId && track.clips.at(c).path == videoPath)
                track.clips.removeAt(c);
        }
    }

    int remainingWithLink = 0;
    for (const drift::Track &track : m_project.tracks()) {
        for (const drift::Clip &c : track.clips) {
            if (c.linkId == linkId)
                ++remainingWithLink;
        }
    }
    if (remainingWithLink <= 1) {
        int vt = -1, vc = -1;
        if (findClipById(m_project, videoId, &vt, &vc))
            m_project.tracks()[vt].clips[vc].linkId.clear();
    }

    // Remove audio tracks emptied by recombining.
    for (int t = m_project.tracks().size() - 1; t >= 0 && m_project.tracks().size() > 1; --t) {
        const drift::Track &track = m_project.tracks().at(t);
        if (track.type == drift::TrackType::Audio && !track.locked && track.clips.isEmpty()
            && !track.isAdjustmentLane()) {
            m_project.tracks().removeAt(t);
        }
    }

    int vt = -1, vc = -1;
    if (findClipById(m_project, videoId, &vt, &vc)) {
        m_selectedTrack = vt;
        m_selectedClip = vc;
        m_selection = {qMakePair(vt, vc)};
    }
    pushProjectEdit(before, tr("Combine audio into video"));
    finishEdit(tr("Audio combined into video clip"));
}

bool AppController::canUnlinkSelection() const
{
    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));

    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second))
            continue;
        if (!m_project.tracks().at(pair.first).clips.at(pair.second).linkId.isEmpty())
            return true;
    }
    return false;
}

void AppController::separateAudioFromSelection()
{
    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));
    if (pairs.isEmpty())
        return;

    QStringList videoIds;
    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second))
            continue;
        const drift::Clip &clip = m_project.tracks().at(pair.first).clips.at(pair.second);
        if (clip.type == drift::ClipType::Video || clip.type == drift::ClipType::Composite)
            videoIds.append(clip.id);
    }
    QString selectedId;
    if (isValidClipIndex(m_selectedTrack, m_selectedClip))
        selectedId = m_project.tracks().at(m_selectedTrack).clips.at(m_selectedClip).id;

    const drift::Project before = m_project;
    bool changed = false;
    QSet<QString> detachedVideoIds;
    for (const QString &videoId : videoIds) {
        if (detachedVideoIds.contains(videoId))
            continue;
        int trackIndex = -1;
        int clipIndex = -1;
        if (!findClipById(m_project, videoId, &trackIndex, &clipIndex))
            continue;
        if (detachEmbeddedAudioFromVideo(
                m_project,
                m_assetLibrary,
                trackIndex,
                clipIndex)) {
            detachedVideoIds.insert(videoId);
            changed = true;
        }
    }

    if (!changed)
        return;

    if (!selectedId.isEmpty()
        && findClipById(m_project, selectedId, &m_selectedTrack, &m_selectedClip))
        m_selection = selectionWithLinkedPartners(m_project, m_selectedTrack, m_selectedClip);

    pushProjectEdit(before, tr("Audio separated"));
    finishEdit(tr("Audio separated"));
}

bool AppController::canMakeCompositeFromSelection() const
{
    // One level of nesting only: a composite cannot be made inside a composite, nor contain one.
    if (!m_project.activeSequenceId().isEmpty())
        return false;

    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));

    bool any = false;
    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second))
            continue;
        if (!m_project.tracks().at(pair.first).clips.at(pair.second).sequenceId.isEmpty())
            return false;
        any = true;
    }
    return any;
}

// Linked A/V partners and the adjustments pinned to a clip travel with it.
QSet<QString> AppController::clipIdsWithPartners(const QList<QPair<int, int>> &pairs) const
{
    QSet<QString> ids;
    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second))
            continue;
        for (const QPair<int, int> &linked : selectionWithLinkedPartners(m_project, pair.first, pair.second))
            ids.insert(m_project.tracks().at(linked.first).clips.at(linked.second).id);
    }
    for (const drift::Track &track : m_project.tracks()) {
        for (const drift::Clip &clip : track.clips) {
            if (!clip.linkedClipId.isEmpty() && ids.contains(clip.linkedClipId))
                ids.insert(clip.id);
        }
    }
    return ids;
}

// The new sequence keeps the clips' track layout, shifted to start at zero. Only tracks that
// contribute a clip come along; a lane whose parent stays behind becomes a standalone adjustment
// track (ensureTrackIds unparents it). The clips are removed from the open timeline.
QString AppController::moveClipsToNewSequence(const QSet<QString> &ids, drift::TimeUs startUs)
{
    drift::TrackList inner;
    QHash<QString, QString> innerTrackIds;
    for (const drift::Track &source : m_project.tracks()) {
        drift::Track copy = source;
        copy.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
        // Numbered afresh inside the composite.
        copy.number = 0;
        copy.locked = false;
        copy.clips.clear();
        copy.transitions.clear();
        for (drift::Clip clip : source.clips) {
            if (!ids.contains(clip.id))
                continue;
            clip.timelineStart -= startUs;
            copy.clips.append(clip);
        }
        if (copy.clips.isEmpty())
            continue;
        for (const drift::Transition &transition : source.transitions) {
            if (ids.contains(transition.fromClipId) && ids.contains(transition.toClipId))
                copy.transitions.append(transition);
        }
        innerTrackIds.insert(source.id, copy.id);
        inner.append(copy);
    }
    for (drift::Track &track : inner)
        track.parentTrackId = innerTrackIds.value(track.parentTrackId);
    const QString sequenceId = m_project.addSequence(inner);

    for (drift::Track &track : m_project.tracks()) {
        for (int i = track.clips.size() - 1; i >= 0; --i) {
            if (ids.contains(track.clips.at(i).id))
                track.clips.removeAt(i);
        }
        for (int i = track.transitions.size() - 1; i >= 0; --i) {
            const drift::Transition &transition = track.transitions.at(i);
            if (ids.contains(transition.fromClipId) || ids.contains(transition.toClipId))
                track.transitions.removeAt(i);
        }
    }
    return sequenceId;
}

QString AppController::nextCompositeName() const
{
    int compositeCount = 0;
    for (const drift::MediaAsset &existing : m_project.assets()) {
        if (existing.kind == drift::MediaKind::Composite)
            ++compositeCount;
    }
    return tr("Composite %1").arg(compositeCount + 1);
}

void AppController::requestMakeComposite()
{
    if (canMakeCompositeFromSelection())
        emit compositeNameRequested();
}

void AppController::makeCompositeFromSelection(const QString &name)
{
    if (!canMakeCompositeFromSelection())
        return;

    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty())
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));

    const QSet<QString> ids = clipIdsWithPartners(pairs);

    drift::TimeUs startUs = std::numeric_limits<drift::TimeUs>::max();
    drift::TimeUs endUs = 0;
    int bottomVideoTrack = -1;
    for (int t = 0; t < m_project.tracks().size(); ++t) {
        const drift::Track &track = m_project.tracks().at(t);
        for (const drift::Clip &clip : track.clips) {
            if (!ids.contains(clip.id))
                continue;
            if (!clip.sequenceId.isEmpty())
                return;
            startUs = qMin(startUs, clip.timelineStart);
            endUs = qMax(endUs, clip.timelineEnd());
            if (track.type == drift::TrackType::Video)
                bottomVideoTrack = t;
        }
    }
    if (endUs <= startUs)
        return;

    setPlaying(false);
    const drift::Project before = m_project.detachedCopy();

    const QString sequenceId = moveClipsToNewSequence(ids, startUs);

    drift::MediaAsset asset;
    asset.kind = drift::MediaKind::Composite;
    asset.name = name.trimmed().isEmpty() ? nextCompositeName() : name.trimmed();
    asset.sequenceId = sequenceId;
    asset.durationUs = endUs - startUs;
    asset.width = m_project.width();
    asset.height = m_project.height();
    asset.fps = m_project.fps();
    asset.folderId = m_bin->currentFolderId();
    const QString assetId = m_project.addAsset(asset);

    drift::Clip composite;
    composite.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    composite.type = drift::ClipType::Composite;
    composite.assetId = assetId;
    composite.sequenceId = sequenceId;
    composite.name = asset.name;
    composite.timelineStart = startUs;
    composite.timelineDuration = endUs - startUs;
    composite.srcIn = 0;
    composite.srcOut = composite.timelineDuration;

    // The lowest video track the selection came from, now that it is cleared — unless something
    // left behind still occupies that span.
    int trackIndex = bottomVideoTrack;
    if (trackIndex >= 0) {
        for (const drift::Clip &clip : m_project.tracks().at(trackIndex).clips) {
            if (clip.timelineStart < endUs && startUs < clip.timelineEnd()) {
                trackIndex = -1;
                break;
            }
        }
    }
    if (trackIndex < 0) {
        trackIndex = drift::ensureFreeTrackForClipType(m_project, drift::ClipType::Composite, startUs,
                                                       composite.timelineDuration, true);
    }
    QList<drift::Clip> &clips = m_project.tracks()[trackIndex].clips;
    int insertAt = 0;
    while (insertAt < clips.size() && clips.at(insertAt).timelineStart < startUs)
        ++insertAt;
    clips.insert(insertAt, composite);

    if (m_assetLibrary)
        m_assetLibrary->syncToProject();
    pushProjectEdit(before, tr("Composite created"));
    finishEdit(tr("Composite created"));
    selectClip(trackIndex, insertAt);
    emit sequenceTabsChanged();
}
bool AppController::canDissolveComposite(int trackIndex, int clipIndex) const
{
    if (!m_project.activeSequenceId().isEmpty() || !isValidClipIndex(trackIndex, clipIndex))
        return false;
    const drift::Clip &clip = m_project.tracks().at(trackIndex).clips.at(clipIndex);
    return clip.type == drift::ClipType::Composite && m_project.hasSequence(clip.sequenceId)
           && !clip.sequenceId.isEmpty();
}

void AppController::dissolveComposite(int trackIndex, int clipIndex)
{
    if (!canDissolveComposite(trackIndex, clipIndex))
        return;
    const drift::Clip composite = m_project.tracks().at(trackIndex).clips.at(clipIndex);
    if (composite.hasSpeedCurve() || composite.reverse || !qFuzzyCompare(composite.effectiveSpeed(), 1.0)) {
        setLastMessage(tr("Composites that are ramped, reversed or not at normal speed cannot be dissolved"),
                       QStringLiteral("warning"));
        return;
    }

    const bool discarding =
        !composite.effects.isEmpty() || !composite.audioEffects.isEmpty() || composite.fadeInUs > 0
        || composite.fadeOutUs > 0 || !composite.animIn.isNone()
        || !composite.animOut.isNone() || !composite.opacity.isEmpty()
        || !composite.positionX.isEmpty() || !composite.positionY.isEmpty()
        || !composite.scaleX.isEmpty() || !composite.scaleY.isEmpty()
        || !composite.rotation.isEmpty() || !composite.volume.isEmpty() || composite.flipH
        || composite.flipV || composite.layer3d;

    setPlaying(false);
    const drift::Project before = m_project.detachedCopy();
    m_project.ensureTrackIds();
    // The selection is rewritten below with post-dissolve indices; a lock refusal puts the project
    // back, so it has to put the selection back too.
    const auto savedSelection = m_selection;
    const int savedSelectedTrack = m_selectedTrack;
    const int savedSelectedClip = m_selectedClip;
    const int savedTransitionTrack = m_selectedTransitionTrack;
    const int savedTransitionLeftClip = m_selectedTransitionLeftClip;

    const drift::TimeUs shift = composite.timelineStart - composite.srcIn;
    QHash<QString, QString> newClipIds;
    QHash<QString, QString> newLinkIds;
    QList<drift::Track> released;
    for (const drift::Track &source : m_project.sequenceTracks(composite.sequenceId)) {
        drift::Track copy = source;
        // A row the dissolve adds takes the next free number; the inner one could be taken, and
        // the track holding it would be renumbered.
        copy.number = 0;
        copy.locked = false;
        copy.clips.clear();
        copy.transitions.clear();
        for (const drift::Clip &clip : source.clips) {
            drift::Clip piece;
            if (!drift::sliceClipToTimelineRange(clip, composite.srcIn, composite.srcOut, piece,
                                                 m_project.fps()))
                continue;
            piece.timelineStart += shift;
            newClipIds.insert(clip.id, QUuid::createUuid().toString(QUuid::WithoutBraces));
            copy.clips.append(piece);
        }
        for (const drift::Transition &transition : source.transitions) {
            if (newClipIds.contains(transition.fromClipId) && newClipIds.contains(transition.toClipId))
                copy.transitions.append(transition);
        }
        released.append(copy);
    }
    QHash<QString, int> linkCounts;
    for (const drift::Track &track : released) {
        for (const drift::Clip &clip : track.clips) {
            if (!clip.linkId.isEmpty())
                ++linkCounts[clip.linkId];
        }
    }
    QSet<QString> releasedIds;
    for (drift::Track &track : released) {
        for (int i = track.clips.size() - 1; i >= 0; --i) {
            drift::Clip &clip = track.clips[i];
            if (!clip.linkedClipId.isEmpty() && !newClipIds.contains(clip.linkedClipId)) {
                newClipIds.remove(clip.id);
                track.clips.removeAt(i);
            }
        }
    }
    for (drift::Track &track : released) {
        for (drift::Clip &clip : track.clips) {
            clip.id = newClipIds.value(clip.id);
            releasedIds.insert(clip.id);
            if (!clip.linkedClipId.isEmpty())
                clip.linkedClipId = newClipIds.value(clip.linkedClipId);
            if (clip.linkId.isEmpty())
                continue;
            if (linkCounts.value(clip.linkId) < 2) {
                clip.linkId.clear();
                continue;
            }
            if (!newLinkIds.contains(clip.linkId))
                newLinkIds.insert(clip.linkId, QUuid::createUuid().toString(QUuid::WithoutBraces));
            clip.linkId = newLinkIds.value(clip.linkId);
        }
        for (int i = track.transitions.size() - 1; i >= 0; --i) {
            drift::Transition &transition = track.transitions[i];
            if (!newClipIds.contains(transition.fromClipId) || !newClipIds.contains(transition.toClipId)) {
                track.transitions.removeAt(i);
                continue;
            }
            transition.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
            transition.fromClipId = newClipIds.value(transition.fromClipId);
            transition.toClipId = newClipIds.value(transition.toClipId);
        }
    }

    // The composite goes first, along with the adjustments pinned to it.
    for (drift::Track &track : m_project.tracks()) {
        for (int i = track.clips.size() - 1; i >= 0; --i) {
            const drift::Clip &clip = track.clips.at(i);
            if (clip.id == composite.id || clip.linkedClipId == composite.id)
                track.clips.removeAt(i);
        }
        for (int i = track.transitions.size() - 1; i >= 0; --i) {
            const drift::Transition &transition = track.transitions.at(i);
            if (transition.fromClipId == composite.id || transition.toClipId == composite.id)
                track.transitions.removeAt(i);
        }
    }

    const QString compositeTrackId = m_project.tracks().at(trackIndex).id;
    auto indexOfTrack = [this](const QString &id) {
        for (int i = 0; i < m_project.tracks().size(); ++i) {
            if (m_project.tracks().at(i).id == id)
                return i;
        }
        return -1;
    };
    auto spanFree = [](const drift::Track &host, const drift::Track &incoming) {
        if (host.locked)
            return false;
        for (const drift::Clip &a : incoming.clips) {
            for (const drift::Clip &b : host.clips) {
                if (a.timelineStart < b.timelineEnd() && b.timelineStart < a.timelineEnd())
                    return false;
            }
        }
        return true;
    };

    // Bottom track first so the lowest track of each type takes the composite's own row, and
    // lanes find their parent already placed.
    QHash<QString, QString> outerIds;
    QSet<QString> claimed;
    for (int r = released.size() - 1; r >= 0; --r) {
        drift::Track &incoming = released[r];
        if (incoming.clips.isEmpty())
            continue;
        const QString innerId = incoming.id;
        const bool plain = incoming.type != drift::TrackType::Adjustment;
        QString hostId;
        if (plain) {
            const int own = indexOfTrack(compositeTrackId);
            QList<int> order;
            if (own >= 0)
                order.append(own);
            for (int t = own - 1; t >= 0; --t)
                order.append(t);
            for (int t = own + 1; t < m_project.tracks().size(); ++t)
                order.append(t);
            for (int t : order) {
                const drift::Track &host = m_project.tracks().at(t);
                if (host.type == incoming.type && !claimed.contains(host.id) && spanFree(host, incoming)) {
                    hostId = host.id;
                    break;
                }
            }
        }
        if (hostId.isEmpty()) {
            incoming.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
            incoming.parentTrackId = outerIds.value(incoming.parentTrackId);
            incoming.spanEndTrackId = outerIds.value(incoming.spanEndTrackId);
            if (incoming.adjustmentScope == drift::AdjustmentScope::ParentTrack
                && incoming.parentTrackId.isEmpty())
                incoming.adjustmentScope = drift::AdjustmentScope::AllBelow;
            int at = indexOfTrack(incoming.parentTrackId);
            if (at < 0)
                at = qMax(0, indexOfTrack(compositeTrackId));
            hostId = incoming.id;
            m_project.tracks().insert(at, incoming);
        } else {
            drift::Track &host = m_project.tracks()[indexOfTrack(hostId)];
            host.clips.append(incoming.clips);
            std::stable_sort(host.clips.begin(), host.clips.end(),
                             [](const drift::Clip &a, const drift::Clip &b) {
                                 return a.timelineStart < b.timelineStart;
                             });
            host.transitions.append(incoming.transitions);
        }
        claimed.insert(hostId);
        outerIds.insert(innerId, hostId);
    }

    bool stillUsed = false;
    m_project.forEachTrackList([&](const QList<drift::Track> &tracks) {
        for (const drift::Track &track : tracks) {
            for (const drift::Clip &clip : track.clips) {
                if (clip.sequenceId == composite.sequenceId || clip.assetId == composite.assetId)
                    stillUsed = true;
            }
        }
    });
    if (!stillUsed) {
        m_project.assets().remove(composite.assetId);
        m_project.assetOrder().removeAll(composite.assetId);
        if (m_assetLibrary)
            m_assetLibrary->syncToProject();
        pruneOrphanSequences();
    }

    m_project.ensureTrackIds();
    QList<QPair<int, int>> selection;
    for (int t = 0; t < m_project.tracks().size(); ++t) {
        const QList<drift::Clip> &clips = m_project.tracks().at(t).clips;
        for (int c = 0; c < clips.size(); ++c) {
            if (releasedIds.contains(clips.at(c).id))
                selection.append(qMakePair(t, c));
        }
    }
    m_selection = selection;
    m_selectedTrack = selection.isEmpty() ? -1 : selection.constLast().first;
    m_selectedClip = selection.isEmpty() ? -1 : selection.constLast().second;
    m_selectedTransitionTrack = -1;
    m_selectedTransitionLeftClip = -1;

    pushProjectEdit(before, tr("Dissolve composite"));
    if (m_editRefusedByLock) {
        m_selection = savedSelection;
        m_selectedTrack = savedSelectedTrack;
        m_selectedClip = savedSelectedClip;
        m_selectedTransitionTrack = savedTransitionTrack;
        m_selectedTransitionLeftClip = savedTransitionLeftClip;
        resyncAfterLockRefusal(tr("A locked track would be changed or deleted. Unlock it first"));
        return;
    }
    if (discarding) {
        setLastMessage(tr("Composite effects and transform were discarded"), QStringLiteral("warning"));
        // No finishEdit on this path: the revision (and the change feed) moves here.
        m_mcpController->bumpEditRevision();
    } else
        finishEdit(tr("Composite dissolved"));
    notifySelectionChanged();
    emit sequenceTabsChanged();
}

namespace {


bool isTransformClipData(const drift::Clip &clip)
{
    return clip.type == drift::ClipType::Adjustment
           && clip.adjustmentKind == drift::AdjustmentKind::Transform;
}

// The track a clip on `trackIndex` is covered through: lanes ride with their parent.
int coveredTrackFor(const drift::Project &project, int trackIndex)
{
    const int parent = drift::adjustmentLaneParentIndex(project, trackIndex);
    return parent >= 0 ? parent : trackIndex;
}

QString lowestTransformableTrackId(const QList<drift::Track> &tracks, int below = -1)
{
    QString id;
    for (int i = below + 1; i < tracks.size(); ++i) {
        if (drift::isTransformableTrack(tracks.at(i)))
            id = tracks.at(i).id;
    }
    return id;
}

} // namespace

void AppController::addTransformTrack()
{
    const drift::Project before = m_project;
    m_project.ensureTrackIds();
    const int layer = drift::insertTransformTrack(m_project.tracks(), 0,
                                                  lowestTransformableTrackId(m_project.tracks()));
    const drift::Clip clip = drift::makeTransformClip(
        0, qMax(m_project.durationUs(), drift::imageClipDurationUs()));
    m_project.tracks()[layer].clips.append(clip);
    if (m_selectedTransitionTrack >= 0)
        ++m_selectedTransitionTrack;
    pushProjectEdit(before, tr("Add transform layer"));
    finishEdit(tr("Transform layer added"));
    selectClipById(clip.id);
}

void AppController::addTransformClip(int trackIndex, double atSeconds, double durationSeconds)
{
    if (trackIndex < 0 || trackIndex >= m_project.tracks().size()
        || !m_project.tracks().at(trackIndex).isTransformLayer())
        return;
    const drift::TimeUs durUs = durationSeconds > 0.0 ? drift::secondsToUs(durationSeconds)
                                                      : drift::imageClipDurationUs();
    const drift::TimeUs wanted = atSeconds < 0.0 ? m_playheadUs : drift::secondsToUs(atSeconds);
    const drift::Project before = m_project;
    drift::Track &track = m_project.tracks()[trackIndex];
    const drift::TimeUs start = drift::resolveClipStart(m_project, track, -1, wanted, durUs,
                                                        m_snapEnabled, m_playheadUs);
    const drift::Clip clip = drift::makeTransformClip(start, durUs);
    track.clips.append(clip);
    pushProjectEdit(before, tr("Add transform clip"));
    finishEdit(tr("Transform clip added"));
    selectClipById(clip.id);
}

void AppController::addTransformLayerAbove(int trackIndex)
{
    if (trackIndex < 0 || trackIndex >= m_project.tracks().size())
        return;
    const int covered = coveredTrackFor(m_project, trackIndex);
    if (covered < 0 || !drift::isTransformableTrack(m_project.tracks().at(covered)))
        return;
    const drift::Track &target = m_project.tracks().at(covered);
    drift::TimeUs start = std::numeric_limits<drift::TimeUs>::max();
    drift::TimeUs end = 0;
    for (const drift::Clip &clip : target.clips) {
        start = qMin(start, clip.timelineStart);
        end = qMax(end, clip.timelineEnd());
    }
    if (end <= start) {
        start = m_playheadUs;
        end = start + drift::imageClipDurationUs();
    }

    const drift::Project before = m_project;
    m_project.ensureTrackIds();
    const int layer = drift::insertTransformTrack(m_project.tracks(), covered,
                                                  m_project.tracks().at(covered).id);
    const drift::Clip clip = drift::makeTransformClip(start, end - start);
    m_project.tracks()[layer].clips.append(clip);
    pushProjectEdit(before, tr("Add transform layer"));
    finishEdit(tr("Transform layer added"));
    selectClipById(clip.id);
}

void AppController::addTransformLayerForSelection()
{
    if (canTransformSelectionTogether()) {
        makeTransformLayerFromSelection();
        return;
    }
    const drift::Project before = m_project;
    m_project.ensureTrackIds();
    const int layer = drift::insertTransformTrack(m_project.tracks(), 0,
                                                  lowestTransformableTrackId(m_project.tracks()));
    const drift::Clip clip = drift::makeTransformClip(m_playheadUs, drift::imageClipDurationUs());
    m_project.tracks()[layer].clips.append(clip);
    if (m_selectedTransitionTrack >= 0)
        ++m_selectedTransitionTrack;
    pushProjectEdit(before, tr("Add transform layer"));
    finishEdit(tr("Transform layer added"));
    selectClipById(clip.id);
}

bool AppController::hasCameraTrack() const
{
    return drift::cameraTrackIndex(m_project.tracks()) >= 0;
}

void AppController::addCameraTrack()
{
    // With the lane already there, a whole-sequence clip would land on top of the ones it holds:
    // add a new shot at the playhead instead, in the next free slot.
    if (drift::cameraTrackIndex(m_project.tracks()) >= 0) {
        addCameraClip();
        return;
    }
    const drift::Project before = m_project;
    m_project.ensureTrackIds();
    const int index = drift::insertCameraTrack(m_project.tracks());
    // The camera goes in above everything, so every stored track index below it shifts by one.
    if (m_selectedTransitionTrack >= 0)
        ++m_selectedTransitionTrack;
    // Long enough to cover the whole sequence, so the first camera frames every shot rather than
    // snapping back to the default viewpoint partway through. An empty timeline still gets a
    // usable clip to drag keys onto.
    const drift::TimeUs span = qMax(m_project.durationUs(), drift::imageClipDurationUs());
    const drift::Clip clip = drift::makeCameraClip(0, span);
    m_project.tracks()[index].clips.append(clip);
    pushProjectEdit(before, tr("Add camera"));
    finishEdit(tr("Camera added"));
    selectClipById(clip.id);
}

void AppController::addCameraClip(double atSeconds, double durationSeconds)
{
    const drift::TimeUs durUs = durationSeconds > 0.0 ? drift::secondsToUs(durationSeconds)
                                                      : drift::imageClipDurationUs();
    const drift::TimeUs wanted = atSeconds < 0.0 ? m_playheadUs : drift::secondsToUs(atSeconds);
    const drift::Project before = m_project;
    m_project.ensureTrackIds();
    int index = drift::cameraTrackIndex(m_project.tracks());
    if (index < 0) {
        // Make the lane here rather than delegating to addCameraTrack, which spans the whole
        // sequence: a clip asked for at a particular time has to land there.
        index = drift::insertCameraTrack(m_project.tracks());
        if (m_selectedTransitionTrack >= 0)
            ++m_selectedTransitionTrack;
    }
    drift::Track &track = m_project.tracks()[index];
    const drift::TimeUs start = drift::resolveClipStart(m_project, track, -1, wanted, durUs,
                                                        m_snapEnabled, m_playheadUs);
    const drift::Clip clip = drift::makeCameraClip(start, durUs);
    track.clips.append(clip);
    pushProjectEdit(before, tr("Add camera clip"));
    finishEdit(tr("Camera clip added"));
    selectClipById(clip.id);
}

bool AppController::canTransformSelectionTogether() const
{
    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));
    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second))
            continue;
        const int covered = coveredTrackFor(m_project, pair.first);
        if (covered >= 0 && drift::isTransformableTrack(m_project.tracks().at(covered)))
            return true;
    }
    return false;
}

void AppController::makeTransformLayerFromSelection()
{
    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));
    QStringList ids;
    for (const QPair<int, int> &pair : pairs) {
        if (isValidClipIndex(pair.first, pair.second))
            ids << m_project.tracks().at(pair.first).clips.at(pair.second).id;
    }
    makeTransformLayerForClips(ids);
}

QVariantMap AppController::makeTransformLayerForClips(const QStringList &clipIds, double atSeconds,
                                                      double durationSeconds)
{
    int top = -1;
    int bottom = -1;
    drift::TimeUs start = std::numeric_limits<drift::TimeUs>::max();
    drift::TimeUs end = 0;
    const QList<drift::Track> &tracks = m_project.tracks();
    for (int t = 0; t < tracks.size(); ++t) {
        const int covered = coveredTrackFor(m_project, t);
        if (covered < 0 || !drift::isTransformableTrack(tracks.at(covered)))
            continue;
        for (const drift::Clip &clip : tracks.at(t).clips) {
            if (!clipIds.contains(clip.id))
                continue;
            top = top < 0 ? covered : qMin(top, covered);
            bottom = qMax(bottom, covered);
            start = qMin(start, clip.timelineStart);
            end = qMax(end, clip.timelineEnd());
        }
    }
    if (top < 0 || end <= start)
        return {};
    if (atSeconds >= 0.0)
        start = drift::secondsToUs(atSeconds);
    const drift::TimeUs durUs = durationSeconds > 0.0 ? drift::secondsToUs(durationSeconds)
                                                      : end - start;
    if (durUs <= 0)
        return {};

    const drift::Project before = m_project;
    m_project.ensureTrackIds();
    const QString endId = m_project.tracks().at(bottom).id;
    const int layer = drift::insertTransformTrack(m_project.tracks(), top, endId);
    drift::Clip clip = drift::makeTransformClip(start, durUs);
    m_project.tracks()[layer].clips.append(clip);
    if (m_selectedTransitionTrack >= layer)
        ++m_selectedTransitionTrack;
    pushProjectEdit(before, tr("Transform together"));
    finishEdit(tr("Transform layer added"));
    selectClipById(clip.id);

    int trackIndex = -1;
    int clipIndex = -1;
    findClipById(m_project, clip.id, &trackIndex, &clipIndex);
    return {{QStringLiteral("track"), trackIndex},
            {QStringLiteral("clip"), clipIndex},
            {QStringLiteral("id"), clip.id}};
}

QList<TransformSpanOption> AppController::transformSpanOptions(int trackIndex) const
{
    const QList<drift::Track> &tracks = m_project.tracks();
    if (trackIndex < 0 || trackIndex >= tracks.size() || !tracks.at(trackIndex).isTransformLayer())
        return {};

    // An enclosing layer bounds how far down this one may reach.
    int limit = int(tracks.size()) - 1;
    for (const int outer : drift::transformLayersCovering(tracks, trackIndex))
        limit = qMin(limit, drift::transformSpanEndIndex(tracks, outer));

    const int current = drift::transformSpanEndIndex(tracks, trackIndex);
    QList<TransformSpanOption> out;
    int first = -1;
    int count = 0;
    for (int i = trackIndex + 1; i <= limit; ++i) {
        if (!drift::isTransformableTrack(tracks.at(i)))
            continue;
        if (first < 0)
            first = i;
        ++count;
        // Ending here must not cut through a nested layer's span.
        bool cuts = false;
        for (int nested = trackIndex + 1; nested < i && !cuts; ++nested) {
            if (tracks.at(nested).isTransformLayer())
                cuts = drift::transformSpanEndIndex(tracks, nested) > i;
        }
        if (cuts)
            continue;
        out.append({tracks.at(i).id, i, first, count,
                    count == 1 ? QStringLiteral("only") : QStringLiteral("range"), i == current});
    }
    if (!out.isEmpty() && out.constLast().count > 1
        && lowestTransformableTrackId(tracks, trackIndex) == out.constLast().endId)
        out.last().kind = QStringLiteral("all");
    return out;
}

bool AppController::setTransformSpan(int trackIndex, const QString &endTrackId)
{
    bool valid = false;
    for (const TransformSpanOption &option : transformSpanOptions(trackIndex))
        valid = valid || option.endId == endTrackId;
    if (!valid)
        return false;
    if (m_project.tracks().at(trackIndex).spanEndTrackId == endTrackId)
        return true;
    const drift::Project before = m_project;
    m_project.tracks()[trackIndex].spanEndTrackId = endTrackId;
    pushProjectEdit(before, tr("Change transform span"));
    finishEdit(tr("Transform layer now covers %n track(s)", "",
                  int(drift::transformSpanTrackIndexes(m_project.tracks(), trackIndex).size())));
    return true;
}

TransformLayerCoverage AppController::transformLayerCoverage(int trackIndex) const
{
    const QList<drift::Track> &tracks = m_project.tracks();
    if (trackIndex < 0 || trackIndex >= tracks.size() || !tracks.at(trackIndex).isTransformLayer())
        return {};
    TransformLayerCoverage coverage;
    coverage.covers = drift::transformSpanTrackIndexes(tracks, trackIndex);
    coverage.endIndex = drift::transformSpanEndIndex(tracks, trackIndex);
    coverage.endId = coverage.endIndex >= 0 ? tracks.at(coverage.endIndex).id : QString();
    coverage.count = int(coverage.covers.size());
    coverage.depth = int(drift::transformLayersCovering(tracks, trackIndex).size());
    return coverage;
}

QList<ClipRefView> AppController::transformLayerCoveredClips(int trackIndex, int clipIndex) const
{
    if (!isValidClipIndex(trackIndex, clipIndex))
        return {};
    const QList<drift::Track> &tracks = m_project.tracks();
    const drift::Clip &layerClip = tracks.at(trackIndex).clips.at(clipIndex);
    if (!isTransformClipData(layerClip))
        return {};
    QList<ClipRefView> out;
    for (const int t : drift::transformSpanTrackIndexes(tracks, trackIndex)) {
        for (int c = 0; c < tracks.at(t).clips.size(); ++c) {
            const drift::Clip &clip = tracks.at(t).clips.at(c);
            if (clip.timelineStart < layerClip.timelineEnd()
                && clip.timelineEnd() > layerClip.timelineStart) {
                out.append({t, c});
            }
        }
    }
    return out;
}

QList<int> AppController::transformLayersCovering(int trackIndex) const
{
    return drift::transformLayersCovering(m_project.tracks(), trackIndex);
}

void AppController::selectTransformParent()
{
    if (!isValidClipIndex(m_selectedTrack, m_selectedClip))
        return;
    const QList<TransformParentRef> parents = clipAt(m_selectedTrack, m_selectedClip).transformParents;
    if (parents.isEmpty())
        return;
    selectClip(parents.constFirst().track, parents.constFirst().clip);
}

void AppController::selectTransformChildren(int trackIndex, int clipIndex)
{
    const QList<ClipRefView> children = transformLayerCoveredClips(trackIndex, clipIndex);
    if (!children.isEmpty())
        setSelection(children);
}

namespace {

QString formatAspectLabel(int w, int h)
{
    if (w <= 0 || h <= 0)
        return {};
    const double r = static_cast<double>(w) / static_cast<double>(h);
    if (qAbs(r - 16.0 / 9.0) < 0.03) return QStringLiteral("16:9");
    if (qAbs(r - 9.0 / 16.0) < 0.03) return QStringLiteral("9:16");
    if (qAbs(r - 1.0) < 0.03) return QStringLiteral("1:1");
    if (qAbs(r - 4.0 / 5.0) < 0.03) return QStringLiteral("4:5");
    if (qAbs(r - 4.0 / 3.0) < 0.03) return QStringLiteral("4:3");
    if (qAbs(r - 3.0 / 4.0) < 0.03) return QStringLiteral("3:4");
    if (qAbs(r - 21.0 / 9.0) < 0.05) return QStringLiteral("21:9");
    const int g = std::gcd(w, h);
    return QStringLiteral("%1:%2").arg(w / g).arg(h / g);
}

void reframeClipForCanvas(drift::Clip &clip, int targetW, int targetH, bool fillFrame)
{
    if (clip.type == drift::ClipType::Audio)
        return;
    targetW = qMax(1, targetW);
    targetH = qMax(1, targetH);
    const double srcW = clip.frameW > 1.0 ? clip.frameW : static_cast<double>(targetW);
    const double srcH = clip.frameH > 1.0 ? clip.frameH : static_cast<double>(targetH);
    const double sx = static_cast<double>(targetW) / srcW;
    const double sy = static_cast<double>(targetH) / srcH;
    const double s = fillFrame ? qMax(sx, sy) : qMin(sx, sy);
    clip.frameW = srcW * s;
    clip.frameH = srcH * s;
    // Reset position/scale/anchor to clean centered 100% in the target canvas.
    clip.positionX = {};
    clip.positionY = {};
    clip.scaleX = {};
    clip.scaleY = {};
    clip.anchorX = {};
    clip.anchorY = {};
}

QByteArray framingFingerprint(const drift::Clip &c)
{
    drift::Clip f;
    f.positionX = c.positionX;
    f.positionY = c.positionY;
    f.scaleX = c.scaleX;
    f.scaleY = c.scaleY;
    f.anchorX = c.anchorX;
    f.anchorY = c.anchorY;
    f.frameW = c.frameW;
    f.frameH = c.frameH;
    f.flipH = c.flipH;
    f.flipV = c.flipV;
    return drift::json::write(f);
}

QByteArray nonFramingFingerprint(drift::Clip c)
{
    c.positionX = {};
    c.positionY = {};
    c.scaleX = {};
    c.scaleY = {};
    c.anchorX = {};
    c.anchorY = {};
    c.frameW = 0.0;
    c.frameH = 0.0;
    c.flipH = false;
    c.flipV = false;
    return drift::json::write(c);
}

void copyFraming(const drift::Clip &from, drift::Clip &to)
{
    to.positionX = from.positionX;
    to.positionY = from.positionY;
    to.scaleX = from.scaleX;
    to.scaleY = from.scaleY;
    to.anchorX = from.anchorX;
    to.anchorY = from.anchorY;
    to.frameW = from.frameW;
    to.frameH = from.frameH;
    to.flipH = from.flipH;
    to.flipV = from.flipV;
}

} // namespace

QString AppController::sequenceAspectLabel(const QString &sequenceId) const
{
    return formatAspectLabel(m_project.sequenceWidth(sequenceId),
                             m_project.sequenceHeight(sequenceId));
}

QStringList AppController::linkedTimelineIds() const
{
    QStringList ids{QString()}; // Master "" first.
    for (const drift::MediaAsset &asset : m_project.assets()) {
        if (asset.kind != drift::MediaKind::Composite)
            continue;
        if (const drift::Sequence *seq = m_project.sequence(asset.sequenceId); seq && seq->linkedToMaster)
            ids.append(asset.sequenceId);
    }
    return ids;
}

QList<SequenceRef> AppController::sequenceTabs() const
{
    QHash<QString, QString> names;
    for (const drift::MediaAsset &asset : m_project.assets()) {
        if (asset.kind == drift::MediaKind::Composite)
            names.insert(asset.sequenceId, asset.name);
    }
    QList<SequenceRef> tabs;
    for (const QString &id : m_project.openSequenceTabs()) {
        const drift::Sequence *seq = m_project.sequence(id);
        const int w = m_project.sequenceWidth(id);
        const int h = m_project.sequenceHeight(id);
        tabs.append({id, names.value(id, tr("Composite")), w, h,
                     seq ? seq->linkedToMaster : false,
                     formatAspectLabel(w, h),
                     seq ? static_cast<int>(seq->locallyModifiedClipIds.size()) : 0});
    }
    return tabs;
}

QList<SequenceRef> AppController::compositeSequences() const
{
    QList<SequenceRef> sequences;
    for (const drift::MediaAsset &asset : m_project.assets()) {
        if (asset.kind != drift::MediaKind::Composite || !m_project.hasSequence(asset.sequenceId))
            continue;
        const drift::Sequence *seq = m_project.sequence(asset.sequenceId);
        const int w = m_project.sequenceWidth(asset.sequenceId);
        const int h = m_project.sequenceHeight(asset.sequenceId);
        sequences.append({asset.sequenceId, asset.name, w, h,
                          seq ? seq->linkedToMaster : false,
                          formatAspectLabel(w, h),
                          seq ? static_cast<int>(seq->locallyModifiedClipIds.size()) : 0});
    }
    return sequences;
}

QList<SequenceRef> AppController::exportTimelineChoices() const
{
    const int mw = m_project.masterWidth();
    const int mh = m_project.masterHeight();
    QList<SequenceRef> choices{{QString(), tr("Master Timeline"), mw, mh, false, formatAspectLabel(mw, mh), 0}};
    choices.append(compositeSequences());
    return choices;
}

QString AppController::createTimeline(const QString &name, const QString &folderId)
{
    setPlaying(false);
    const drift::Project before = m_project.detachedCopy();

    QString timelineName = name.trimmed();
    if (timelineName.isEmpty()) {
        QSet<QString> names;
        for (const drift::MediaAsset &existing : m_project.assets())
            names.insert(existing.name);
        int number = 1;
        while (names.contains(tr("Timeline %1").arg(number)))
            ++number;
        timelineName = tr("Timeline %1").arg(number);
    }

    drift::TrackList tracks;
    tracks.append(drift::Track{.id = {},
                               .type = drift::TrackType::Video,
                               .clips = {},
                               .transitions = {},
                               .name = {},
                               .generatedBy = {},
                               .parentTrackId = {},
                               .spanEndTrackId = {}});
    drift::MediaAsset asset;
    asset.kind = drift::MediaKind::Composite;
    asset.name = timelineName;
    asset.sequenceId = m_project.addSequence(tracks);
    asset.durationUs = 0;
    asset.width = m_project.masterWidth();
    asset.height = m_project.masterHeight();
    asset.fps = m_project.fps();
    asset.folderId = folderId;
    const QString assetId = m_project.addAsset(asset);

    if (m_assetLibrary)
        m_assetLibrary->syncToProject();
    pushProjectEdit(before, tr("Timeline created"));
    finishEdit(tr("Timeline created"));
    // A lock refusal resets m_project, so the asset is the proof the edit landed.
    return m_project.asset(assetId) ? assetId : QString();
}

QString AppController::createLinkedTimeline(const QString &name, int width, int height,
                                            bool linkedToMaster, bool fillFrame)
{
    setPlaying(false);
    const int targetW = qMax(16, width);
    const int targetH = qMax(16, height);
    const drift::Project before = m_project.detachedCopy();

    QString timelineName = name.trimmed();
    const QString arLabel = formatAspectLabel(targetW, targetH);
    if (timelineName.isEmpty()) {
        QSet<QString> names;
        for (const drift::MediaAsset &existing : m_project.assets())
            names.insert(existing.name);
        int number = 2;
        while (names.contains(tr("Timeline %1 — %2").arg(number).arg(arLabel)))
            ++number;
        timelineName = tr("Timeline %1 — %2").arg(number).arg(arLabel);
    }

    // Clone Master's tracks (keeping identical clip/track IDs for one-way sync!) and reframe.
    drift::TrackList clonedTracks = m_project.rootTracks();
    clonedTracks.detach();
    QStringList syncedIds;
    for (drift::Track &track : clonedTracks) {
        track.clips.detach();
        for (drift::Clip &clip : track.clips) {
            if (!clip.id.isEmpty())
                syncedIds.append(clip.id);
            reframeClipForCanvas(clip, targetW, targetH, fillFrame);
        }
    }

    const QString seqId = m_project.addSequence(clonedTracks);
    if (drift::Sequence *seq = m_project.sequence(seqId)) {
        seq->width = targetW;
        seq->height = targetH;
        seq->linkedToMaster = linkedToMaster;
        seq->syncedMasterClipIds = syncedIds;
    }

    drift::MediaAsset asset;
    asset.kind = drift::MediaKind::Composite;
    asset.name = timelineName;
    asset.sequenceId = seqId;
    asset.durationUs = m_project.sequenceDurationUs(seqId);
    asset.width = targetW;
    asset.height = targetH;
    asset.fps = m_project.fps();
    asset.folderId = m_bin ? m_bin->currentFolderId() : QString();
    m_project.addAsset(asset);

    if (!m_project.openSequenceTabs().contains(seqId))
        m_project.openSequenceTabs().append(seqId);

    if (m_assetLibrary)
        m_assetLibrary->syncToProject();
    pushProjectEdit(before, tr("Linked timeline created"));
    finishEdit(tr("Created %1 (%2)").arg(timelineName, arLabel));
    emit sequenceTabsChanged();
    openSequence(seqId);
    return seqId;
}

void AppController::renameSequence(const QString &sequenceId, const QString &name)
{
    const QString trimmed = name.trimmed();
    if (sequenceId.isEmpty() || trimmed.isEmpty())
        return;
    const drift::Project before = m_project.detachedCopy();
    bool changed = false;
    for (drift::MediaAsset &asset : m_project.assets()) {
        if (asset.kind == drift::MediaKind::Composite && asset.sequenceId == sequenceId && asset.name != trimmed) {
            asset.name = trimmed;
            changed = true;
            break;
        }
    }
    if (!changed)
        return;
    if (m_assetLibrary)
        m_assetLibrary->syncToProject();
    pushProjectEdit(before, tr("Rename timeline"));
    finishEdit(tr("Timeline renamed"));
    emit sequenceTabsChanged();
}

void AppController::setSequenceAspectResolution(const QString &sequenceId, int width, int height,
                                                bool reframeClips, bool fillFrame)
{
    if (width < 16 || height < 16 || !m_project.hasSequence(sequenceId))
        return;
    const drift::Project before = m_project.detachedCopy();
    if (sequenceId.isEmpty()) {
        m_project.setResolution(width, height);
    } else {
        m_project.setSequenceResolution(sequenceId, width, height);
        for (drift::MediaAsset &asset : m_project.assets()) {
            if (asset.kind == drift::MediaKind::Composite && asset.sequenceId == sequenceId) {
                asset.width = width;
                asset.height = height;
                break;
            }
        }
    }
    if (reframeClips) {
        if (sequenceId == m_project.activeSequenceId()) {
            for (drift::Track &track : m_project.tracks())
                for (drift::Clip &clip : track.clips)
                    reframeClipForCanvas(clip, width, height, fillFrame);
        } else if (drift::Sequence *seq = m_project.sequence(sequenceId)) {
            for (drift::Track &track : seq->tracks)
                for (drift::Clip &clip : track.clips)
                    reframeClipForCanvas(clip, width, height, fillFrame);
        }
    }
    pushProjectEdit(before, tr("Change timeline aspect ratio"));
    finishEdit(tr("Timeline aspect ratio updated"));
    emit sequenceTabsChanged();
    if (m_projectFile)
        emit m_projectFile->projectSetupChanged();
    if (sequenceId == m_project.activeSequenceId())
        emitPreviewFrame();
}

void AppController::setSequenceLinkedToMaster(const QString &sequenceId, bool linked)
{
    if (sequenceId.isEmpty() || !m_project.sequence(sequenceId))
        return;
    const drift::Project before = m_project.detachedCopy();
    m_project.setSequenceLinked(sequenceId, linked);
    pushProjectEdit(before, linked ? tr("Link timeline to Master") : tr("Unlink timeline from Master"));
    finishEdit(linked ? tr("Timeline linked to Master (one-way)") : tr("Timeline unlinked"));
    emit sequenceTabsChanged();
}

QString AppController::duplicateSequenceIndependent(const QString &sequenceId)
{
    if (!m_project.hasSequence(sequenceId))
        return {};
    const drift::Project before = m_project.detachedCopy();
    const int w = m_project.sequenceWidth(sequenceId);
    const int h = m_project.sequenceHeight(sequenceId);
    QString baseName = tr("Master");
    for (const drift::MediaAsset &asset : m_project.assets()) {
        if (asset.kind == drift::MediaKind::Composite && asset.sequenceId == sequenceId) {
            baseName = asset.name;
            break;
        }
    }
    drift::TrackList tracks = m_project.sequenceTracks(sequenceId);
    tracks.detach();
    for (drift::Track &t : tracks) {
        t.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
        for (drift::Clip &c : t.clips)
            c.id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    }
    const QString newSeqId = m_project.addSequence(tracks);
    if (drift::Sequence *seq = m_project.sequence(newSeqId)) {
        seq->width = w;
        seq->height = h;
        seq->linkedToMaster = false;
    }
    drift::MediaAsset asset;
    asset.kind = drift::MediaKind::Composite;
    asset.name = tr("%1 (Copy)").arg(baseName);
    asset.sequenceId = newSeqId;
    asset.durationUs = m_project.sequenceDurationUs(newSeqId);
    asset.width = w;
    asset.height = h;
    asset.fps = m_project.fps();
    asset.folderId = m_bin ? m_bin->currentFolderId() : QString();
    m_project.addAsset(asset);
    m_project.openSequenceTabs().append(newSeqId);
    if (m_assetLibrary)
        m_assetLibrary->syncToProject();
    pushProjectEdit(before, tr("Duplicate timeline"));
    finishEdit(tr("Independent timeline created"));
    emit sequenceTabsChanged();
    openSequence(newSeqId);
    return newSeqId;
}

void AppController::deleteSequence(const QString &sequenceId)
{
    if (sequenceId.isEmpty() || !m_project.hasSequence(sequenceId))
        return;
    setPlaying(false);
    if (m_project.activeSequenceId() == sequenceId)
        openSequence(QString());
    const drift::Project before = m_project.detachedCopy();
    QString assetIdToRemove;
    for (const drift::MediaAsset &asset : m_project.assets()) {
        if (asset.kind == drift::MediaKind::Composite && asset.sequenceId == sequenceId) {
            assetIdToRemove = asset.id;
            break;
        }
    }
    m_project.removeSequence(sequenceId);
    if (!assetIdToRemove.isEmpty()) {
        m_project.assets().remove(assetIdToRemove);
        m_project.assetOrder().removeAll(assetIdToRemove);
    }
    m_sequencePlayheads.remove(sequenceId);
    if (m_assetLibrary)
        m_assetLibrary->syncToProject();
    pushProjectEdit(before, tr("Delete timeline"));
    finishEdit(tr("Timeline deleted"));
    emit sequenceTabsChanged();
}

void AppController::autoReframeSequenceClips(const QString &sequenceId, bool fillFrame)
{
    if (!m_project.hasSequence(sequenceId))
        return;
    const drift::Project before = m_project.detachedCopy();
    const int w = m_project.sequenceWidth(sequenceId);
    const int h = m_project.sequenceHeight(sequenceId);
    if (sequenceId == m_project.activeSequenceId()) {
        for (drift::Track &t : m_project.tracks())
            for (drift::Clip &c : t.clips)
                reframeClipForCanvas(c, w, h, fillFrame);
    } else if (drift::Sequence *seq = m_project.sequence(sequenceId)) {
        for (drift::Track &t : seq->tracks)
            for (drift::Clip &c : t.clips)
                reframeClipForCanvas(c, w, h, fillFrame);
    }
    pushProjectEdit(before, fillFrame ? tr("Smart reframe (Fill)") : tr("Reframe (Fit)"));
    finishEdit(fillFrame ? tr("Clips reframed to Fill") : tr("Clips reframed to Fit"));
}

void AppController::resyncLinkedSequence(const QString &sequenceId, bool overwriteConflicts)
{
    if (sequenceId.isEmpty() || !m_project.sequence(sequenceId))
        return;
    const drift::Project before = m_project.detachedCopy();
    drift::Sequence *seq = m_project.sequence(sequenceId);
    seq->linkedToMaster = true;
    if (overwriteConflicts) {
        seq->locallyModifiedClipIds.clear();
        seq->localDeletedClipIds.clear();
    }
    const int w = m_project.sequenceWidth(sequenceId);
    const int h = m_project.sequenceHeight(sequenceId);
    const QList<drift::Track> &masterTracks = m_project.rootTracks();
    QList<drift::Track> &childTracks = (sequenceId == m_project.activeSequenceId())
                                           ? m_project.tracks()
                                           : static_cast<QList<drift::Track> &>(seq->tracks);
    QHash<QString, drift::Clip> oldChildById;
    for (const drift::Track &t : childTracks)
        for (const drift::Clip &c : t.clips)
            if (!c.id.isEmpty())
                oldChildById.insert(c.id, c);

    // Keep strictly local clips.
    QList<drift::Clip> localExtras;
    for (const drift::Track &t : childTracks)
        for (const drift::Clip &c : t.clips)
            if (seq->localAddedClipIds.contains(c.id))
                localExtras.append(c);

    drift::TrackList rebuilt = masterTracks;
    rebuilt.detach();
    QStringList synced;
    for (drift::Track &t : rebuilt) {
        t.clips.detach();
        for (int i = t.clips.size() - 1; i >= 0; --i) {
            drift::Clip &c = t.clips[i];
            if (!overwriteConflicts && seq->localDeletedClipIds.contains(c.id)) {
                t.clips.removeAt(i);
                continue;
            }
            if (!c.id.isEmpty())
                synced.append(c.id);
            const auto oldIt = oldChildById.constFind(c.id);
            if (oldIt != oldChildById.cend()) {
                if (!overwriteConflicts && seq->locallyModifiedClipIds.contains(c.id))
                    c = oldIt.value();
                else
                    copyFraming(oldIt.value(), c);
            } else {
                reframeClipForCanvas(c, w, h, false);
            }
        }
    }
    if (!rebuilt.isEmpty()) {
        for (const drift::Clip &extra : localExtras)
            rebuilt.first().clips.append(extra);
    }
    childTracks = std::move(rebuilt);
    seq->syncedMasterClipIds = synced;
    pushProjectEdit(before, tr("Resync linked timeline from Master"));
    finishEdit(tr("Timeline synced from Master"));
    emit sequenceTabsChanged();
}

void AppController::syncLinkedTimelinesFromMaster(const drift::Project &before)
{
    // Strict one-way guard: ONLY propagate when editing Master ("").
    if (!m_project.activeSequenceId().isEmpty())
        return;

    const QList<drift::Track> &oldMaster = before.rootTracks();
    const QList<drift::Track> &newMaster = m_project.rootTracks();

    // Fast lookup of Master clips before and after this edit.
    QHash<QString, QPair<QString, drift::Clip>> oldById;
    for (const drift::Track &t : oldMaster)
        for (const drift::Clip &c : t.clips)
            if (!c.id.isEmpty())
                oldById.insert(c.id, {t.id, c});

    QHash<QString, QPair<int, drift::Clip>> newById;
    for (int ti = 0; ti < newMaster.size(); ++ti) {
        for (const drift::Clip &c : newMaster.at(ti).clips)
            if (!c.id.isEmpty())
                newById.insert(c.id, {ti, c});
    }

    // Collect only changed/added/removed clip IDs to keep sync incremental and blazingly fast.
    QSet<QString> addedIds, removedIds, modifiedIds;
    for (auto it = newById.constBegin(); it != newById.constEnd(); ++it) {
        const auto oldIt = oldById.constFind(it.key());
        if (oldIt == oldById.constEnd()) {
            addedIds.insert(it.key());
        } else if (drift::json::write(oldIt.value().second) != drift::json::write(it.value().second)
                   || oldIt.value().first != newMaster.at(it.value().first).id) {
            modifiedIds.insert(it.key());
        }
    }
    for (auto it = oldById.constBegin(); it != oldById.constEnd(); ++it) {
        if (!newById.contains(it.key()))
            removedIds.insert(it.key());
    }
    if (addedIds.isEmpty() && removedIds.isEmpty() && modifiedIds.isEmpty()
        && oldMaster.size() == newMaster.size())
        return;

    const QStringList seqIds = m_project.sequenceIds();
    const int masterW = m_project.masterWidth();
    const int masterH = m_project.masterHeight();
    bool anyConflictChanged = false;

    for (const QString &seqId : seqIds) {
        drift::Sequence *seq = m_project.sequence(seqId);
        if (!seq || !seq->linkedToMaster)
            continue;
        const int childW = seq->width > 0 ? seq->width : masterW;
        const int childH = seq->height > 0 ? seq->height : masterH;
        const bool sameAspect = qAbs((double(childW) / childH) - (double(masterW) / masterH)) < 0.02;

        QSet<QString> deletedSet(seq->localDeletedClipIds.begin(), seq->localDeletedClipIds.end());
        QSet<QString> addedLocalSet(seq->localAddedClipIds.begin(), seq->localAddedClipIds.end());
        QSet<QString> localModSet(seq->locallyModifiedClipIds.begin(), seq->locallyModifiedClipIds.end());
        QSet<QString> localFrameSet(seq->localFramingClipIds.begin(), seq->localFramingClipIds.end());
        QSet<QString> syncedSet(seq->syncedMasterClipIds.begin(), seq->syncedMasterClipIds.end());

        // Ensure matching track IDs exist in child without destroying extra local tracks.
        QHash<QString, int> childTrackIndex;
        for (int i = 0; i < seq->tracks.size(); ++i)
            childTrackIndex.insert(seq->tracks.at(i).id, i);
        for (const drift::Track &mt : newMaster) {
            if (!childTrackIndex.contains(mt.id)) {
                drift::Track nt = mt;
                nt.clips.clear();
                nt.transitions.clear();
                const int idx = seq->tracks.size();
                seq->tracks.append(nt);
                childTrackIndex.insert(mt.id, idx);
            } else {
                // Keep transitions synced on matching track.
                seq->tracks[childTrackIndex.value(mt.id)].transitions = mt.transitions;
            }
        }

        // 1. Remove clips deleted from Master (unless strictly local to child).
        if (!removedIds.isEmpty()) {
            for (drift::Track &ct : seq->tracks) {
                for (int i = ct.clips.size() - 1; i >= 0; --i) {
                    const QString &cid = ct.clips.at(i).id;
                    if (removedIds.contains(cid) && syncedSet.contains(cid) && !addedLocalSet.contains(cid)) {
                        ct.clips.removeAt(i);
                        syncedSet.remove(cid);
                        localModSet.remove(cid);
                        localFrameSet.remove(cid);
                    }
                }
            }
        }

        // 2. Apply modifications to existing Master-linked clips (respecting local framing & conflicts).
        for (const QString &cid : modifiedIds) {
            if (deletedSet.contains(cid))
                continue;
            const auto newPair = newById.value(cid);
            const drift::Track &targetMasterTrack = newMaster.at(newPair.first);
            const int destTrackIdx = childTrackIndex.value(targetMasterTrack.id, -1);
            if (destTrackIdx < 0)
                continue;

            int foundT = -1, foundC = -1;
            for (int ti = 0; ti < seq->tracks.size() && foundT < 0; ++ti) {
                for (int ci = 0; ci < seq->tracks.at(ti).clips.size(); ++ci) {
                    if (seq->tracks.at(ti).clips.at(ci).id == cid) {
                        foundT = ti;
                        foundC = ci;
                        break;
                    }
                }
            }
            if (foundT < 0)
                continue;

            // Conflict protection: never silently overwrite non-framing edits made locally in child.
            if (localModSet.contains(cid)) {
                anyConflictChanged = true;
                continue;
            }

            drift::Clip updated = newPair.second;
            const drift::Clip &existing = seq->tracks.at(foundT).clips.at(foundC);
            if (!sameAspect || localFrameSet.contains(cid))
                copyFraming(existing, updated);

            if (foundT == destTrackIdx) {
                seq->tracks[foundT].clips[foundC] = std::move(updated);
            } else {
                seq->tracks[foundT].clips.removeAt(foundC);
                seq->tracks[destTrackIdx].clips.append(std::move(updated));
            }
        }

        // 3. Insert newly added Master clips (smart-reframed for child's aspect ratio).
        for (const QString &cid : addedIds) {
            if (deletedSet.contains(cid) || syncedSet.contains(cid))
                continue;
            const auto newPair = newById.value(cid);
            const drift::Track &targetMasterTrack = newMaster.at(newPair.first);
            const int destTrackIdx = childTrackIndex.value(targetMasterTrack.id, -1);
            if (destTrackIdx < 0)
                continue;
            drift::Clip copy = newPair.second;
            if (!sameAspect)
                reframeClipForCanvas(copy, childW, childH, false);
            seq->tracks[destTrackIdx].clips.append(std::move(copy));
            syncedSet.insert(cid);
        }

        seq->syncedMasterClipIds = syncedSet.values();
        seq->locallyModifiedClipIds = localModSet.values();
        seq->localFramingClipIds = localFrameSet.values();
    }
    if (anyConflictChanged)
        emit sequenceTabsChanged();
}

void AppController::trackChildTimelineLocalEdits(const drift::Project &before)
{
    const QString activeId = m_project.activeSequenceId();
    if (activeId.isEmpty())
        return;
    drift::Sequence *seq = m_project.sequence(activeId);
    if (!seq || !seq->linkedToMaster)
        return;

    QHash<QString, drift::Clip> oldClips, newClips;
    for (const drift::Track &t : before.tracks())
        for (const drift::Clip &c : t.clips)
            if (!c.id.isEmpty())
                oldClips.insert(c.id, c);
    for (const drift::Track &t : m_project.tracks())
        for (const drift::Clip &c : t.clips)
            if (!c.id.isEmpty())
                newClips.insert(c.id, c);

    QSet<QString> syncedSet(seq->syncedMasterClipIds.begin(), seq->syncedMasterClipIds.end());
    QSet<QString> deletedSet(seq->localDeletedClipIds.begin(), seq->localDeletedClipIds.end());
    QSet<QString> addedLocalSet(seq->localAddedClipIds.begin(), seq->localAddedClipIds.end());
    QSet<QString> localModSet(seq->locallyModifiedClipIds.begin(), seq->locallyModifiedClipIds.end());
    QSet<QString> localFrameSet(seq->localFramingClipIds.begin(), seq->localFramingClipIds.end());
    bool metaChanged = false;

    for (auto it = newClips.constBegin(); it != newClips.constEnd(); ++it) {
        const QString &cid = it.key();
        const auto oldIt = oldClips.constFind(cid);
        if (oldIt == oldClips.constEnd()) {
            if (!syncedSet.contains(cid)) {
                addedLocalSet.insert(cid);
                metaChanged = true;
            }
            continue;
        }
        if (!syncedSet.contains(cid))
            continue;
        if (framingFingerprint(oldIt.value()) != framingFingerprint(it.value())) {
            localFrameSet.insert(cid);
            metaChanged = true;
        }
        if (nonFramingFingerprint(oldIt.value()) != nonFramingFingerprint(it.value())) {
            localModSet.insert(cid);
            metaChanged = true;
        }
    }
    for (auto it = oldClips.constBegin(); it != oldClips.constEnd(); ++it) {
        const QString &cid = it.key();
        if (!newClips.contains(cid) && syncedSet.contains(cid)) {
            deletedSet.insert(cid);
            metaChanged = true;
        }
    }

    if (metaChanged) {
        seq->localDeletedClipIds = deletedSet.values();
        seq->localAddedClipIds = addedLocalSet.values();
        seq->locallyModifiedClipIds = localModSet.values();
        seq->localFramingClipIds = localFrameSet.values();
        emit sequenceTabsChanged();
    }
}

void AppController::newTimeline()
{
    const QString assetId = createTimeline(QString(), m_bin->currentFolderId());
    if (const drift::MediaAsset *asset = m_project.asset(assetId))
        openSequence(asset->sequenceId);
}

void AppController::openSequence(const QString &sequenceId)
{
    if (!m_project.hasSequence(sequenceId))
        return;
    if (!sequenceId.isEmpty() && !m_project.openSequenceTabs().contains(sequenceId)) {
        m_project.openSequenceTabs().append(sequenceId);
        emit sequenceTabsChanged();
    }
    if (sequenceId == m_project.activeSequenceId())
        return;

    setPlaying(false);
    if (m_multicamActive)
        endMulticamSession();
    clearTransitionSelection();
    clearSelection();
    const int prevW = m_project.width();
    const int prevH = m_project.height();
    m_sequencePlayheads.insert(m_project.activeSequenceId(), m_playheadUs);
    m_project.activateSequence(sequenceId);
    // Every index-keyed cache (the MCP clip index among them) describes the timeline just left.
    m_mcpController->bumpEditRevision();
    notifyTracksChanged();
    setPlayheadUs(m_sequencePlayheads.value(sequenceId, 0));
    emit sequenceTabsChanged();
    emit workAreaChanged();
    if (m_projectFile && (m_project.width() != prevW || m_project.height() != prevH))
        emit m_projectFile->projectSetupChanged();
    emitPreviewFrame();
}

void AppController::openCompositeClip(int trackIndex, int clipIndex)
{
    if (!isValidClipIndex(trackIndex, clipIndex))
        return;
    openSequence(m_project.tracks().at(trackIndex).clips.at(clipIndex).sequenceId);
}

void AppController::openCompositeAsset(const QString &assetId)
{
    const drift::MediaAsset *asset = m_project.asset(assetId);
    if (asset && asset->kind == drift::MediaKind::Composite)
        openSequence(asset->sequenceId);
}

void AppController::closeSequenceTab(const QString &sequenceId)
{
    if (sequenceId.isEmpty())
        return;
    if (sequenceId == m_project.activeSequenceId())
        openSequence(QString());
    m_project.openSequenceTabs().removeAll(sequenceId);
    m_sequencePlayheads.remove(sequenceId);
    emit sequenceTabsChanged();
}

bool AppController::flattenComposite(int trackIndex, int clipIndex)
{
    if (!isValidClipIndex(trackIndex, clipIndex))
        return false;
    const drift::Clip clip = m_project.tracks().at(trackIndex).clips.at(clipIndex);
    if (clip.type != drift::ClipType::Composite || !m_project.hasSequence(clip.sequenceId))
        return false;
    if (m_exportInProgress || m_imageExportInProgress) {
        setLastMessage(tr("Export already in progress"), QStringLiteral("warning"));
        return false;
    }
    const QString outputPath = drift::newEditedMediaPath(m_project.id(), QStringLiteral("video"));
    if (outputPath.isEmpty()) {
        setLastMessage(tr("Could not create an output file"), QStringLiteral("error"));
        return false;
    }

    setPlaying(false);
    m_exportCancel.storeRelaxed(0);
    m_exportProgress = 0.0;
    emit exportProgressChanged();
    m_exportInProgress = true;
    m_exportByAgent = m_exportRequestedByAgent;
    m_exportAudioOnly = false;
#ifndef Q_OS_ANDROID
    m_lastExportUrl.clear();
#endif
    emit exportInProgressChanged();
    setLastMessage(tr("Flattening composite…"));

    // Exactly the part of the composite this clip plays. A file cannot carry the transparency
    // around the composite's content, so the project background fills it.
    // A flattened composite is exported content, so its review tracks stay out of the render.
    const drift::Project source = m_project.exportView(clip.sequenceId);
    ExportSettings settings = Exporter::defaultSettings();
    settings.startUs = clip.srcIn;
    settings.endUs = clip.srcOut;
    const QString clipId = clip.id;
    const QString sequenceId = clip.sequenceId;
    const QString name = clip.name;
    const drift::TimeUs srcInUs = clip.srcIn;
    const drift::TimeUs durationUs = clip.srcOut - clip.srcIn;

    m_exportFuture = QtConcurrent::run([this, source, settings, outputPath, clipId, sequenceId, name,
                                        srcInUs, durationUs]() {
        Exporter::BackgroundHold hold(QStringLiteral("Flattening composite"), /*cancellable=*/true);
        QString error;
        const auto report = [this](double fraction) {
            QMetaObject::invokeMethod(
                this,
                [this, fraction]() {
                    m_exportProgress = fraction;
                    emit exportProgressChanged();
                },
                Qt::QueuedConnection);
            return m_exportCancel.loadRelaxed() == 0 && !Exporter::BackgroundHold::cancelRequested();
        };
        const auto exported = Exporter::run(source, settings, outputPath, report);
        const bool ok = exported.has_value();
        if (!ok)
            error = exported.error();
        QMetaObject::invokeMethod(
            this,
            [this, ok, error, outputPath, clipId, sequenceId, name, srcInUs, durationUs]() {
                m_exportInProgress = false;
                m_exportProgress = ok ? 1.0 : 0.0;
                emit exportInProgressChanged();
                emit exportProgressChanged();
                if (!ok) {
                    QFile::remove(outputPath);
                    setLastMessage(error.isEmpty() ? tr("Flattening was cancelled")
                                                   : tr("Could not flatten the composite: %1").arg(error),
                                   QStringLiteral("error"));
                    return;
                }
                finishFlatten(clipId, sequenceId, outputPath, name, srcInUs, durationUs);
            },
            Qt::QueuedConnection);
    });
    return true;
}

void AppController::finishFlatten(const QString &clipId, const QString &sequenceId,
                                  const QString &path, const QString &name, drift::TimeUs srcInUs,
                                  drift::TimeUs durationUs)
{
    // The instance lives on the main timeline; the user may have opened a tab meanwhile.
    openSequence(QString());
    int trackIndex = -1;
    int clipIndex = -1;
    if (!findClipById(m_project, clipId, &trackIndex, &clipIndex)) {
        QFile::remove(path);
        setLastMessage(tr("The composite clip was removed before flattening finished"),
                       QStringLiteral("warning"));
        return;
    }

    const drift::Clip &composite = m_project.tracks().at(trackIndex).clips.at(clipIndex);
    // The file holds the range the clip played when the render started.
    if (composite.srcIn != srcInUs || composite.srcOut - composite.srcIn != durationUs) {
        QFile::remove(path);
        setLastMessage(tr("The composite clip was trimmed while flattening; try again"),
                       QStringLiteral("warning"));
        return;
    }
    const drift::Project before = m_project.detachedCopy();
    const drift::MediaAsset *compositeAsset = m_project.asset(composite.assetId);

    drift::MediaAsset asset;
    asset.kind = drift::MediaKind::Video;
    asset.path = path;
    asset.name = tr("%1 (flattened)").arg(name);
    asset.durationUs = durationUs;
    asset.width = m_project.width();
    asset.height = m_project.height();
    asset.fps = m_project.fps();
    asset.hasAudio = true;
    asset.hasAudioKnown = true;
    asset.frameRateKnown = true;
    asset.folderId = compositeAsset ? compositeAsset->folderId : m_bin->currentFolderId();
    const QString assetId = m_project.addAsset(asset);

    // The file starts where the clip's source range did, so every other property of the clip —
    // effects, transform, fades, the A/V link — carries over unchanged.
    const auto rebase = [&](drift::Clip &clip) {
        clip.assetId = assetId;
        clip.path = path;
        clip.sequenceId.clear();
        clip.srcOut -= clip.srcIn;
        clip.srcIn = 0;
    };
    const QString linkId = composite.linkId;
    for (drift::Track &track : m_project.tracks()) {
        for (drift::Clip &clip : track.clips) {
            if (clip.id == clipId) {
                clip.type = drift::ClipType::Video;
                rebase(clip);
            } else if (!linkId.isEmpty() && clip.linkId == linkId && clip.sequenceId == sequenceId) {
                rebase(clip);
            }
        }
    }

    if (m_assetLibrary) {
        m_assetLibrary->syncToProject();
        m_assetLibrary->ensureMedia(m_assetLibrary->indexOfId(assetId));
    }
    pushProjectEdit(before, tr("Composite flattened"));
    finishEdit(tr("Composite flattened"));
    setLastMessage(tr("Composite flattened"));
}

void AppController::reconcileSequenceTabs()
{
    QStringList &tabs = m_project.openSequenceTabs();
    tabs.erase(std::remove_if(tabs.begin(), tabs.end(),
                              [this](const QString &id) { return !m_project.hasSequence(id); }),
               tabs.end());
    const QString active = m_project.activeSequenceId();
    if (!active.isEmpty() && !tabs.contains(active))
        tabs.append(active);
    emit sequenceTabsChanged();
}

void AppController::pruneOrphanSequences()
{
    QSet<QString> referenced;
    for (const drift::MediaAsset &asset : m_project.assets()) {
        if (asset.kind == drift::MediaKind::Composite)
            referenced.insert(asset.sequenceId);
    }
    m_project.forEachTrackList([&referenced](const QList<drift::Track> &tracks) {
        for (const drift::Track &track : tracks) {
            for (const drift::Clip &clip : track.clips) {
                if (clip.mask.isSequence())
                    referenced.insert(clip.mask.sequenceId);
            }
        }
    });
    const QString active = m_project.activeSequenceId();
    bool changed = false;
    for (const QString &id : m_project.sequenceIds()) {
        if (referenced.contains(id))
            continue;
        if (id == active) {
            clearSelection();
            m_project.activateSequence(QString());
            // No revision bump here: every caller bumps it (or finishEdit does) once pushProjectEdit
            // has accepted the edit, and a refused removal must not move it.
            notifyTracksChanged();
        }
        m_project.removeSequence(id);
        changed = true;
    }
    if (changed)
        emit sequenceTabsChanged();
}

// pushProjectEdit put m_project back after a lock refusal, but a bin removal had already told
// the bin model and the timeline tabs that rows and sequences went away. Resync them from the
// restored project. Not syncAfterProjectSwap: that marks the project dirty and restores the
// selection from an undo snapshot, and nothing changed here.
void AppController::resyncAfterLockRefusal(const QString &message)
{
    m_editRefusedByLock = false;
    if (m_assetLibrary)
        m_assetLibrary->syncToProject();
    m_bin->folderModel()->syncToProject();
    normalizeSelection();
    notifyTracksChanged();
    notifySelectionChanged();
    emit sequenceTabsChanged();
    setLastMessage(message, QStringLiteral("warning"));
}

void AppController::syncCompositeAssetDurations()
{
    bool changed = false;
    for (drift::MediaAsset &asset : m_project.assets()) {
        if (asset.kind != drift::MediaKind::Composite)
            continue;
        const drift::TimeUs durationUs = m_project.sequenceDurationUs(asset.sequenceId);
        if (asset.durationUs != durationUs) {
            asset.durationUs = durationUs;
            changed = true;
        }
    }
    if (changed && m_assetLibrary)
        m_assetLibrary->syncToProject();
}

void AppController::separateAllAudioTracks(int trackIndex, int clipIndex)
{
    if (!isValidClipIndex(trackIndex, clipIndex))
        return;

    const drift::Project before = m_project;
    drift::Clip &clip = m_project.tracks()[trackIndex].clips[clipIndex];
    if (clip.type != drift::ClipType::Video)
        return;
    const QString videoId = clip.id;

    if (!detachAllAudioTracksFromVideo(
            m_project,
            m_assetLibrary,
            trackIndex,
            clipIndex))
        return;

    // New companion tracks can shift the original indexes, so resolve by id.
    if (findClipById(m_project, videoId, &trackIndex, &clipIndex)) {
        m_selectedTrack = trackIndex;
        m_selectedClip = clipIndex;
        m_selection = selectionWithLinkedPartners(m_project, trackIndex, clipIndex);
    }
    pushProjectEdit(before, tr("All audio tracks separated"));
    finishEdit(tr("All audio tracks separated"));
}

void AppController::separateAllAudioTracksFromSelection()
{
    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));
    if (pairs.isEmpty())
        return;

    QStringList videoIds;
    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second))
            continue;
        const drift::Clip &clip = m_project.tracks().at(pair.first).clips.at(pair.second);
        if (clip.type == drift::ClipType::Video)
            videoIds.append(clip.id);
    }
    QString selectedId;
    if (isValidClipIndex(m_selectedTrack, m_selectedClip))
        selectedId = m_project.tracks().at(m_selectedTrack).clips.at(m_selectedClip).id;

    const drift::Project before = m_project;
    bool changed = false;
    QSet<QString> detachedVideoIds;
    for (const QString &videoId : videoIds) {
        if (detachedVideoIds.contains(videoId))
            continue;
        int trackIndex = -1;
        int clipIndex = -1;
        if (!findClipById(m_project, videoId, &trackIndex, &clipIndex))
            continue;
        if (detachAllAudioTracksFromVideo(
                m_project,
                m_assetLibrary,
                trackIndex,
                clipIndex)) {
            detachedVideoIds.insert(videoId);
            changed = true;
        }
    }

    if (!changed)
        return;

    if (!selectedId.isEmpty()
        && findClipById(m_project, selectedId, &m_selectedTrack, &m_selectedClip))
        m_selection = selectionWithLinkedPartners(m_project, m_selectedTrack, m_selectedClip);

    pushProjectEdit(before, tr("All audio tracks separated"));
    finishEdit(tr("All audio tracks separated"));
}

QList<AudioStreamView> AppController::clipAudioStreams(int trackIndex, int clipIndex) const
{
    if (!isValidClipIndex(trackIndex, clipIndex))
        return {};

    const drift::Clip &clip = m_project.tracks().at(trackIndex).clips.at(clipIndex);
    if (clip.path.isEmpty())
        return {};

    const QList<StreamInfo> streams = cachedAudioStreams(clip.path);
    QList<AudioStreamView> out;
    for (int i = 0; i < streams.size(); ++i) {
        const StreamInfo &s = streams.at(i);
        QString label;
        if (!s.title.isEmpty()) {
            label = QStringLiteral("Track %1: %2 (%3 ch, %4 Hz)")
                        .arg(i + 1)
                        .arg(s.title)
                        .arg(s.channels)
                        .arg(s.sampleRate);
        } else {
            label = QStringLiteral("Track %1: %2 ch, %3 Hz (%4)")
                        .arg(i + 1)
                        .arg(s.channels)
                        .arg(s.sampleRate)
                        .arg(s.codecName);
        }
        if (!s.language.isEmpty())
            label += QStringLiteral(" [%1]").arg(s.language);

        out.append({i, s.streamIndex, label, s.title, s.language, s.codecName, s.channels, s.sampleRate});
    }
    return out;
}

int AppController::clipAudioStreamCount(int trackIndex, int clipIndex) const
{
    if (!isValidClipIndex(trackIndex, clipIndex))
        return 0;
    const drift::Clip &clip = m_project.tracks().at(trackIndex).clips.at(clipIndex);
    if (clip.path.isEmpty())
        return 0;
    return cachedAudioStreams(clip.path).size();
}

void AppController::setClipAudioStreamIndex(int trackIndex, int clipIndex, int streamIndex)
{
    if (!isValidClipIndex(trackIndex, clipIndex) || streamIndex < 0)
        return;

    const drift::Project before = m_project;
    drift::Clip &clip = m_project.tracks()[trackIndex].clips[clipIndex];
    if (clip.audioStreamIndex == streamIndex)
        return;

    clip.audioStreamIndex = streamIndex;
    pushProjectEdit(before, tr("Change audio track"));
    finishEdit(tr("Change audio track"));
}

void AppController::unlinkSelectedClips()
{
    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));
    if (pairs.isEmpty())
        return;

    const drift::Project before = m_project;
    bool changed = false;
    QSet<QString> clearedLinkIds;
    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second))
            continue;

        // A copy: clearing the clip's own linkId mid-loop would stop later partners matching.
        const QString linkId = m_project.tracks().at(pair.first).clips.at(pair.second).linkId;
        if (linkId.isEmpty() || clearedLinkIds.contains(linkId))
            continue;

        clearedLinkIds.insert(linkId);
        for (drift::Track &track : m_project.tracks()) {
            for (drift::Clip &candidate : track.clips) {
                if (candidate.linkId == linkId) {
                    candidate.linkId.clear();
                    candidate.linkLoose = false;
                }
            }
        }
        changed = true;
    }

    if (!changed)
        return;

    if (m_selectedTrack >= 0 && m_selectedClip >= 0)
        m_selection = {qMakePair(m_selectedTrack, m_selectedClip)};

    pushProjectEdit(before, tr("Clips unlinked"));
    finishEdit(tr("Audio unlinked"));
}

bool AppController::canLinkSelection() const
{
    // Two or more selected clips, none of them already part of a link.
    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));

    int valid = 0;
    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second))
            continue;
        if (!m_project.tracks().at(pair.first).clips.at(pair.second).linkId.isEmpty())
            return false;
        ++valid;
    }
    return valid >= 2;
}

void AppController::linkSelectedClips()
{
    if (!canLinkSelection())
        return;

    QList<QPair<int, int>> pairs = m_selection;
    if (pairs.isEmpty() && m_selectedTrack >= 0 && m_selectedClip >= 0)
        pairs.append(qMakePair(m_selectedTrack, m_selectedClip));

    const drift::Project before = m_project;
    const QString linkId = newClipId();
    for (const QPair<int, int> &pair : pairs) {
        if (!isValidClipIndex(pair.first, pair.second))
            continue;
        drift::Clip &clip = m_project.tracks()[pair.first].clips[pair.second];
        clip.linkId = linkId;
        // Manually linked clips usually come from different media, so the link is loose: it
        // never copies one clip's duration, trim or speed onto the other.
        clip.linkLoose = true;
    }

    pushProjectEdit(before, tr("Clips linked"));
    finishEdit(tr("Clips linked"));
}

void AppController::setClipFade(int trackIndex, int clipIndex, double fadeInSeconds, double fadeOutSeconds)
{
    if (trackIndex < 0 || trackIndex >= m_project.tracks().size())
        return;

    drift::Track &track = m_project.tracks()[trackIndex];
    if (clipIndex < 0 || clipIndex >= track.clips.size())
        return;

    drift::Clip &clip = track.clips[clipIndex];
    drift::TimeUs fin = qMax<drift::TimeUs>(0, drift::secondsToUs(fadeInSeconds));
    drift::TimeUs fout = qMax<drift::TimeUs>(0, drift::secondsToUs(fadeOutSeconds));
    fin = qMin(fin, clip.timelineDuration);
    fout = qMin(fout, clip.timelineDuration - fin);
    if (clip.fadeInUs == fin && clip.fadeOutUs == fout)
        return;

    const drift::Project before = m_project;
    // First fade on an audio clip defaults to equal-power (constant loudness).
    const bool hadFade = clip.fadeInUs > 0 || clip.fadeOutUs > 0;
    if (!hadFade && (fin > 0 || fout > 0) && clip.type == drift::ClipType::Audio) {
        clip.fadeInCurve = drift::FadeCurve::EqualPower;
        clip.fadeOutCurve = drift::FadeCurve::EqualPower;
    }
    clip.fadeInUs = fin;
    clip.fadeOutUs = fout;

    syncLinkedPartnersFrom(m_project, clip);
    pushProjectEdit(before, tr("Fade updated"));
    finishEdit(tr("Fade updated"));
}

void AppController::setClipFadeCurve(int trackIndex, int clipIndex, const QString &edge,
                                     const QString &curve, const QVariantList &handles)
{
    if (trackIndex < 0 || trackIndex >= m_project.tracks().size())
        return;

    drift::Track &track = m_project.tracks()[trackIndex];
    if (clipIndex < 0 || clipIndex >= track.clips.size())
        return;

    const bool both = edge == QLatin1String("both");
    const bool editIn = both || edge == QLatin1String("in");
    const bool editOut = both || edge == QLatin1String("out");
    if (!editIn && !editOut)
        return;

    drift::Clip &clip = track.clips[clipIndex];
    const drift::FadeCurve newCurve = drift::fadeCurveFromString(curve);
    const bool bezier = newCurve == drift::FadeCurve::Bezier;

    const auto nextFor = [&](drift::FadeCurve &edgeCurve, drift::FadeShape &edgeShape) {
        drift::FadeShape next = bezier ? shapeWithHandles(edgeShape, handles, true) : edgeShape;
        if (edgeCurve == newCurve && (newCurve != drift::FadeCurve::Custom || !edgeShape.isEmpty())
            && (!bezier || sameHandles(next, edgeShape)))
            return false;
        edgeCurve = newCurve;
        if (newCurve == drift::FadeCurve::Custom && edgeShape.isEmpty())
            edgeShape = drift::FadeShape::smoothPreset();
        else if (bezier)
            edgeShape = next;
        return true;
    };

    const drift::Project before = m_project;
    bool changed = false;
    if (editIn)
        changed = nextFor(clip.fadeInCurve, clip.fadeInShape) || changed;
    if (editOut)
        changed = nextFor(clip.fadeOutCurve, clip.fadeOutShape) || changed;
    if (!changed)
        return;

    syncLinkedPartnersFrom(m_project, clip);
    pushProjectEdit(before, tr("Fade curve changed"));
    finishEdit(tr("Fade curve updated"));
}

void AppController::setClipAnimation(int trackIndex, int clipIndex, const QString &which,
                                     const QVariantMap &patch)
{
    if (trackIndex < 0 || trackIndex >= m_project.tracks().size())
        return;
    drift::Track &track = m_project.tracks()[trackIndex];
    if (clipIndex < 0 || clipIndex >= track.clips.size())
        return;

    const drift::Clip &clip = track.clips.at(clipIndex);
    if (clip.type == drift::ClipType::Audio || clip.type == drift::ClipType::Subtitle)
        return;
    if (patch.isEmpty())
        return;

    const bool isIn = which == QLatin1String("animIn");
    const bool isOut = which == QLatin1String("animOut");
    if (!isIn && !isOut)
        return;

    if (patch.value(QStringLiteral("kind")).toString() == QLatin1String("fade")) {
        applyClipAnimationPreset(trackIndex, clipIndex, which, QStringLiteral("fade"));
        return;
    }

    drift::ClipAnimation next = isIn ? clip.animIn : clip.animOut;
    if (patch.contains(QStringLiteral("kind"))) {
        const QString previousKind = next.kindId;
        next.kindId = patch.value(QStringLiteral("kind")).toString();
        if (next.kindId == QLatin1String("none"))
            next.kindId.clear();
        const AnimationPresetEntry *pkg = animationDefForId(next.kindId);
        if (pkg && next.kindId != previousKind && !patch.contains(QStringLiteral("duration")))
            next.durationUs = qint64(pkg->defaultDurationMs) * 1000;
    }
    if (patch.contains(QStringLiteral("duration")))
        next.durationUs =
            drift::secondsToUs(qBound(0.0, patch.value(QStringLiteral("duration")).toDouble(), 10.0));
    if (patch.contains(QStringLiteral("curve"))) {
        next.curve = drift::fadeCurveFromString(patch.value(QStringLiteral("curve")).toString());
        if (next.curve == drift::FadeCurve::Custom && next.shape.isEmpty())
            next.shape = drift::FadeShape::smoothPreset();
    } else if (patch.contains(QStringLiteral("ease"))) {
        next.curve = drift::clipAnimEaseToCurve(
            drift::clipAnimEaseFromString(patch.value(QStringLiteral("ease")).toString()));
    }

    if (next.curve == drift::FadeCurve::Bezier) {
        const QVariantList handles = patch.value(QStringLiteral("handles")).toList();
        next.shape = shapeWithHandles(next.shape, handles, true);
    }

    if (!next.isNone() && next.durationUs <= 0)
        next.durationUs = 500000;
    next.durationUs = qMin(next.durationUs, clip.timelineDuration);

    const drift::ClipAnimation &current = isIn ? clip.animIn : clip.animOut;
    if (next.kindId == current.kindId && next.durationUs == current.durationUs
        && next.curve == current.curve
        && (next.curve != drift::FadeCurve::Bezier || sameHandles(next.shape, current.shape)))
        return;

    const drift::Project before = m_project;
    drift::Clip &mutableClip = m_project.tracks()[trackIndex].clips[clipIndex];
    if (isIn)
        mutableClip.animIn = next;
    else
        mutableClip.animOut = next;

    pushProjectEdit(before, tr("Clip animation changed"));
    finishEdit(tr("Clip animation updated"));
}

QList<drift::ClipAnimationKindView> AppController::clipAnimationKinds() const
{
    QList<drift::ClipAnimationKindView> out;
    for (const drift::ClipAnimationKindInfo &info : drift::clipAnimationKinds())
        out.append({info.id, QCoreApplication::translate("ClipAnimation", info.label), {},
                    {QStringLiteral("in"), QStringLiteral("out")}, false});
    for (const AnimationPresetEntry &entry : animationCatalog()) {
        if (!entry.directions.contains(QLatin1String("in")) && !entry.directions.contains(QLatin1String("out")))
            continue;
        out.append({entry.meta.id, entry.meta.displayName, entry.meta.category, entry.directions, true});
    }
    return out;
}

void AppController::applyClipAnimationPreset(int trackIndex, int clipIndex, const QString &which,
                                             const QString &kind)
{
    if (trackIndex < 0 || trackIndex >= m_project.tracks().size())
        return;
    drift::Track &track = m_project.tracks()[trackIndex];
    if (clipIndex < 0 || clipIndex >= track.clips.size())
        return;

    const bool both = which == QLatin1String("both");
    const bool editIn = both || which == QLatin1String("animIn");
    const bool editOut = both || which == QLatin1String("animOut");
    if (!editIn && !editOut)
        return;

    drift::Clip &clip = track.clips[clipIndex];
    if (clip.type == drift::ClipType::Subtitle)
        return;
    const bool visual = clip.type != drift::ClipType::Audio;
    const bool none = kind == QLatin1String("none") || kind.isEmpty();
    const bool fade = kind == QLatin1String("fade");
    if (!none && !fade && !visual)
        return;

    const drift::Project before = m_project;
    const auto apply = [&](drift::ClipAnimation &anim, drift::TimeUs &fadeUs, drift::FadeCurve &fadeCurve,
                           drift::FadeShape &fadeShape) {
        if (none) {
            anim = drift::ClipAnimation{};
            fadeUs = 0;
        } else if (fade) {
            anim = drift::ClipAnimation{};
            if (fadeUs <= 0)
                fadeUs = 500000;
        } else {
            if (anim.isNone() || anim.durationUs <= 0)
                anim.durationUs = 500000;
            if (const AnimationPresetEntry *pkg = animationDefForId(kind); pkg && anim.kindId != kind)
                anim.durationUs = qint64(pkg->defaultDurationMs) * 1000;
            anim.kindId = kind;
            anim.durationUs = qMin(anim.durationUs, clip.timelineDuration);
            if (fadeUs <= 0) {
                fadeUs = anim.durationUs;
                fadeCurve = anim.curve;
                fadeShape = anim.shape;
            }
        }
    };
    if (editIn)
        apply(clip.animIn, clip.fadeInUs, clip.fadeInCurve, clip.fadeInShape);
    if (editOut)
        apply(clip.animOut, clip.fadeOutUs, clip.fadeOutCurve, clip.fadeOutShape);
    clip.fadeInUs = qMin(clip.fadeInUs, clip.timelineDuration);
    clip.fadeOutUs = qMin(clip.fadeOutUs, clip.timelineDuration - clip.fadeInUs);

    if (drift::json::write(clip) == drift::json::write(before.tracks()[trackIndex].clips[clipIndex]))
        return;

    syncLinkedPartnersFrom(m_project, clip);
    pushProjectEdit(before, tr("Clip animation changed"));
    finishEdit(tr("Clip animation updated"));
}
