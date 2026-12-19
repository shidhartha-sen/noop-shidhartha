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

    @Test
    fun anchoringStepsBackWholeWindows() {
        val readings = (1..60).map { VitalReading(java.time.LocalDate.of(2026, 1, 1).plusDays(it - 1L).toString(), it.toDouble(), "s") }
        assertEquals(readings, anchorVitalReadings(readings, VitalDetailRange.MONTH, 0))
        assertEquals("2026-01-30", anchorVitalReadings(readings, VitalDetailRange.MONTH, 1).last().day)
        assertEquals(readings, anchorVitalReadings(readings, VitalDetailRange.ALL, 3))
    }
}
