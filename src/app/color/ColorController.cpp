#include "app/color/ColorController.h"

#include "app/color/LookThumbnailService.h"
#include "app/color/ScopesController.h"
#include "app/editor/AppController.h"
#include "app/mcp/McpDetail.h"
#include "core/effects/Effect.h"
#include "core/project/Project.h"
#include "core/storage/StorageManager.h"
#include "engine/color/CubeLut.h"
#include "engine/decode/probe/MediaProbe.h"
#include "engine/gpu/effects/LookupTextures.h"
#include "engine/packages/effects/EffectCatalog.h"
#include "engine/packages/looks/LookCatalog.h"
#include "engine/packages/looks/LookImport.h"
#include "engine/platform/AndroidUri.h"
#include "playback/PlaybackEngine.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QSet>
#include <QStringList>
#include <QtConcurrent>

#include <cmath>
#include <memory>
#include <optional>

namespace {

const QString kGradeId = QStringLiteral("color.grade");
const QStringList kFinishingIds = {
    QStringLiteral("film_grain"),
    QStringLiteral("bloom_glow"),
    QStringLiteral("chromatic_aberration"),
    QStringLiteral("stylize.vignette"),
    QStringLiteral("halation"),
};

bool isVisualClip(const drift::Clip &clip)
{
    switch (clip.type) {
    case drift::ClipType::Video:
    case drift::ClipType::Image:
    case drift::ClipType::Text:
    case drift::ClipType::Shape:
    case drift::ClipType::Vector:
    case drift::ClipType::Model3d:
    case drift::ClipType::Pdf:
    case drift::ClipType::Procedural:
    case drift::ClipType::Generator:
    case drift::ClipType::Composite:
        return true;
    default:
        return false;
    }
}

bool isGradable(const drift::Clip &clip)
{
    if (clip.type == drift::ClipType::Adjustment)
        return clip.adjustmentKind == drift::AdjustmentKind::VideoEffects;
    return isVisualClip(clip);
}

int effectIndexOf(const drift::Clip *host, const QString &catalogId)
{
    if (!host)
        return -1;
    for (int i = 0; i < host->effects.size(); ++i) {
        if (host->effects.at(i).catalogId == catalogId)
            return i;
    }
    return -1;
}

bool keyed(const drift::Effect &effect, const QString &trackKey)
{
    const auto it = effect.paramKeyframes.constFind(trackKey);
    return it != effect.paramKeyframes.constEnd() && !it->isEmpty();
}

QStringList animatedKeysOf(const drift::Effect *effect, const EffectPresetEntry &def)
{
    QStringList keys;
    if (!effect)
        return keys;
    for (const drift::EffectParamSpec &spec : def.meta.parameters) {
        const bool animated = spec.isVec2()
                                  ? keyed(*effect, spec.key + QStringLiteral(".x"))
                                        || keyed(*effect, spec.key + QStringLiteral(".y"))
                                  : keyed(*effect, spec.key);
        if (animated)
            keys.append(spec.key);
    }
    return keys;
}

QVariantMap paramValuesOf(const drift::Effect *effect, const EffectPresetEntry &def, drift::TimeUs clipTimeUs)
{
    QVariantMap values;
    for (const drift::EffectParamSpec &spec : def.meta.parameters) {
        if (spec.isVec2()) {
            const QVariant vx = effect ? effect->valueAt(spec.key + QStringLiteral(".x"), clipTimeUs) : QVariant();
            const QVariant vy = effect ? effect->valueAt(spec.key + QStringLiteral(".y"), clipTimeUs) : QVariant();
            values.insert(spec.key, QVariantList{vx.isValid() ? vx.toDouble() : spec.defaultX,
                                                 vy.isValid() ? vy.toDouble() : spec.defaultY});
        } else {
            const QVariant value = effect ? effect->valueAt(spec.key, clipTimeUs) : QVariant();
            values.insert(spec.key, value.isValid() ? value : spec.defaultVariant());
        }
    }
    return values;
}

bool paramModified(const drift::EffectParamSpec &spec, const QVariant &value)
{
    if (spec.type == drift::EffectParamType::Curve) {
        return !drift::curveIsIdentity(
            drift::parseCurvePoints(value.toString(), spec.curveMode == QLatin1String("hue")),
            spec.curveMode == QLatin1String("hue"));
    }
    if (spec.isVec2()) {
        const QVariantList v = value.toList();
        return v.size() == 2 && (std::abs(v.at(0).toDouble() - spec.defaultX) > 1e-6
                                 || std::abs(v.at(1).toDouble() - spec.defaultY) > 1e-6);
    }
    if (spec.isText())
        return value.toString() != spec.defaultVariant().toString();
    return std::abs(value.toDouble() - spec.defaultVariant().toDouble()) > 1e-6;
}

// The groups holding a param off its default, and the HSL bands ("Red", "Orange", ...) among them.
// A param map as the keyed entries ColorTarget::param looks up.
QList<drift::KeyValueEntry> keyValuesOf(const QVariantMap &values)
{
    QList<drift::KeyValueEntry> out;
    for (auto it = values.cbegin(); it != values.cend(); ++it)
        out.append({it.key(), it.value()});
    return out;
}

void modifiedOf(const EffectPresetEntry &def, const QVariantMap &params, QStringList *groups, QStringList *hslBands)
{
    for (const drift::EffectParamSpec &spec : def.meta.parameters) {
        if (spec.group.isEmpty() || !paramModified(spec, params.value(spec.key)))
            continue;
        if (!groups->contains(spec.group))
            groups->append(spec.group);
        if (spec.group == QLatin1String("HSL") && spec.key.startsWith(QLatin1String("hsl"))) {
            const QString band = spec.key.mid(3, spec.key.size() - 6);
            if (!hslBands->contains(band))
                hslBands->append(band);
        }
    }
}

bool isStandaloneAdjustmentTrack(const drift::Track &track)
{
    return track.isAdjustment() && !track.isAdjustmentLane() && !track.isTransformLayer()
           && !track.isLightLayer();
}

bool isGradeTarget(const drift::Clip &clip)
{
    switch (clip.type) {
    case drift::ClipType::Video:
    case drift::ClipType::Image:
    case drift::ClipType::Composite:
    case drift::ClipType::Pdf:
    case drift::ClipType::Procedural:
    case drift::ClipType::Generator:
    case drift::ClipType::Model3d:
        return true;
    default:
        return false;
    }
}

const drift::Clip *standaloneGradeOverlapping(const drift::Project &project, drift::TimeUs start, drift::TimeUs end)
{
    for (const drift::Track &track : project.tracks()) {
        if (!isStandaloneAdjustmentTrack(track))
            continue;
        for (const drift::Clip &clip : track.clips) {
            if (clip.type == drift::ClipType::Adjustment && clip.adjustmentKind == drift::AdjustmentKind::VideoEffects
                && clip.timelineStart < end && clip.timelineEnd() > start
                && effectIndexOf(&clip, kGradeId) >= 0)
                return &clip;
        }
    }
    return nullptr;
}

drift::Effect effectFromCatalog(const EffectPresetEntry &def)
{
    drift::Effect effect;
    effect.name = def.filterName;
    effect.catalogId = def.meta.id;
    for (auto it = def.fixedParams.constBegin(); it != def.fixedParams.constEnd(); ++it)
        effect.parameters.insert(it.key(), it.value());
    for (const drift::EffectParamSpec &p : def.meta.parameters)
        p.insertDefault(effect.parameters);
    return effect;
}

} // namespace

