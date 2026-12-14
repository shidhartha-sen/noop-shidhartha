import SwiftUI
import StrandDesign

// Shared metric tile + two-column grid for the Sleep, Stress and Health screens, in the reference card
// anatomy: a glyph tinted with the metric colour and a plain sentence-case label, one large value with a
// small grey unit, an optional coloured delta or a grey caption, and the metric's own recent series as an
// area graph pinned to the foot. The card itself stays neutral; colour lives in the glyph, delta and graph.
// Twin of Android `AreaMetricTile` (SleepStressHealthTiles.kt).

/// The change a tile reports against its own recent average, already rounded, plus how to read it.
struct TileDelta {
    let value: Double
    let text: String
    let color: Color

    /// The "vs recent average" delta from a series, via the same `keyTileDelta` rule the Today tiles use
    /// (three or more points, rounded half away from zero). Nil with no current value or too little history.
    static func from(current: Double?, series: [Double], polarity: KeyTileDeltaPolarity,
                     decimals: Int = 0) -> TileDelta? {
        guard let d = LiquidTodayView.keyTileDelta(current: current, window: series, decimals: decimals) else { return nil }
        let color: Color
        if d == 0 || polarity == .neutral {
            color = StrandPalette.textSecondary
        } else {
            color = (d > 0) == (polarity == .higherIsBetter) ? StrandPalette.statusPositive : StrandPalette.statusWarning
        }
        return TileDelta(value: d, text: LiquidTodayView.keyTileDeltaText(d, decimals: decimals), color: color)
    }
}

/// One metric tile. `delta` (with `deltaSuffix`, e.g. "vs 14-day avg") reads in green or amber; `caption`
/// is the grey supporting line. `spark` draws as an `AreaSparkline` in `tint` when it has two or more points.
struct AreaMetricTile: View {
    let label: String
    let value: String
    var icon: String? = nil
    var tint: Color = StrandPalette.accent
    var unit: String? = nil
    var valueColor: Color = StrandPalette.textPrimary
    var caption: String? = nil
    var delta: TileDelta? = nil
    var deltaSuffix: String? = nil
    var spark: [Double] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: NoopMetrics.space1_5) {
                if let icon {
                    Image(systemName: icon)
                        .font(StrandFont.subhead)
                        .foregroundStyle(tint)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                }
                Text(verbatim: label)
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Spacer(minLength: 0)
            }
            HStack(alignment: .lastTextBaseline, spacing: NoopMetrics.space1) {
                Text(verbatim: value)
                    .font(StrandFont.number(26, weight: .bold))
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let unit {
                    Text(verbatim: unit)
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .lineLimit(1)
                }
            }
            .padding(.top, NoopMetrics.space2)
            if let delta {
                HStack(spacing: NoopMetrics.space1) {
                    if delta.value != 0 {
                        Image(systemName: delta.value > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(delta.color)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: delta.text)
                        .font(StrandFont.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(delta.color)
                    if let deltaSuffix {
                        Text(verbatim: deltaSuffix)
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
                .padding(.top, NoopMetrics.spaceHalf)
            }
            if let caption {
                Text(verbatim: caption)
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.top, NoopMetrics.spaceHalf)
            }
            Spacer(minLength: NoopMetrics.space2_5)
            if spark.count >= 2 {
                AreaSparkline(values: spark, color: tint)
                    .frame(height: 32)
                    .accessibilityHidden(true)
            }
        }
        .padding(NoopMetrics.cardPadding)
        .frame(maxWidth: .infinity, minHeight: NoopMetrics.tileHeight, maxHeight: .infinity, alignment: .topLeading)
        .background(NoopPanelSurface(cornerRadius: NoopMetrics.cardRadius))
        .accessibilityElement(children: .combine)
    }
}

/// Two equal flexible columns for a grid of `AreaMetricTile`s.
let areaMetricTileColumns = [GridItem(.flexible(), spacing: NoopMetrics.gap),
                             GridItem(.flexible(), spacing: NoopMetrics.gap)]

/// A flat single-value progress bar: an inset track with one `tint` fill to `frac` (0...1), pill-ended, no
/// sheen or glow. Replaces the liquid tube on the Sleep, Stress and Health cards. Twin of Android `FlatBar`.
struct FlatBar: View {
    let frac: Double
    let tint: Color
    var height: CGFloat = NoopMetrics.space2

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(StrandPalette.surfaceInset)
                Capsule().fill(tint)
                    .frame(width: geo.size.width * CGFloat(min(max(frac, 0), 1)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The night's stages drawn flat: one rounded bar per interval on its stage's level (awake at the top, deep
/// at the bottom), in the stage colour, joined by hairline risers. No gradient, glow or gridlines.
/// Decorative; the hero states the figures. Twin of Android `FlatStepHypnogram` (SleepScreen.kt).
struct FlatStepHypnogram: View {
    let intervals: [SleepInterval]

    var body: some View {
        Canvas { context, size in
            guard let first = intervals.first, let last = intervals.last else { return }
            let t0 = first.start
            let span = max(last.end - t0, 1)
            let rowH = size.height / 4
            let barH = rowH * 0.62
            var prevMid: CGFloat? = nil
            for iv in intervals {
                let x = CGFloat((iv.start - t0) / span) * size.width
                let w = max(CGFloat((iv.end - iv.start) / span) * size.width, 1)
                let top = CGFloat(iv.stage.bandRank) * rowH + (rowH - barH) / 2
                let mid = top + barH / 2
                if let pm = prevMid {
                    var riser = Path()
                    riser.move(to: CGPoint(x: x, y: pm))
                    riser.addLine(to: CGPoint(x: x, y: mid))
                    context.stroke(riser, with: .color(StrandPalette.hairlineStrong), lineWidth: 1)
                }
                let rect = CGRect(x: x, y: top, width: w, height: barH)
                context.fill(Path(roundedRect: rect, cornerRadius: min(barH / 2, w / 2)),
                             with: .color(StrandPalette.sleepStageColor(iv.stage)))
                prevMid = mid
            }
        }
        .accessibilityHidden(true)
    }
}

/// A flat progress ring: an inset track and one `tint` arc to `frac` (0...1), round-capped, with no glow,
/// sheen or liquid. Replaces the liquid vessel behind the Health hero numbers. Twin of Android
/// `HealthHeroVessel`'s ring.
struct FlatRing: View {
    let frac: Double
    let tint: Color
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(StrandPalette.surfaceInset, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(frac, 0), 1)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}
