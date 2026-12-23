// WorkoutTimeline.swift — the per-second motion strip a recorded workout is labelled on.
//
// Each second of 100 Hz raw IMU becomes one number: the widest accelerometer swing on any axis in that
// second, in g. Rest sits near zero, a set or a walk stands out as a burst. Tapping the strip selects the
// burst under the finger, so a missed set such as push-ups is one tap to select. One user's recordings:
// push-ups and walking held above `activeG` for their whole length, and rest between sets fell below it.
//
// Twin of Kotlin `com.noop.analytics.WorkoutTimeline`.

import Foundation

/// The labelling timeline's numbers. Twin of Kotlin `WorkoutTimeline`.
public enum WorkoutTimeline {
    /// Raw accelerometer counts in one g.
    public static let countsPerG = 4096.0
    /// A second whose swing reaches this many g is moving.
    public static let activeG = 0.25
    /// Quiet seconds a burst may bridge and still be one burst.
    public static let burstGapSeconds: Int64 = 3
    /// Half the stretch selected by a tap that lands on no burst.
    public static let tapHalfWindowSeconds: Int64 = 10

    /// One second's swing in g from a frame's 600 axis-major columns, nil for any other length.
    /// Twin of Kotlin `WorkoutTimeline.intensity`.
    public static func intensity(columns: [Int16]) -> Double? {
        guard columns.count == 600 else { return nil }
        var widest = 0
        for axis in 0..<3 {
            var lo = Int(columns[axis * 100]), hi = lo
            for i in 1..<100 {
                let v = Int(columns[axis * 100 + i])
                if v < lo { lo = v }
                if v > hi { hi = v }
            }
            widest = max(widest, hi - lo)
        }
        return Double(widest) / countsPerG
    }

    /// The stretch a tap at `ts` selects, as unix milliseconds `[startMs, endMs)`: the burst of moving
    /// seconds within `burstGapSeconds` of the tap, or `tapHalfWindowSeconds` either side of it, kept
    /// inside the recording. `seconds` are unix seconds, ascending, with `g` their swings.
    /// Twin of Kotlin `WorkoutTimeline.span`.
    public static func span(around ts: Int64, seconds: [Int64], g: [Double]) -> (startMs: Int64, endMs: Int64) {
        let active = zip(seconds, g).filter { $0.1 >= activeG }.map(\.0)
        var seed: Int64?
        for a in active where abs(a - ts) <= burstGapSeconds {
            if seed == nil || abs(a - ts) < abs(seed! - ts) { seed = a }
        }
        guard let start = seed else {
            let first = seconds.first ?? ts - tapHalfWindowSeconds
            let last = seconds.last ?? ts + tapHalfWindowSeconds
            let lo = max(first, min(ts, last) - tapHalfWindowSeconds)
            let hi = min(last, max(ts, first) + tapHalfWindowSeconds)
            return (lo * 1_000, (max(hi, lo) + 1) * 1_000)
        }
        let index = active.firstIndex(of: start)!
        var lo = index, hi = index
        while lo > 0, active[lo] - active[lo - 1] <= burstGapSeconds { lo -= 1 }
        while hi < active.count - 1, active[hi + 1] - active[hi] <= burstGapSeconds { hi += 1 }
        return (active[lo] * 1_000, (active[hi] + 1) * 1_000)
    }
}