ColorController::ColorController(AppController *app, QObject *parent)
    : QObject(parent)
    , m_app(app)
{
    // Runs on the GUI thread at render time, so the copy is taken from the live project.
    m_thumbs = new LookThumbnailService([app]() { return app->m_project.detachedCopy(); }, this);
    m_scopes = new ScopesController(app, this);
    connect(m_thumbs, &LookThumbnailService::thumbnailsReady, this, [this](int serial) {
        m_thumbnailSerial = serial;
        emit thumbnailSerialChanged();
    });
    connect(app, &AppController::selectedClipDataChanged, this, &ColorController::refreshTarget);
    connect(app, &AppController::tracksChanged, this, &ColorController::refreshTarget);
    connect(app, &AppController::undoStackChanged, this, &ColorController::refreshTarget);
    connect(app, &AppController::inspectorPlayheadChanged, this, [this]() {
        if (m_targetAnimated)
            publishTarget();
    });
    connect(app, &AppController::playheadSecondsChanged, this, [this]() {
        if (m_thumbnailsActive && !m_app->playing())
            requestThumbnails();
    });
    rebuildLooks();
    refreshTarget();
}

// ---- Lookup ------------------------------------------------------------------------------

bool ColorController::locate(const QString &clipId, int *trackIndex, int *clipIndex) const
{
    return !clipId.isEmpty()
           && drift::mcpdetail::findClipById(m_app->m_project, clipId, trackIndex, clipIndex);
}

QString ColorController::hostIdFor(const QString &clipId) const
{
    int t = -1;
    int c = -1;
    if (!locate(clipId, &t, &c))
        return {};
    const drift::Clip *host = m_app->effectHostClip(t, c, drift::AdjustmentKind::VideoEffects);
    return host ? host->id : QString();
}

ColorTarget ColorController::buildTarget() const
{
    int t = -1;
    int c = -1;
    const bool found = locate(m_sourceClipId, &t, &c);
    const drift::Clip *source = found ? &m_app->m_project.tracks().at(t).clips.at(c) : nullptr;
    const bool gradable = source && isGradable(*source);
    const drift::Clip *host = gradable ? m_app->effectHostClip(t, c, drift::AdjustmentKind::VideoEffects) : nullptr;
    const int gradeIndex = effectIndexOf(host, kGradeId);
    const drift::Effect *grade = gradeIndex >= 0 ? &host->effects.at(gradeIndex) : nullptr;

    const drift::TimeUs relUs = host ? qMax<drift::TimeUs>(0, m_app->playheadUs() - host->timelineStart) : 0;
    const bool standalone = source && source->type == drift::ClipType::Adjustment;
    const drift::Clip *timelineGrade = nullptr;
    if (source && !standalone)
        timelineGrade = standaloneGradeOverlapping(m_app->m_project, source->timelineStart, source->timelineEnd());

    ColorTarget out;
    out.hasTarget = gradable;
    out.selectionCount = m_app->selectionCount();
    out.canApplyToAll = gradable && !standalone;
    out.timelineGradeId = timelineGrade ? timelineGrade->id : QString();
    out.timelineGradeName = timelineGrade ? timelineGrade->name : QString();
    out.gradeEnabled = grade ? grade->enabled : true;
    out.label = source ? source->name : QString();
    out.sourceClipId = m_sourceClipId;
    out.hasGrade = grade != nullptr;
    out.gradeIndex = gradeIndex;
    if (const EffectPresetEntry *def = effectDefForId(kGradeId)) {
        const QVariantMap params = paramValuesOf(grade, *def, relUs);
        out.params = keyValuesOf(params);
        out.animatedKeys = animatedKeysOf(grade, *def);
        modifiedOf(*def, params, &out.modifiedGroups, &out.modifiedHslBands);
        const QString lookId = params.value(QStringLiteral("look")).toString();
        const std::optional<drift::LookEntry> look = lookId.isEmpty() ? std::nullopt : drift::lookForId(lookId);
        out.lookMissing = !lookId.isEmpty() && !look;
        out.lookLabel = lookId.isEmpty() ? tr("None") : look ? look->label : tr("Missing LUT");
    }

    for (const QString &id : kFinishingIds) {
        const EffectPresetEntry *def = effectDefForId(id);
        if (!def)
            continue;
        const int index = effectIndexOf(host, id);
        const drift::Effect *effect = index >= 0 ? &host->effects.at(index) : nullptr;
        ColorTargetFinishing entry;
        entry.id = id;
        entry.label = def->meta.displayName;
        entry.present = effect != nullptr;
        entry.index = index;
        entry.enabled = effect ? effect->enabled : false;
        entry.params = keyValuesOf(paramValuesOf(effect, *def, relUs));
        entry.animatedKeys = animatedKeysOf(effect, *def);
        out.finishing.append(entry);
    }
    return out;
}

