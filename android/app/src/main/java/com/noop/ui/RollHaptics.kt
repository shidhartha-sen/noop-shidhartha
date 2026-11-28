package com.noop.ui

/**
 * The haptic schedule for a rolling hero number (2026-11-28 reference look): light ticks every
 * [intervalMs] strictly before the roll ends, after which the caller plays one firmer landing tap at
 * [ROLL_DURATION_MS]. Pure, so the schedule is pinned by a test on each platform.
 * Twin of StrandDesign `RollHaptics`.
 */
object RollHaptics {
    /** How long a hero number rolls; matches the iOS gauge's 0.9s ease-out count-up. */
    const val ROLL_DURATION_MS = 900

    fun tickTimesMs(durationMs: Int, intervalMs: Int = 60): List<Int> {
        if (durationMs <= 0 || intervalMs <= 0) return emptyList()
        return generateSequence(intervalMs) { it + intervalMs }.takeWhile { it < durationMs }.toList()
    }
}
