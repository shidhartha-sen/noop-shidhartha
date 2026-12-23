package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Test

/** Pins [WorkoutTimeline] to the Swift twin's trace. */
class WorkoutTimelineTest {
    private fun strip(): Pair<LongArray, DoubleArray> {
        val seconds = ArrayList<Long>()
        val g = ArrayList<Double>()
        for (t in 1_000L until 1_060L) {
            seconds += t
            g += when (t) {
                in 1_010L until 1_016L, in 1_018L until 1_024L -> 0.4
                1_016L, 1_017L -> 0.1
                1_040L, 1_041L -> 0.25
                else -> 0.05
            }
        }
        for (t in 1_080L until 1_084L) { seconds += t; g += if (t >= 1_082L) 0.9 else 0.02 }
        return seconds.toLongArray() to g.toDoubleArray()
    }

    @Test fun traceMatchesSwiftOracle() {
        val (seconds, g) = strip()
        val lines = ArrayList<String>()
        for (tap in longArrayOf(1_013, 1_017, 1_026, 1_028, 1_041, 1_044, 1_002, 1_058, 1_070, 1_083, 900, 2_000)) {
            val (start, end) = WorkoutTimeline.span(tap, seconds, g)
            lines += "tap $tap -> $start-$end"
        }
        val (es, ee) = WorkoutTimeline.span(50, LongArray(0), DoubleArray(0))
        lines += "empty -> $es-$ee"
        val columns = ShortArray(600)
        columns[5] = -2_048; columns[150] = 1_000; columns[160] = -1_000; columns[350] = 30_000
        lines += "intensity ${WorkoutTimeline.intensity(columns)} short ${WorkoutTimeline.intensity(shortArrayOf(1, 2)) == null}"
        assertEquals(EXPECTED, lines.joinToString("\n"))
    }

    private companion object {
        val EXPECTED = """
tap 1013 -> 1010000-1024000
tap 1017 -> 1010000-1024000
tap 1026 -> 1010000-1024000
tap 1028 -> 1018000-1039000
tap 1041 -> 1040000-1042000
tap 1044 -> 1040000-1042000
tap 1002 -> 1000000-1013000
tap 1058 -> 1048000-1069000
tap 1070 -> 1060000-1081000
tap 1083 -> 1082000-1084000
tap 900 -> 1000000-1011000
tap 2000 -> 1073000-1084000
empty -> 40000-61000
intensity 0.5 short true
        """.trimIndent()
    }
}