void ColorController::refreshTarget()
{
    QString selected;
    const drift::Project &project = m_app->m_project;
    if (m_app->m_selectedTrack >= 0 && m_app->m_selectedTrack < project.tracks().size()) {
        const drift::Track &track = project.tracks().at(m_app->m_selectedTrack);
        if (m_app->m_selectedClip >= 0 && m_app->m_selectedClip < track.clips.size())
            selected = track.clips.at(m_app->m_selectedClip).id;
    }
    m_sourceClipId = selected;

    publishTarget();
    warmLook(m_target.param(QStringLiteral("look")).toString());
    applyBypass();
    requestThumbnails();
}

void ColorController::publishTarget()
{
    ColorTarget next = buildTarget();
    bool animated = !next.animatedKeys.isEmpty();
    for (const ColorTargetFinishing &entry : next.finishing)
        animated = animated || !entry.animatedKeys.isEmpty();
    m_targetAnimated = animated;
    if (next != m_target) {
        m_target = next;
        emit targetChanged();
    }
}

void ColorController::rebuildLooks()
{
    QList<ColorLookEntry> list;
    list.append({QString(), tr("None"), QString(), false});
    for (const drift::LookEntry &look : drift::lookCatalog())
        list.append({look.id, look.label, look.category, look.userInstalled});
    m_looks = list;
    emit looksChanged();
    publishTarget();
}

// ---- Edits -------------------------------------------------------------------------------

bool ColorController::editTarget(int *trackIndex, int *clipIndex) const
{
    return m_editEffectIndex >= 0 && locate(m_editHostId, trackIndex, clipIndex);
}

bool ColorController::editKeyed(const QString &trackKey) const
{
    int t = -1;
    int c = -1;
    if (!editTarget(&t, &c))
        return false;
    const drift::Clip &host = m_app->m_project.tracks().at(t).clips.at(c);
    return m_editEffectIndex < host.effects.size()
           && keyed(host.effects.at(m_editEffectIndex), trackKey);
}

void ColorController::writeParam(const QString &key, double v)
{
    int t = -1;
    int c = -1;
    if (!editTarget(&t, &c))
        return;
    if (editKeyed(key)) {
        m_app->previewSetClipKeyframe(t, c, QStringLiteral("fx.%1.%2").arg(m_editEffectIndex).arg(key),
                                      m_app->playheadSeconds(), v);
        return;
    }
    m_app->previewSetEffectParam(t, c, m_editEffectIndex, key, v);
}

void ColorController::writeVec2(const QString &key, double x, double y)
{
    int t = -1;
    int c = -1;
    if (!editTarget(&t, &c))
        return;
    if (editKeyed(key + QStringLiteral(".x")) || editKeyed(key + QStringLiteral(".y"))) {
        const double at = m_app->playheadSeconds();
        m_app->previewSetClipKeyframe(t, c, QStringLiteral("fx.%1.%2.x").arg(m_editEffectIndex).arg(key), at, x);
        m_app->previewSetClipKeyframe(t, c, QStringLiteral("fx.%1.%2.y").arg(m_editEffectIndex).arg(key), at, y);
        return;
    }
    m_app->previewSetEffectVec2Param(t, c, m_editEffectIndex, key, x, y);
}

void ColorController::writeText(const QString &key, const QString &value)
{
    int t = -1;
    int c = -1;
    if (editTarget(&t, &c))
        m_app->previewSetEffectTextParam(t, c, m_editEffectIndex, key, value);
}

void ColorController::beginEdit(const QString &label)
{
    if (m_editing)
        return;
    int t = -1;
    int c = -1;
    if (!locate(m_sourceClipId, &t, &c) || !isGradable(m_app->m_project.tracks().at(t).clips.at(c)))
        return;
    const EffectPresetEntry *def = effectDefForId(kGradeId);
    if (!def)
        return;

    // Begin before anything is created: beginPreviewDrag snapshots the project now, and creating
    // the host inserts a track, so this makes the grade's creation part of the same undo step.
    m_app->beginPreviewDrag(label);
    if (!locate(m_sourceClipId, &t, &c)) {
        m_app->cancelPreviewDrag();
        return;
    }
    const drift::ClipRef ref = m_app->effectHostRef(t, c, drift::AdjustmentKind::VideoEffects, /*create=*/true);
    if (ref.trackIndex < 0) {
        m_app->cancelPreviewDrag();
        return;
    }
    drift::Clip &host = m_app->m_project.tracks()[ref.trackIndex].clips[ref.clipIndex];
    int index = effectIndexOf(&host, kGradeId);
    const bool created = index < 0;
    if (created) {
        host.effects.append(effectFromCatalog(*def));
        index = host.effects.size() - 1;
    }

    m_editing = true;
    m_editHostId = host.id;
    m_editCatalogId = kGradeId;
    m_editEffectIndex = index;
    if (created) {
        // A drag that writes nothing commits nothing, so the grade created above would be left
        // with no undo step. Writing back the value it already has marks the drag as dirty.
        writeParam(QStringLiteral("exposure"), host.effects.at(index).parameters.value(QStringLiteral("exposure")).toDouble());
    }
}

