import SwiftUI

// MARK: - Area sparkline

/// A small area graph for a metric tile: the series as a 2pt line over a fill that fades from the tint to
/// clear. Decorative (the tile states the value), so it is hidden from accessibility. Fewer than two points
/// draws nothing. Twin of Android `AreaSparkline` (Charts.kt).
public struct AreaSparkline: View {
    public var values: [Double]
    public var color: Color
    public var lineWidth: CGFloat

    public init(values: [Double], color: Color = StrandPalette.accent, lineWidth: CGFloat = 2) {
        self.values = values
        self.color = color
        self.lineWidth = lineWidth
    }

    public var body: some View {
        if values.count >= 2 {
            ZStack {
                AreaSparklineShape(values: values, inset: lineWidth, closed: true)
                    .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                AreaSparklineShape(values: values, inset: lineWidth, closed: false)
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
            .accessibilityHidden(true)
        }
    }
}

/// The series mapped into the rect: min at the bottom inset, max at the top inset, evenly spaced in x.
/// `closed` returns the area under the line down to the bottom edge.
struct AreaSparklineShape: Shape {
    let values: [Double]
    let inset: CGFloat
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count >= 2, let lo = values.min(), let hi = values.max() else { return path }
        let span = hi - lo
        let w = rect.width - inset * 2
        let h = rect.height - inset * 2
        let points: [CGPoint] = values.enumerated().map { i, v in
            let x = rect.minX + inset + w * CGFloat(i) / CGFloat(values.count - 1)
            let t = span > 0 ? (v - lo) / span : 0.5
            return CGPoint(x: x, y: rect.minY + inset + h * CGFloat(1 - t))
        }
        path.move(to: points[0])
        for p in points.dropFirst() { path.addLine(to: p) }
        if closed {
            path.addLine(to: CGPoint(x: points[points.count - 1].x, y: rect.maxY))
            path.addLine(to: CGPoint(x: points[0].x, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
