package com.noop.analytics

import kotlin.math.abs

/**
 * The per-second motion strip a recorded workout is labelled on. Each second of 100 Hz raw IMU becomes
 * the widest accelerometer swing on any axis in that second, in g; tapping the strip selects the burst
 * under the finger. Twin of Swift `WorkoutTimeline`.
 */
object WorkoutTimeline {
    /** Raw accelerometer counts in one g. */
    const val COUNTS_PER_G = 4096.0
    /** A second whose swing reaches this many g is moving. */
    const val ACTIVE_G = 0.25
    /** Quiet seconds a burst may bridge and still be one burst. */
    const val BURST_GAP_SECONDS = 3L
    /** Half the stretch selected by a tap that lands on no burst. */
    const val TAP_HALF_WINDOW_SECONDS = 10L

    /** One second's swing in g from 600 axis-major columns, null for any other length. Twin of Swift `WorkoutTimeline.intensity`. */
    fun intensity(columns: ShortArray): Double? {
        if (columns.size != 600) return null
        var widest = 0
        for (axis in 0 until 3) {
            var lo = columns[axis * 100].toInt()
            var hi = lo
            for (i in 1 until 100) {
                val v = columns[axis * 100 + i].toInt()
                if (v < lo) lo = v
                if (v > hi) hi = v
            }
            widest = maxOf(widest, hi - lo)
        }
        return widest / COUNTS_PER_G
    }

    /** The stretch a tap at [ts] selects, unix ms `[first, second)`. Twin of Swift `WorkoutTimeline.span`. */
    fun span(ts: Long, seconds: LongArray, g: DoubleArray): Pair<Long, Long> {
        val active = seconds.indices.filter { g[it] >= ACTIVE_G }.map { seconds[it] }
        var seed: Long? = null
        for (a in active) {
            if (abs(a - ts) > BURST_GAP_SECONDS) continue
            val s = seed
            if (s == null || abs(a - ts) < abs(s - ts)) seed = a
        }
        val start = seed ?: run {
            val first = seconds.firstOrNull() ?: (ts - TAP_HALF_WINDOW_SECONDS)
            val last = seconds.lastOrNull() ?: (ts + TAP_HALF_WINDOW_SECONDS)
            val lo = maxOf(first, minOf(ts, last) - TAP_HALF_WINDOW_SECONDS)
            val hi = minOf(last, maxOf(ts, first) + TAP_HALF_WINDOW_SECONDS)
            return lo * 1_000 to (maxOf(hi, lo) + 1) * 1_000
        }
        val index = active.indexOf(start)
        var lo = index
        var hi = index
        while (lo > 0 && active[lo] - active[lo - 1] <= BURST_GAP_SECONDS) lo--
        while (hi < active.size - 1 && active[hi + 1] - active[hi] <= BURST_GAP_SECONDS) hi++
        return active[lo] * 1_000 to (active[hi] + 1) * 1_000
    }
}