void ColorController::beginFinishingEdit(const QString &id, const QString &label)
{
    if (m_editing)
        return;
    int t = -1;
    int c = -1;
    if (!locate(m_sourceClipId, &t, &c))
        return;
    const drift::Clip *host = m_app->effectHostClip(t, c, drift::AdjustmentKind::VideoEffects);
    const int index = effectIndexOf(host, id);
    if (index < 0)
        return;
    const QString hostId = host->id;

    m_app->beginPreviewDrag(label);
    m_editing = true;
    m_editHostId = hostId;
    m_editCatalogId = id;
    m_editEffectIndex = index;
}

void ColorController::commitEdit()
{
    if (!m_editing)
        return;
    m_editing = false;
    m_editHostId.clear();
    m_editCatalogId.clear();
    m_editEffectIndex = -1;
    m_app->commitPreviewDrag();
    requestThumbnails();
}

void ColorController::cancelEdit()
{
    if (!m_editing)
        return;
    m_editing = false;
    m_editHostId.clear();
    m_editCatalogId.clear();
    m_editEffectIndex = -1;
    m_app->cancelPreviewDrag();
}

void ColorController::setParam(const QString &key, double v)
{
    const bool implicit = !m_editing;
    if (implicit)
        beginEdit(tr("Adjust color"));
    writeParam(key, v);
    if (implicit)
        commitEdit();
}

void ColorController::setVec2(const QString &key, double x, double y)
{
    const bool implicit = !m_editing;
    if (implicit)
        beginEdit(tr("Adjust color"));
    writeVec2(key, x, y);
    if (implicit)
        commitEdit();
}

void ColorController::setText(const QString &key, const QString &s)
{
    const bool implicit = !m_editing;
    if (implicit)
        beginEdit(tr("Adjust color"));
    writeText(key, s);
    if (implicit)
        commitEdit();
}

void ColorController::setLook(const QString &id)
{
    const bool implicit = !m_editing;
    if (implicit)
        beginEdit(tr("Set LUT"));
    writeText(QStringLiteral("look"), id);
    if (implicit)
        commitEdit();
    warmLook(id);
}

void ColorController::warmLook(const QString &id)
{
    if (!id.isEmpty())
        (void)QtConcurrent::run([id]() { drift::bakedLutForId(id); });
}

void ColorController::resetParams(const QStringList &groups, const QString &undoText)
{
    int t = -1;
    int c = -1;
    if (!locate(m_sourceClipId, &t, &c))
        return;
    const EffectPresetEntry *def = effectDefForId(kGradeId);
    if (!def)
        return;

    const drift::ClipRef ref = m_app->effectHostRef(t, c, drift::AdjustmentKind::VideoEffects, /*create=*/false);
    if (ref.trackIndex < 0)
        return;
    const drift::Project before = m_app->m_project;
    drift::Clip &host = m_app->m_project.tracks()[ref.trackIndex].clips[ref.clipIndex];
    const int index = effectIndexOf(&host, kGradeId);
    if (index < 0)
        return;

    drift::Effect &grade = host.effects[index];
    const QMap<QString, QVariant> oldParameters = grade.parameters;
    bool removedKeys = false;
    for (const drift::EffectParamSpec &spec : def->meta.parameters) {
        if (!groups.isEmpty() && !groups.contains(spec.group))
            continue;
        spec.insertDefault(grade.parameters);
        for (const QString &trackKey : {spec.key, spec.key + QStringLiteral(".x"), spec.key + QStringLiteral(".y")})
            removedKeys = grade.paramKeyframes.remove(trackKey) > 0 || removedKeys;
    }
    if (!removedKeys && grade.parameters == oldParameters)
        return;
    m_app->pushProjectEdit(before, undoText);
    m_app->finishEdit(undoText);
}

void ColorController::resetGroup(const QString &group)
{
    resetParams({group}, tr("Reset %1").arg(group));
}

void ColorController::resetGroups(const QStringList &groups)
{
    if (!groups.isEmpty())
        resetParams(groups, tr("Reset %1").arg(groups.join(QStringLiteral(", "))));
}

void ColorController::resetHslBand(const QString &band, const QString &label)
{
    beginEdit(tr("Reset %1").arg(label));
    for (const QString &suffix : {QStringLiteral("Hue"), QStringLiteral("Sat"), QStringLiteral("Lum")})
        setParam(QStringLiteral("hsl%1%2").arg(band, suffix), 0);
    commitEdit();
}

void ColorController::resetAll()
{
    resetParams({}, tr("Reset grade"));
}

