import SwiftUI

// MARK: - PipBar (the NOOP count-up progress bar)
//
// 2026-11-29: a continuous progress bar. A rounded track with a single rounded fill from the left up to
// the value's fraction (it replaced the segmented "pip" look app-wide; the name and API are unchanged so
// every call site keeps working).
//
// COUNT-UP: on first appear AND on every value change, the fill sweeps from 0 up to the value in a quick
// eased motion (~0.6s), driven by ONE animated fraction. Quiet motion → the fraction is set instantly and
// the bar renders static at its final frame.
//
// HARD constraints honoured: NO GLOW (flat fills only), TOKENS only (surfaceInset track, tint fill),
// crisp high-contrast, PUBLIC stable API, self-contained in this file.
//
// Two surfaces:
//   • `PipBar`     — just the segmented bar, for inline use under a value.
//   • `PipBarRow`  — the card-ready WHOOP metric row: UPPERCASE label + big white value/unit on top,
//                    the PipBar beneath.

// MARK: - PipBar

public struct PipBar: View {

    /// The value to display, in `range`.
    public var value: Double
    /// The value's domain (mapped to 0…1 across the bar). Defaults to a percentage scale.
    public var range: ClosedRange<Double>
    /// Number of segments ("pips"). Higher = finer resolution. Default 24.
    public var segments: Int
    /// The fill colour for lit segments (a domain / status / score token).
    public var tint: Color
    /// Bar height in points.
    public var height: CGFloat

    public init(
        value: Double,
        range: ClosedRange<Double> = 0...100,
        segments: Int = 24,
        tint: Color,
        height: CGFloat = 10
    ) {
        self.value = value
        self.range = range
        self.segments = segments
        self.tint = tint
        self.height = height
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Keep the fill sweep on the same gate as count-up text: an in-app Reduce Motion choice
    // or Low Power Mode must suppress the decorative transition even when the OS flag is off.
    @ObservedObject private var motion = NoopMotionState.shared
    private var poseStill: Bool { motion.poseStill(reduceMotion) }

    /// The single animated driver: a 0…1 fraction that the whole bar derives from. One eased sweep moves
    /// it 0 → target; quiet motion snaps it to the target.
    @State private var animatedFraction: Double = 0

    /// The count-up curve: a quick eased sweep (~0.6s total) left→right. Suppressed to
    /// `nil` under the shared quiet-motion gate so the bar renders static.
    /// Self-contained here (no edit to StrandMotion); mirrors `StrandMotion.drawIn(reduced:)`'s pattern.
    private var countUp: Animation? {
        poseStill ? nil : .easeOut(duration: 0.6)
    }

    /// The target fill fraction (value mapped into 0…1, clamped).
    private var targetFraction: Double {
        let lo = range.lowerBound
        let hi = range.upperBound
        guard hi > lo else { return 0 }
        return min(max((value - lo) / (hi - lo), 0), 1)
    }

    public var body: some View {
        // 2026-11-29: a continuous progress bar, not segmented pips. A rounded track with one rounded fill
        // that sweeps from 0 to the value. `segments` is kept for API stability and no longer drawn.
        let shape = Capsule(style: .continuous)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                shape.fill(StrandPalette.surfaceInset)
                shape.fill(tint)
                    .frame(width: animatedFraction > 0 ? max(height, geo.size.width * animatedFraction) : 0)
            }
        }
        .frame(height: height)
        .clipShape(shape)
        .onAppear {
            // Sweep in on first appear (or snap when quiet motion is on).
            withAnimation(countUp) { animatedFraction = targetFraction }
        }
        .onChangeCompat(of: value) { _ in
            // Re-run the sweep whenever the value changes.
            withAnimation(countUp) { animatedFraction = targetFraction }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(axValue))
    }

    private var axValue: String {
        // Report the raw value in its range, rounded for speech.
        let v = (value * 10).rounded() / 10
        let shown = v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(v)
        return shown
    }
}

// MARK: - PipBarRow (card-ready WHOOP metric row)

