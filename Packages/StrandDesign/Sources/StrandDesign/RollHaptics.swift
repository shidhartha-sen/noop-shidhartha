import Foundation

/// The haptic schedule for a rolling hero number (2026-11-28 reference look): light ticks every
/// `intervalMs` strictly before the roll ends, after which the caller plays one firmer landing tap at
/// `rollDurationMs`. Pure, so the schedule is pinned by a test on each platform.
/// Twin of Android `RollHaptics`.
public enum RollHaptics {
    /// How long a hero number rolls; matches the gauge's 0.9s ease-out count-up.
    public static let rollDurationMs = 900

    public static func tickTimesMs(durationMs: Int, intervalMs: Int = 60) -> [Int] {
        guard durationMs > 0, intervalMs > 0 else { return [] }
        return Array(stride(from: intervalMs, to: durationMs, by: intervalMs))
    }
}