void ColorController::applyCstPreset(const QString &presetId)
{
    if (m_sourceClipId.isEmpty() || presetId.isEmpty())
        return;

    int inSpace = m_target.param(QStringLiteral("cstInputSpace")).toInt();
    int inGamma = m_target.param(QStringLiteral("cstInputGamma")).toInt();
    int outSpace = 0;  // Rec.709
    int outGamma = 0;  // Gamma 2.4
    int toneMap = 0;   // DaVinci-style
    int gamutMap = 2;  // Luminance-Preserving
    double maxNits = 1000.0;
    QString label = tr("Apply CST preset");

    if (presetId == QLatin1String("rec709")) {
        inSpace = 0; inGamma = 0; outSpace = 0; outGamma = 0;
        label = tr("CST: Standard Rec.709");
    } else if (presetId == QLatin1String("dlog")) {
        inSpace = 9; inGamma = 12; outSpace = 0; outGamma = 0;
        label = tr("CST: DJI D-Log to Rec.709");
    } else if (presetId == QLatin1String("dlogm")) {
        inSpace = 10; inGamma = 13; outSpace = 0; outGamma = 0;
        label = tr("CST: DJI D-Log M to Rec.709");
    } else if (presetId == QLatin1String("dgamut")) {
        inSpace = 9; inGamma = 0; outSpace = 0; outGamma = 0;
        label = tr("CST: DJI D-Gamut to Rec.709");
    } else if (presetId == QLatin1String("slog2")) {
        inSpace = 11; inGamma = 14; outSpace = 0; outGamma = 0;
        label = tr("CST: Sony S-Log2 to Rec.709");
    } else if (presetId == QLatin1String("slog3")) {
        inSpace = 6; inGamma = 7; outSpace = 0; outGamma = 0;
        label = tr("CST: Sony S-Log3 to Rec.709");
    } else if (presetId == QLatin1String("clog")) {
        inSpace = 7; inGamma = 15; outSpace = 0; outGamma = 0;
        label = tr("CST: Canon C-Log to Rec.709");
    } else if (presetId == QLatin1String("clog2")) {
        inSpace = 7; inGamma = 8; outSpace = 0; outGamma = 0;
        label = tr("CST: Canon C-Log2 to Rec.709");
    } else if (presetId == QLatin1String("clog3")) {
        inSpace = 7; inGamma = 9; outSpace = 0; outGamma = 0;
        label = tr("CST: Canon C-Log3 to Rec.709");
    } else if (presetId == QLatin1String("vlog")) {
        inSpace = 12; inGamma = 16; outSpace = 0; outGamma = 0;
        label = tr("CST: Panasonic V-Log to Rec.709");
    } else if (presetId == QLatin1String("logc3")) {
        inSpace = 5; inGamma = 5; outSpace = 0; outGamma = 0;
        label = tr("CST: ARRI LogC to Rec.709");
    } else if (presetId == QLatin1String("bmd5")) {
        inSpace = 8; inGamma = 10; outSpace = 0; outGamma = 0;
        label = tr("CST: Blackmagic Film to Rec.709");
    } else if (presetId == QLatin1String("hdr_pq")) {
        outSpace = 1; outGamma = 4; maxNits = 1000.0;
        label = tr("CST: HDR PQ Output");
    } else if (presetId == QLatin1String("hdr_hlg")) {
        outSpace = 1; outGamma = 5; maxNits = 1000.0;
        label = tr("CST: HDR HLG Output");
    } else {
        return;
    }

    beginEdit(label);
    writeParam(QStringLiteral("cstEnabled"), 1.0);
    writeParam(QStringLiteral("cstBypass"), 0.0);
    writeParam(QStringLiteral("cstInputSpace"), double(inSpace));
    writeParam(QStringLiteral("cstInputGamma"), double(inGamma));
    writeParam(QStringLiteral("cstOutputSpace"), double(outSpace));
    writeParam(QStringLiteral("cstOutputGamma"), double(outGamma));
    writeParam(QStringLiteral("cstToneMap"), double(toneMap));
    writeParam(QStringLiteral("cstGamutMap"), double(gamutMap));
    writeParam(QStringLiteral("cstMaxNits"), maxNits);
    commitEdit();
}

QVariantMap ColorController::suggestCstFromMetadata() const
{
    QVariantMap out;
    out.insert(QStringLiteral("detected"), false);
    out.insert(QStringLiteral("inputSpace"), -1);
    out.insert(QStringLiteral("inputGamma"), -1);
    out.insert(QStringLiteral("summary"), QString());

    int t = -1;
    int c = -1;
    if (!locate(m_sourceClipId, &t, &c))
        return out;
    const drift::Clip &clip = m_app->m_project.tracks().at(t).clips.at(c);
    if (clip.type != drift::ClipType::Video && clip.type != drift::ClipType::Image)
        return out;

    QString path = clip.path;
    if (!clip.assetId.isEmpty()) {
        if (const drift::MediaAsset *asset = m_app->m_project.asset(clip.assetId)) {
            if (!asset->path.isEmpty())
                path = asset->path;
        }
    }
    if (path.isEmpty())
        return out;

    const QFileInfo fi(path);
    if (!fi.exists())
        return out;

    const QString cacheKey = QStringLiteral("%1|%2|%3")
                                 .arg(fi.absoluteFilePath())
                                 .arg(fi.size())
                                 .arg(fi.lastModified().toMSecsSinceEpoch());
    if (m_cstMetaCache.contains(cacheKey))
        return m_cstMetaCache.value(cacheKey);

    const MediaInfo info = MediaProbe::probe(path);
    if (info.ok) {
        for (const StreamInfo &s : info.streams) {
            if (s.type != StreamInfo::Type::Video || s.attachedPicture)
                continue;
            const QString pri = s.colorPrimaries.toLower();
            const QString trc = s.colorTransfer.toLower();
            int inSpace = -1;
            int inGamma = -1;
            QStringList parts;

            if (pri == QLatin1String("bt709")) {
                inSpace = 0;
                parts.append(QStringLiteral("Rec.709"));
            } else if (pri == QLatin1String("bt2020")) {
                inSpace = 1;
                parts.append(QStringLiteral("Rec.2020"));
            } else if (pri == QLatin1String("smpte431") || pri == QLatin1String("smpte432")) {
                inSpace = 2;
                parts.append(QStringLiteral("DCI-P3"));
            } else if (!pri.isEmpty()) {
                parts.append(s.colorPrimaries);
            }

            if (trc == QLatin1String("bt709")) {
                inGamma = 0;
                parts.append(QStringLiteral("Rec.709"));
            } else if (trc == QLatin1String("gamma22") || trc == QLatin1String("bt470m")) {
                inGamma = 2;
                parts.append(QStringLiteral("Gamma 2.2"));
            } else if (trc == QLatin1String("gamma28") || trc == QLatin1String("bt470bg")) {
                inGamma = 1;
                parts.append(QStringLiteral("Gamma 2.4"));
            } else if (trc == QLatin1String("iec61966-2-1")) {
                inGamma = 3;
                parts.append(QStringLiteral("sRGB"));
            } else if (trc == QLatin1String("smpte2084")) {
                parts.append(QStringLiteral("HDR PQ (ST 2084)"));
            } else if (trc == QLatin1String("arib-std-b67")) {
                parts.append(QStringLiteral("HDR HLG"));
            } else if (!trc.isEmpty()) {
                parts.append(s.colorTransfer);
            }

            if (inSpace >= 0 || inGamma >= 0 || !parts.isEmpty()) {
                out.insert(QStringLiteral("detected"), inSpace >= 0 || inGamma >= 0);
                out.insert(QStringLiteral("inputSpace"), inSpace);
                out.insert(QStringLiteral("inputGamma"), inGamma);
                out.insert(QStringLiteral("summary"), parts.join(QStringLiteral(" / ")));
            }
            break;
        }
    }

    if (m_cstMetaCache.size() > 128)
        m_cstMetaCache.clear();
    m_cstMetaCache.insert(cacheKey, out);
    return out;
}