/// A card-ready row: UPPERCASE label + big white value/unit on top, the `PipBar` beneath. Matches the
/// WHOOP metric-row type — bold white number with a smaller-weight unit suffix over a tracked overline
/// label. Drop into a `StrandCard` for an instant metric tile.
public struct PipBarRow: View {

    /// UPPERCASE-style label (rendered with overline tracking + textCase upper).
    public var label: LocalizedStringKey
    /// The value for the bar, in `range`.
    public var value: Double
    /// The value's domain.
    public var range: ClosedRange<Double>
    /// Lit-segment fill colour.
    public var tint: Color
    /// The big value string shown on top (already formatted, e.g. "87" or "9.0").
    public var valueText: String
    /// Optional smaller-weight unit suffix (e.g. "%", "bpm"). nil hides it.
    public var unit: String?
    /// Segment count, forwarded to the bar.
    public var segments: Int

    public init(
        label: LocalizedStringKey,
        value: Double,
        range: ClosedRange<Double> = 0...100,
        tint: Color,
        valueText: String,
        unit: String? = nil,
        segments: Int = 24
    ) {
        self.label = label
        self.value = value
        self.range = range
        self.tint = tint
        self.valueText = valueText
        self.unit = unit
        self.segments = segments
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            // UPPERCASE label.
            Text(label)
                .font(StrandFont.overline)
                .tracking(StrandFont.overlineTracking)
                .textCase(.uppercase)
                .foregroundStyle(StrandPalette.textSecondary)

            // Big white value + smaller-weight unit suffix.
            HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space1) {
                Text(valueText)
                    .font(StrandFont.number(30, weight: .bold))
                    .foregroundStyle(StrandPalette.textPrimary)
                if let unit {
                    Text(unit)
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }

            // The segmented count-up bar.
            PipBar(value: value, range: range, segments: segments, tint: tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(unit.map { "\(valueText) \($0)" } ?? valueText))
    }
}

#if DEBUG
#Preview("PipBar") {
    ScrollView {
        VStack(alignment: .leading, spacing: NoopMetrics.space6) {
            Group {
                Text("Values").strandOverline()
                labelled("0%",   PipBar(value: 0,   tint: StrandPalette.chargeColor))
                labelled("25%",  PipBar(value: 25,  tint: StrandPalette.chargeColor))
                labelled("62%",  PipBar(value: 62,  tint: StrandPalette.effortColor))
                labelled("88%",  PipBar(value: 88,  tint: StrandPalette.restColor))
                labelled("100%", PipBar(value: 100, tint: StrandPalette.statusPositive))
            }

            Group {
                Text("Segment counts & heights").strandOverline().padding(.top, NoopMetrics.space2)
                labelled("12 seg", PipBar(value: 70, segments: 12, tint: StrandPalette.effortColor))
                labelled("36 seg", PipBar(value: 70, segments: 36, tint: StrandPalette.effortColor))
                labelled("tall",   PipBar(value: 45, tint: StrandPalette.statusWarning, height: 14))
            }

            // Card-ready rows.
            Text("In a card").strandOverline().padding(.top, NoopMetrics.space2)
            StrandCard(tint: StrandPalette.chargeColor) {
                VStack(alignment: .leading, spacing: NoopMetrics.space4_5) {
                    PipBarRow(label: "Charge", value: 74, tint: StrandPalette.chargeColor,
                              valueText: "74", unit: "%")
                    PipBarRow(label: "Effort", value: 9.0, range: 0...21, tint: StrandPalette.effortColor,
                              valueText: "9.0")
                    PipBarRow(label: "Rest", value: 87, tint: StrandPalette.restColor,
                              valueText: "87", unit: "%")
                }
            }

            Text("Reduce Motion renders static at the final frame.")
                .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
        }
        .padding(NoopMetrics.sectionSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(width: 460, height: 720)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}

@ViewBuilder
private func labelled(_ name: String, _ bar: PipBar) -> some View {
    HStack(spacing: NoopMetrics.space3_5) {
        Text(name)
            .font(StrandFont.captionNumber)
            .foregroundStyle(StrandPalette.textTertiary)
            .frame(width: 52, alignment: .leading)
        bar
    }
}
#endif
