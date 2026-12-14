import SwiftUI
import StrandDesign

/// A flat progress ring for the Trends / Insights / Coupled area: a hairline track plus a single solid arc
/// filled to `value` (0...1). It replaces the liquid vessel on those screens with the flat look of the
/// design system: no fluid, no gloss, no glow. A nil `value` draws the empty track only.
struct FlatProgressRing: View {
    var value: Double?
    var tint: Color
    var lineWidth: CGFloat = 10

    var body: some View {
        let fraction = max(0, min(1, value ?? 0))
        ZStack {
            Circle()
                .stroke(StrandPalette.surfaceInset, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}

/// A flat horizontal fraction bar: an inset capsule track with a solid fill to `value` (0...1). Used where
/// a small strength read (|r|, effect size) sits beside a row of text.
struct FlatFractionBar: View {
    var value: Double?
    var tint: Color
    var height: CGFloat = NoopMetrics.space2

    var body: some View {
        let fraction = max(0, min(1, value ?? 0))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(StrandPalette.surfaceInset)
                Capsule().fill(tint)
                    .frame(width: max(height, geo.size.width * fraction))
                    .opacity(fraction > 0 ? 1 : 0)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