// ---- Looks -------------------------------------------------------------------------------

namespace {
QString stageLutUrlIfNeeded(const QUrl &url, QString *errorOut, QStringList *tempFiles)
{
    if (url.isLocalFile())
        return url.toLocalFile();
#ifdef Q_OS_ANDROID
    if (AndroidUri::isContentUri(url)) {
        std::unique_ptr<QFile> src = AndroidUri::openForRead(url);
        if (!src) {
            if (errorOut)
                *errorOut = QObject::tr("Could not read selected file from storage");
            return {};
        }
        const QString dir = drift::storage::ensureDir(drift::storage::Location::Staged);
        if (dir.isEmpty()) {
            if (errorOut)
                *errorOut = QObject::tr("Could not prepare temporary staging folder");
            return {};
        }
        QString name = AndroidUri::displayName(url).trimmed();
        name.replace(QLatin1Char('/'), QLatin1Char('_'));
        name.replace(QLatin1Char('\\'), QLatin1Char('_'));
        if (name.isEmpty())
            name = QStringLiteral("imported.cube");
        const QByteArray key = QCryptographicHash::hash(url.toString(QUrl::FullyEncoded).toUtf8(),
                                                        QCryptographicHash::Sha1);
        const QString staged = dir + QStringLiteral("/lut-") + QString::fromLatin1(key.left(6).toHex())
                               + QLatin1Char('-') + name;
        QFile dst(staged);
        if (!dst.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            if (errorOut)
                *errorOut = QObject::tr("Could not stage %1 for import").arg(name);
            return {};
        }
        constexpr qint64 kChunk = 256 * 1024;
        qint64 total = 0;
        constexpr qint64 kMaxLutBytes = 32LL * 1024 * 1024;
        for (;;) {
            const QByteArray chunk = src->read(kChunk);
            if (chunk.isEmpty())
                break;
            total += chunk.size();
            if (total > kMaxLutBytes) {
                dst.remove();
                if (errorOut)
                    *errorOut = QObject::tr("%1 is larger than 32 MiB").arg(name);
                return {};
            }
            if (dst.write(chunk) != chunk.size()) {
                dst.remove();
                if (errorOut)
                    *errorOut = QObject::tr("Could not write temporary copy of %1").arg(name);
                return {};
            }
        }
        dst.close();
        if (tempFiles)
            tempFiles->append(staged);
        return staged;
    }
#else
    Q_UNUSED(tempFiles);
#endif
    if (errorOut)
        *errorOut = QObject::tr("Unsupported file location: %1").arg(url.toString());
    return {};
}
} // namespace

void ColorController::importLooks(const QList<QUrl> &urls)
{
    QStringList paths;
    QStringList tempFiles;
    QStringList preErrors;
    for (const QUrl &url : urls) {
        QString err;
        const QString local = stageLutUrlIfNeeded(url, &err, &tempFiles);
        if (local.isEmpty()) {
            if (!err.isEmpty())
                preErrors << err;
            continue;
        }
        if (QFileInfo(local).suffix().compare(QStringLiteral("cube"), Qt::CaseInsensitive) != 0) {
            preErrors << tr("%1: unsupported format (expected .cube)").arg(QFileInfo(local).fileName());
            continue;
        }
        paths.append(local);
    }

    drift::LookImportResult result;
    if (!paths.isEmpty())
        result = drift::importCubeFiles(paths);
    for (const QString &tmp : tempFiles)
        QFile::remove(tmp);

    const QStringList allErrors = preErrors + result.errors;
    const int imported = result.importedIds.size();
    const int failed = allErrors.size();

    if (imported > 0) {
        drift::reloadLookCatalog();
        rebuildLooks();
        requestThumbnails();
    }

    if (imported == 0 && failed == 0)
        return;

    if (failed == 0) {
        m_app->setLastMessage(tr("Imported %n LUT(s) to My LUTs", "", imported), QStringLiteral("success"));
    } else if (imported == 0) {
        m_app->setLastMessage(tr("LUT import failed: %1").arg(allErrors.first()), QStringLiteral("error"));
    } else {
        m_app->setLastMessage(tr("Imported %n LUT(s), %1 failed (%2)", "", imported)
                                  .arg(failed)
                                  .arg(allErrors.first()),
                              QStringLiteral("warning"));
    }
}

