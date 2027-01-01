#include "engine/color/ScopeAnalysis.h"

#include <QColor>
#include <QPainter>
#include <QPointF>
#include <QPolygonF>

#include <algorithm>
#include <cmath>
#include <vector>

namespace drift {
namespace {

constexpr double kLumaR = 0.2126;
constexpr double kLumaG = 0.7152;
constexpr double kLumaB = 0.0722;
constexpr double kCbScale = 1.8556;
constexpr double kCrScale = 1.5748;

int lumaOf(QRgb px)
{
    return qRound(kLumaR * qRed(px) + kLumaG * qGreen(px) + kLumaB * qBlue(px));
}

// Each pixel's (Cb, Cr) in [-0.5, 0.5] on BT.709 scales.
QPointF chromaOf(double r, double g, double b)
{
    const double y = kLumaR * r + kLumaG * g + kLumaB * b;
    return {(b - y) / kCbScale, (r - y) / kCrScale};
}

QImage blankImage(QSize size)
{
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    return img;
}

} // namespace

HistogramData computeHistogram(const QImage &frame)
{
    HistogramData h;
    const QImage img = frame.convertToFormat(QImage::Format_RGB32);
    for (int row = 0; row < img.height(); ++row) {
        const QRgb *px = reinterpret_cast<const QRgb *>(img.constScanLine(row));
        for (int x = 0; x < img.width(); ++x) {
            h.r[static_cast<std::size_t>(qRed(px[x]))]++;
            h.g[static_cast<std::size_t>(qGreen(px[x]))]++;
            h.b[static_cast<std::size_t>(qBlue(px[x]))]++;
            h.y[static_cast<std::size_t>(lumaOf(px[x]))]++;
        }
    }
    return h;
}

QImage renderHistogram(const HistogramData &data, QSize size)
{
    QImage img = blankImage(size);

    // Count total pixels and exclude extreme clipped bins from vertical normalization
    // so midtones remain readable even when highlights or shadows clip.
    quint32 peak = 1;
    quint64 total = 0;
    for (std::size_t i = 0; i < 256; ++i) {
        total += data.y[i];
        if (i >= 1 && i <= 254)
            peak = std::max({peak, data.r[i], data.g[i], data.b[i], data.y[i]});
    }

    const int w = size.width();
    const int h = size.height();
    auto outline = [&](const std::array<quint32, 256> &bins) {
        QPolygonF poly;
        poly << QPointF(0, h);
        for (int x = 0; x < w; ++x) {
            const double v = std::min(1.0, double(bins[static_cast<std::size_t>(x * 256 / w)]) / peak);
            poly << QPointF(x, h - v * h);
        }
        poly << QPointF(w - 1, h);
        return poly;
    };

    QPainter p(&img);
    // Subtle vertical tonal gridlines at 0, 25, 50, 75, 100%.
    p.setPen(QColor(255, 255, 255, 28));
    for (double frac : {0.25, 0.5, 0.75}) {
        const double x = std::round((w - 1) * frac) + 0.5;
        p.drawLine(QPointF(x, 0), QPointF(x, h - 1));
    }

    p.setRenderHint(QPainter::Antialiasing, false);
    p.setCompositionMode(QPainter::CompositionMode_Plus);
    p.setPen(Qt::NoPen);
    p.setBrush(QColor(255, 60, 60, 115));
    p.drawPolygon(outline(data.r));
    p.setBrush(QColor(60, 255, 60, 115));
    p.drawPolygon(outline(data.g));
    p.setBrush(QColor(70, 130, 255, 115));
    p.drawPolygon(outline(data.b));

    p.setCompositionMode(QPainter::CompositionMode_SourceOver);
    p.setBrush(Qt::NoBrush);
    p.setPen(QColor(235, 235, 235, 215));
    QPolygonF luma = outline(data.y);
    luma.remove(0);
    luma.remove(luma.size() - 1);
    p.drawPolyline(luma);

    // Shadow (bin 0..1) and highlight (bin 254..255) clipping indicators along the edges.
    if (total > 0) {
        const double lowFrac = double(data.y[0] + data.y[1]) / double(total);
        const double highFrac = double(data.y[254] + data.y[255]) / double(total);
        if (lowFrac > 0.002) {
            const int barH = std::clamp(int(std::round(std::sqrt(lowFrac) * h * 1.4)), 4, h);
            p.fillRect(QRect(0, h - barH, 3, barH), QColor(70, 200, 255, 230));
        }
        if (highFrac > 0.002) {
            const int barH = std::clamp(int(std::round(std::sqrt(highFrac) * h * 1.4)), 4, h);
            p.fillRect(QRect(w - 3, h - barH, 3, barH), QColor(255, 90, 60, 235));
        }
    }
    return img;
}

QImage renderWaveform(const QImage &frame, bool parade, QSize size)
{
    const QImage img = frame.convertToFormat(QImage::Format_RGB32);
    const int w = size.width();
    const int h = size.height();
    const int third = std::max(1, w / 3);
    const int cols = parade ? third : w;

    // Source column -> waveform column, and value -> row (0 at the bottom).
    std::vector<int> colOf(static_cast<std::size_t>(std::max(1, img.width())));
    for (int x = 0; x < img.width(); ++x)
        colOf[static_cast<std::size_t>(x)] = std::min(cols - 1, x * cols / img.width());
    std::array<int, 256> rowOf{};
    for (std::size_t v = 0; v < 256; ++v)
        rowOf[v] = qRound((h - 1) * (1.0 - static_cast<double>(v) / 255.0));

    std::vector<float> counts(size_t(w) * size_t(h), 0.f);
    for (int sy = 0; sy < img.height(); ++sy) {
        const QRgb *px = reinterpret_cast<const QRgb *>(img.constScanLine(sy));
        for (int sx = 0; sx < img.width(); ++sx) {
            if (parade) {
                const int values[3] = {qRed(px[sx]), qGreen(px[sx]), qBlue(px[sx])};
                for (int c = 0; c < 3; ++c) {
                    const int col = std::min(w - 1, c * third + colOf[static_cast<std::size_t>(sx)]);
                    counts[size_t(rowOf[static_cast<std::size_t>(values[c])]) * size_t(w)
                           + static_cast<std::size_t>(col)] += 1.f;
                }
            } else {
                counts[size_t(rowOf[static_cast<std::size_t>(lumaOf(px[sx]))]) * size_t(w)
                       + static_cast<std::size_t>(colOf[static_cast<std::size_t>(sx)])] += 1.f;
            }
        }
    }

    float peak = 1.f;
    for (float c : counts)
        peak = std::max(peak, c);
    const float logPeak = std::log1p(peak);

    QImage out = blankImage(size);
    for (int row = 0; row < h; ++row) {
        const bool isHighClip = row <= 1;
        const bool isLowClip = row >= h - 2;
        for (int col = 0; col < w; ++col) {
            const float c = counts[size_t(row) * size_t(w) + size_t(col)];
            if (c <= 0.f)
                continue;
            const float intensity = std::min(1.0f, std::log1p(c) / logPeak * 1.15f);
            QColor tint(190, 255, 195);
            if (parade) {
                const int channel = std::min(2, col / third);
                tint = channel == 0   ? QColor(255, 75, 75)
                       : channel == 1 ? QColor(75, 255, 85)
                                      : QColor(95, 150, 255);
                if (isHighClip)
                    tint = QColor(255, 220, 140);
            } else {
                if (isHighClip)
                    tint = QColor(255, 95, 65);
                else if (isLowClip)
                    tint = QColor(70, 200, 255);
            }
            tint.setAlphaF(intensity);
            out.setPixelColor(col, row, tint);
        }
    }

    QPainter p(&out);
    p.setPen(QColor(255, 255, 255, 42));
    for (double frac : {0.0, 0.25, 0.5, 0.75, 1.0}) {
        const double y = std::round((h - 1) * (1.0 - frac)) + 0.5;
        p.drawLine(QPointF(0, y), QPointF(w - 1, y));
    }
    if (parade) {
        p.setPen(QColor(255, 255, 255, 36));
        p.drawLine(QPointF(third + 0.5, 0), QPointF(third + 0.5, h - 1));
        p.drawLine(QPointF(third * 2 + 0.5, 0), QPointF(third * 2 + 0.5, h - 1));

        QFont f = p.font();
        f.setPixelSize(std::max(10, h / 22));
        f.setBold(true);
        p.setFont(f);
        p.setPen(QColor(255, 110, 110, 210));
        p.drawText(QRect(0, 2, third, 18), Qt::AlignHCenter | Qt::AlignTop, QStringLiteral("R"));
        p.setPen(QColor(110, 255, 120, 210));
        p.drawText(QRect(third, 2, third, 18), Qt::AlignHCenter | Qt::AlignTop, QStringLiteral("G"));
        p.setPen(QColor(120, 170, 255, 210));
        p.drawText(QRect(third * 2, 2, w - third * 2, 18), Qt::AlignHCenter | Qt::AlignTop, QStringLiteral("B"));
    }
    return out;
}

QImage renderVectorscope(const QImage &frame, QSize size)
{
    const QImage img = frame.convertToFormat(QImage::Format_RGB32);
    const int w = size.width();
    const int h = size.height();
    const int side = std::max(1, std::min(w, h));
    const double half = side / 2.0;
    const double cx = w / 2.0;
    const double cy = h / 2.0;

    // Map Cb/Cr in [-0.5, 0.5] onto the square, with Cr pointing up.
    auto binOf = [&](double v) { return std::clamp(int(std::floor((v + 0.5) * side)), 0, side - 1); };

    const size_t bins = size_t(side) * size_t(side);
    std::vector<float> count(bins, 0.f);
    std::vector<float> sum(bins * 3, 0.f);
    for (int sy = 0; sy < img.height(); ++sy) {
        const QRgb *px = reinterpret_cast<const QRgb *>(img.constScanLine(sy));
        for (int sx = 0; sx < img.width(); ++sx) {
            const double r = qRed(px[sx]) / 255.0;
            const double g = qGreen(px[sx]) / 255.0;
            const double b = qBlue(px[sx]) / 255.0;
            const QPointF c = chromaOf(r, g, b);
            const int bx = binOf(c.x());
            const int by = side - 1 - binOf(c.y());
            const size_t i = size_t(by) * size_t(side) + size_t(bx);
            count[i] += 1.f;
            sum[i * 3] += float(r);
            sum[i * 3 + 1] += float(g);
            sum[i * 3 + 2] += float(b);
        }
    }

    float peak = 1.f;
    for (float c : count)
        peak = std::max(peak, c);
    const float logPeak = std::log1p(peak);

    QImage out = blankImage(size);
    for (int by = 0; by < side; ++by) {
        for (int bx = 0; bx < side; ++bx) {
            const size_t i = size_t(by) * size_t(side) + size_t(bx);
            if (count[i] <= 0.f)
                continue;
            const float n = count[i];
            QColor tint(int(sum[i * 3] / n * 255), int(sum[i * 3 + 1] / n * 255),
                        int(sum[i * 3 + 2] / n * 255));
            tint.setAlphaF(std::min(1.0f, std::log1p(n) / logPeak * 1.15f));
            out.setPixelColor(int(cx - half) + bx, int(cy - half) + by, tint);
        }
    }

    QPainter p(&out);
    p.setRenderHint(QPainter::Antialiasing, true);
    const QColor grat(255, 255, 255, 58);
    p.setPen(grat);
    p.setBrush(Qt::NoBrush);
    p.drawEllipse(QPointF(cx, cy), half - 0.5, half - 0.5);
    p.setPen(QColor(255, 255, 255, 28));
    p.drawEllipse(QPointF(cx, cy), (half - 0.5) * 0.75, (half - 0.5) * 0.75);
    p.drawEllipse(QPointF(cx, cy), (half - 0.5) * 0.50, (half - 0.5) * 0.50);
    p.drawEllipse(QPointF(cx, cy), (half - 0.5) * 0.25, (half - 0.5) * 0.25);
    p.setPen(grat);
    p.drawLine(QPointF(cx, cy - half), QPointF(cx, cy + half));
    p.drawLine(QPointF(cx - half, cy), QPointF(cx + half, cy));

    // Targets at 75% for the primaries and secondaries, with R/Mg/B/Cy/G/Yl labels.
    struct Target { double r, g, b; const char *label; };
    const double sat = 0.75;
    const Target targets[6] = {
        {sat, 0, 0, "R"}, {sat, 0, sat, "Mg"}, {0, 0, sat, "B"},
        {0, sat, sat, "Cy"}, {0, sat, 0, "G"}, {sat, sat, 0, "Yl"},
    };
    const double box = std::max(5.0, side / 30.0);
    QFont labelFont = p.font();
    labelFont.setPixelSize(std::max(9, side / 26));
    labelFont.setBold(true);
    p.setFont(labelFont);
    for (const auto &t : targets) {
        const QPointF c = chromaOf(t.r, t.g, t.b);
        const QPointF at(cx + c.x() * side, cy - c.y() * side);
        p.setPen(QColor(255, 255, 255, 130));
        p.drawRect(QRectF(at.x() - box / 2, at.y() - box / 2, box, box));
        const double len = std::max(1.0, std::hypot(c.x(), c.y()));
        const QPointF lx = at + QPointF(c.x() / len, -c.y() / len) * (box + 7);
        p.setPen(QColor(255, 255, 255, 195));
        p.drawText(QRectF(lx.x() - 12, lx.y() - 8, 24, 16), Qt::AlignCenter, QLatin1String(t.label));
    }

    // Skin-tone reference line (warm highlight for instant readability).
    const QPointF skin = chromaOf(224 / 255.0, 172 / 255.0, 138 / 255.0);
    const double skinLen = std::hypot(skin.x(), skin.y());
    if (skinLen > 0.0) {
        const QPointF dir(skin.x() / skinLen, -skin.y() / skinLen);
        p.setPen(QPen(QColor(255, 190, 130, 170), 1.25));
        p.drawLine(QPointF(cx, cy), QPointF(cx, cy) + dir * half);
    }
    return out;
}

} // namespace drift
