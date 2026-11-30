import SwiftUI

// MARK: - Chart data transition (2026-11-29)
//
// One smooth, simple motion for every chart when what it shows changes: a range tab, a metric switch,
// a different day or night. The chart dips to a faint, slightly lowered pose for a frame and eases back
// to full over ~0.32s, so a swap reads as a deliberate change instead of a jump. Quiet motion (Reduce
// Motion, Low Power, the in-app quiet setting) skips it and the new data simply appears. Twin of the
// Android `Modifier.chartDataTransition`.

/// Timing and pose of the chart data transition, shared with the Android twin.
public enum ChartTransitionStyle {
    /// Settle duration in seconds.
    public static let duration: Double = 0.32
    /// Opacity of the momentary "changing" pose.
    public static let dimmedOpacity: Double = 0.35
    /// How far (points) the chart sits below its resting place in that pose.
    public static let dropOffset: CGFloat = 6
}

#if !os(watchOS)   // TrendPoint lives in TrendChart.swift, which is not built for watchOS
/// Cheap identities for "the chart now shows something else", so the transition fires on a real swap
/// (range, metric, day) and never on a live sample appended at the end of the series.
public enum ChartSignature {
    /// A series keyed by where it starts: a new range or day moves the first date, a metric switch
    /// changes the first value, and a live sample appended at the end changes neither.
    public static func of(_ points: [TrendPoint]) -> String {
        guard let first = points.first else { return "empty" }
        return "\(first.date.timeIntervalSinceReferenceDate)|\(first.value)"
    }

    /// A day-scale chart keyed by its calendar day and value scale, so a rolling window, pan or pinch
    /// does not re-fire it while a different day or a different metric does.
    public static func day(of points: [TrendPoint], valueRange: ClosedRange<Double>) -> String {
        guard let first = points.first else { return "empty" }
        let day = Calendar.current.startOfDay(for: first.date).timeIntervalSinceReferenceDate
        return "\(day)|\((valueRange.lowerBound / 10).rounded())|\((valueRange.upperBound / 10).rounded())"
    }
}
#endif

private struct ChartDataTransition<Key: Equatable>: ViewModifier {
    let key: Key
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    @State private var settled = true

    func body(content: Content) -> some View {
        content
            .opacity(settled ? 1 : ChartTransitionStyle.dimmedOpacity)
            .offset(y: settled ? 0 : ChartTransitionStyle.dropOffset)
            .onChangeCompat(of: key) { _ in
                guard !motion.poseStill(reduceMotion) else { return }
                var snap = Transaction()
                snap.disablesAnimations = true
                withTransaction(snap) { settled = false }
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: ChartTransitionStyle.duration)) { settled = true }
                }
            }
    }
}

public extension View {
    /// Eases the chart in whenever `key` changes (new range, metric or day). Pass a value that changes
    /// exactly when the plotted data does, such as `ChartSignature.of(points)`.
    func chartDataTransition<Key: Equatable>(_ key: Key) -> some View {
        modifier(ChartDataTransition(key: key))
    }
}