Expected<QString> ColorController::importLookFile(const QString &path)
{
    QStringList tempFiles;
    QString stageErr;
    const QUrl url = path.startsWith(QLatin1String("content://"), Qt::CaseInsensitive)
                         ? QUrl(path)
                         : QUrl::fromLocalFile(path);
    const QString local = stageLutUrlIfNeeded(url, &stageErr, &tempFiles);
    if (local.isEmpty())
        return std::unexpected(stageErr.isEmpty() ? tr("Could not read that LUT") : stageErr);
    const drift::LookImportResult result = drift::importCubeFiles({local});
    for (const QString &tmp : tempFiles)
        QFile::remove(tmp);
    drift::reloadLookCatalog();
    rebuildLooks();
    requestThumbnails();
    if (result.importedIds.isEmpty())
        return std::unexpected(result.errors.value(0, tr("Could not import that LUT")));
    return result.importedIds.first();
}

int ColorController::clipsUsingLook(const QString &id) const
{
    int count = 0;
    for (const drift::Track &track : m_app->m_project.tracks()) {
        for (const drift::Clip &clip : track.clips) {
            for (const drift::Effect &effect : clip.effects) {
                if (effect.catalogId == kGradeId && effect.parameters.value(QStringLiteral("look")).toString() == id) {
                    ++count;
                    break;
                }
            }
        }
    }
    return count;
}

void ColorController::removeLook(const QString &id)
{
    if (!drift::removeUserLook(id)) {
        m_app->setLastMessage(tr("Could not remove the LUT"), QStringLiteral("error"));
        return;
    }
    drift::reloadLookCatalog();
    rebuildLooks();
    m_app->setLastMessage(tr("LUT removed"), QStringLiteral("success"));
}

void ColorController::renameLook(const QString &id, const QString &name)
{
    if (!drift::renameUserLook(id, name)) {
        m_app->setLastMessage(tr("Could not rename the LUT"), QStringLiteral("error"));
        return;
    }
    drift::reloadLookCatalog();
    rebuildLooks();
    m_app->setLastMessage(tr("LUT renamed"), QStringLiteral("success"));
}

void ColorController::refreshForKind(const QString &kind)
{
    if (kind != QLatin1String("looks"))
        return;
    drift::reloadLookCatalog();
    rebuildLooks();
}

// ---- Finishing ---------------------------------------------------------------------------

QList<ColorFinishingEntry> ColorController::finishingCatalog() const
{
    QList<ColorFinishingEntry> list;
    for (const QString &id : kFinishingIds) {
        if (const EffectPresetEntry *def = effectDefForId(id))
            list.append({id, def->meta.displayName});
    }
    return list;
}

QList<ColorFinishingParam> ColorController::finishingParamSpecs(const QString &id) const
{
    QList<ColorFinishingParam> list;
    const EffectPresetEntry *def = kFinishingIds.contains(id) ? effectDefForId(id) : nullptr;
    if (!def)
        return list;
    for (const drift::EffectParamSpec &spec : def->meta.parameters) {
        list.append({spec.key, spec.label, spec.typeName(), spec.min, spec.max,
                     spec.isColor() ? QVariant(spec.defaultColorHex) : spec.defaultVariant(), spec.step,
                     spec.group});
    }
    return list;
}

void ColorController::toggleFinishing(const QString &id, bool on)
{
    int t = -1;
    int c = -1;
    if (!locate(m_sourceClipId, &t, &c))
        return;
    if (!isGradable(m_app->m_project.tracks().at(t).clips.at(c)))
        return;
    const drift::Clip *host = m_app->effectHostClip(t, c, drift::AdjustmentKind::VideoEffects);
    const int index = effectIndexOf(host, id);
    if (on) {
        if (index < 0)
            m_app->addEffect(t, c, id);
    } else if (index >= 0) {
        m_app->removeEffect(t, c, index);
    }
}

void ColorController::setFinishingEnabled(const QString &id, bool enabled)
{
    int t = -1;
    int c = -1;
    if (!locate(m_sourceClipId, &t, &c))
        return;
    const drift::Clip *host = m_app->effectHostClip(t, c, drift::AdjustmentKind::VideoEffects);
    const int index = effectIndexOf(host, id);
    if (index >= 0)
        m_app->setEffectEnabled(t, c, index, enabled);
}

void ColorController::setFinishingParam(const QString &id, const QString &key, double v)
{
    const EffectPresetEntry *def = effectDefForId(id);
    if (!def)
        return;
    const bool implicit = !m_editing;
    if (implicit)
        beginFinishingEdit(id, def->meta.displayName);
    if (m_editing && m_editCatalogId == id)
        writeParam(key, v);
    if (implicit)
        commitEdit();
}

void ColorController::setFinishingColor(const QString &id, const QString &key, const QString &hex)
{
    int t = -1;
    int c = -1;
    if (!locate(m_sourceClipId, &t, &c))
        return;
    const drift::Clip *host = m_app->effectHostClip(t, c, drift::AdjustmentKind::VideoEffects);
    const int index = effectIndexOf(host, id);
    if (index >= 0)
        m_app->setEffectColorParam(t, c, index, key, hex);
}

// ---- Whole-project ---------------------------------------------------------------------

