package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Pins the detail chart's smoothed line to the Swift twin. The expected literals are the verbatim stdout of
 * `MetricDetailSmoothing` from Strand/Screens/MetricDetailBevel.swift, compiled standalone over these same
 * cases, so a reading smooths to the same number on both platforms.
 */
class MetricDetailSmoothingTest {
    private val cases: List<Pair<List<String>, List<Double>>> = listOf(
        emptyList<String>() to emptyList(),
        listOf("2026-03-01") to listOf(42.0),
        listOf("2026-03-01", "2026-03-02", "2026-03-03", "2026-03-04", "2026-03-05", "2026-03-06", "2026-03-07", "2026-03-08", "2026-03-09") to
            listOf(50.0, 52.0, 48.0, 55.0, 60.0, 58.0, 57.0, 40.0, 45.0),
        listOf("2026-02-25", "2026-02-28", "2026-03-01", "2026-03-07", "2026-03-08", "2026-03-20") to
            listOf(-0.2, -0.1, 0.05, 0.3, 0.25, -0.4),
        listOf("2024-02-27", "2024-02-28", "2024-02-29", "2024-03-01", "2024-03-04", "2024-03-06") to
            listOf(61.5, 63.0, 59.25, 70.0, 66.0, 64.0),
        listOf("2025-12-28", "2025-12-31", "2026-01-01", "2026-01-03") to listOf(10.0, 20.0, 30.0, 40.0),
        listOf("2026-03-01", "bad-day", "2026-03-03", "2026-03-09") to listOf(1.0, 100.0, 3.0, 9.0),
        listOf("2026-03-05", "2026-03-05", "2026-03-11", "2026-03-12") to listOf(5.0, 7.0, 9.0, 11.0),
    )

    private val swiftOracle = listOf(
        "",
        "42.000000",
        "50.000000,51.000000,50.000000,51.250000,53.000000,53.833333,54.285714,52.857143,51.857143",
        "-0.200000,-0.150000,-0.083333,0.175000,0.275000,-0.400000",
        "61.500000,62.250000,61.250000,63.437500,63.950000,64.812500",
        "10.000000,15.000000,20.000000,25.000000",
        "1.000000,100.000000,2.000000,6.000000",
        "5.000000,6.000000,7.000000,10.000000",
    )

    @Test
    fun trailingMeanMatchesTheSwiftTwin() {
        val out = cases.map { (days, values) ->
            MetricDetailSmoothing.trailingMean(days, values).joinToString(",") { String.format(java.util.Locale.US, "%.6f", it) }
        }
        assertEquals(swiftOracle, out)
    }

    @Test
    fun epochDayMatchesTheSwiftTwin() {
        val days = listOf("1970-01-01", "2026-03-01", "2024-02-29", "1999-12-31", "2026-13-01", "x", "2026-02-30")
        val out = days.map { "$it ${MetricDetailSmoothing.epochDay(it) ?: "nil"}" }
        assertEquals(
            listOf("1970-01-01 0", "2026-03-01 20513", "2024-02-29 19782", "1999-12-31 10956", "2026-13-01 nil", "x nil", "2026-02-30 20514"),
            out,
        )
    }


    /** Same oracle, over `MetricDetailAverages` (the 7-, 30- and 90-day rows). Days are built from offsets the
     *  way the Swift harness builds them, then each line is the three means and the 7-day reading count. */
    @Test
    fun rollingAveragesMatchTheSwiftTwin() {
        fun days(start: String, offsets: List<Int>) = offsets.map { java.time.LocalDate.parse(start).plusDays(it.toLong()).toString() }
        val dense = days("2026-01-01", (0 until 100).toList())
        val denseV = (0 until 100).map { 50.0 + (it % 9) - 4 }
        val sparse = days("2026-01-01", listOf(0, 10, 20, 30, 40, 50, 60, 70, 80, 85, 86, 87, 88, 89))
        val sparseV = listOf(60.0, 61.0, 59.0, 62.0, 64.0, 63.0, 58.0, 57.0, 66.0, 70.0, 71.0, 69.0, 68.0, 72.0)
        val gap = days("2026-01-01", listOf(0, 1, 2, 3) + (40..54).toList())
        val gapV = (0 until 19).map { it * 0.5 - 2 }
        val cases = listOf(
            emptyList<String>() to emptyList(),
            listOf("2026-03-01") to listOf(42.0),
            dense to denseV,
            sparse to sparseV,
            gap to gapV,
            listOf("2026-03-01", "bad", "2026-03-02", "2026-03-03", "2026-03-04") to listOf(1.0, 999.0, 2.0, 3.0, 4.0),
        )
        val out = cases.map { (d, v) ->
            MetricDetailAverages.SPANS.joinToString(",") { s ->
                MetricDetailAverages.mean(d, v, s)?.let { String.format(java.util.Locale.ROOT, "%.6f", it) } ?: "nil"
            } + " " + MetricDetailAverages.indices(d, 7).size
        }
        assertEquals(
            listOf(
                "nil,nil,nil 0",
                "nil,nil,nil 1",
                "50.714286,50.100000,50.000000 7",
                "70.000000,nil,nil 5",
                "5.500000,3.500000,nil 7",
                "2.500000,nil,nil 4",
            ),
            out,
        )
    }
    @Test
    fun anchoringStepsBackWholeWindows() {
        val readings = (1..60).map { VitalReading(java.time.LocalDate.of(2026, 1, 1).plusDays(it - 1L).toString(), it.toDouble(), "s") }
        assertEquals(readings, anchorVitalReadings(readings, VitalDetailRange.MONTH, 0))
        assertEquals("2026-01-30", anchorVitalReadings(readings, VitalDetailRange.MONTH, 1).last().day)
        assertEquals(readings, anchorVitalReadings(readings, VitalDetailRange.ALL, 3))
    }
}