int ColorController::applyToAll(bool includeFinishing)
{
    int t = -1;
    int c = -1;
    if (!locate(m_sourceClipId, &t, &c))
        return 0;
    if (m_app->m_project.tracks().at(t).clips.at(c).type == drift::ClipType::Adjustment)
        return 0;
    const drift::Clip *sourceHost = m_app->effectHostClip(t, c, drift::AdjustmentKind::VideoEffects);
    const int gradeIndex = effectIndexOf(sourceHost, kGradeId);
    if (gradeIndex < 0) {
        m_app->setLastMessage(tr("Grade this clip before applying it to others"), QStringLiteral("warning"));
        return 0;
    }
    // Copied now: creating a host for another clip inserts tracks and moves the source host.
    const drift::Effect grade = sourceHost->effects.at(gradeIndex);
    const drift::TimeUs sourceSpan = sourceHost->timelineDuration;
    QList<drift::Effect> finishing;
    if (includeFinishing) {
        for (const QString &id : kFinishingIds) {
            const int index = effectIndexOf(sourceHost, id);
            if (index >= 0)
                finishing.append(sourceHost->effects.at(index));
        }
    }

    QStringList targets;
    for (const drift::Track &track : m_app->m_project.tracks()) {
        for (const drift::Clip &clip : track.clips) {
            if (clip.id != m_sourceClipId && isGradeTarget(clip))
                targets.append(clip.id);
        }
    }
    if (targets.isEmpty()) {
        m_app->setLastMessage(tr("No other clips to apply the grade to"), QStringLiteral("warning"));
        return 0;
    }

    const drift::Project before = m_app->m_project;
    int applied = 0;
    for (const QString &targetId : targets) {
        int targetTrack = -1;
        int targetClip = -1;
        if (!locate(targetId, &targetTrack, &targetClip))
            continue;
        const drift::ClipRef ref = m_app->effectHostRef(targetTrack, targetClip,
                                                        drift::AdjustmentKind::VideoEffects, /*create=*/true);
        if (ref.trackIndex < 0)
            continue;
        drift::Clip &host = m_app->m_project.tracks()[ref.trackIndex].clips[ref.clipIndex];
        for (int i = host.effects.size() - 1; i >= 0; --i) {
            if (host.effects.at(i).catalogId == kGradeId)
                host.effects.removeAt(i);
        }

        QList<drift::Effect> additions{grade};
        for (const drift::Effect &fin : finishing) {
            if (effectIndexOf(&host, fin.catalogId) < 0)
                additions.append(fin);
        }
        drift::rescaleEffectKeyframes(additions, sourceSpan, host.timelineDuration);
        for (const drift::Effect &effect : additions)
            host.effects.append(effect);
        ++applied;
    }
    if (applied == 0)
        return 0;

    m_app->pushProjectEdit(before, tr("Apply grade to all clips"));
    m_app->finishEdit(tr("Grade applied to %n clip(s)", "", applied));
    return applied;
}

void ColorController::gradeWholeTimeline()
{
    const drift::TimeUs durationUs = drift::secondsToUs(m_app->durationSeconds());
    for (int t = 0; t < m_app->m_project.tracks().size(); ++t) {
        const drift::Track &track = m_app->m_project.tracks().at(t);
        if (!isStandaloneAdjustmentTrack(track))
            continue;
        for (int c = 0; c < track.clips.size(); ++c) {
            const drift::Clip &clip = track.clips.at(c);
            if (clip.type == drift::ClipType::Adjustment && clip.adjustmentKind == drift::AdjustmentKind::VideoEffects
                && clip.timelineStart <= 0 && clip.timelineEnd() >= durationUs - 1000
                && effectIndexOf(&clip, kGradeId) >= 0) {
                m_app->selectClip(t, c);
                return;
            }
        }
    }
    m_app->addAdjustmentClipWithEffect(kGradeId, -1, 0.0, m_app->durationSeconds());
}

void ColorController::enableGrade()
{
    int t = -1;
    int c = -1;
    if (!locate(m_sourceClipId, &t, &c))
        return;
    const int index = effectIndexOf(m_app->effectHostClip(t, c, drift::AdjustmentKind::VideoEffects), kGradeId);
    if (index >= 0)
        m_app->setEffectEnabled(t, c, index, true);
}

void ColorController::selectTimelineGrade()
{
    int t = -1;
    int c = -1;
    if (locate(m_target.timelineGradeId, &t, &c))
        m_app->selectClip(t, c);
}

// ---- Bypass and thumbnails -------------------------------------------------------------

void ColorController::setBypass(bool on)
{
    if (m_bypass == on)
        return;
    m_bypass = on;
    emit bypassChanged();
    applyBypass();
}

void ColorController::applyBypass()
{
    // Preview only: the bypass lives in the compositor's snapshot, so nothing here is undoable
    // and the project is not dirtied.
    const QString hostId = m_bypass ? hostIdFor(m_sourceClipId) : QString();
    if (hostId == m_bypassedHostId)
        return;
    m_bypassedHostId = hostId;

    QSet<QString> clipIds;
    QSet<QString> catalogIds;
    if (!hostId.isEmpty()) {
        clipIds.insert(hostId);
        catalogIds.insert(kGradeId);
        for (const QString &id : kFinishingIds)
            catalogIds.insert(id);
    }
    m_app->playback()->setPreviewEffectBypass(clipIds, catalogIds);
}

void ColorController::setThumbnailsActive(bool active)
{
    if (m_thumbnailsActive == active)
        return;
    m_thumbnailsActive = active;
    m_thumbs->setActive(active);
    emit thumbnailsActiveChanged();
    requestThumbnails();
}

void ColorController::requestThumbnails()
{
    if (!m_thumbnailsActive)
        return;
    int t = -1;
    int c = -1;
    QString hostId;
    int gradeIndex = -1;
    if (locate(m_sourceClipId, &t, &c)) {
        const drift::Clip *host = m_app->effectHostClip(t, c, drift::AdjustmentKind::VideoEffects);
        gradeIndex = effectIndexOf(host, kGradeId);
        if (gradeIndex >= 0)
            hostId = host->id;
    }
    m_thumbs->request(m_app->playheadUs(), m_sourceClipId, hostId, gradeIndex);
}

#include "moc_ColorController.cpp"
