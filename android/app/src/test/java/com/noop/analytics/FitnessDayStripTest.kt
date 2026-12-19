package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * Oracle twin of the Apple `FitnessDayStripTests`. [EXPECTED] is the stdout of the Swift
 * `FitnessDayStrip.swift` compiled standalone (`swiftc -O twin.swift main.swift`) over the same cases
 * [render] walks, pasted verbatim, so a drift in either implementation fails here.
 */
class FitnessDayStripTest {
    private fun flag(b: Boolean) = if (b) "1" else "0"

    private fun render(): List<String> {
        val out = mutableListOf<String>()
        val cases = listOf(
            "2026-12-21" to "2026-12-21", "2024-02-28" to "2024-03-02", "2000-03-01" to "1999-12-31",
            "1970-01-01" to "1970-01-01", "2100-02-28" to "2100-03-01", "2026-01-01" to "2025-12-30",
        )
        val active = setOf("2026-12-19", "2024-02-29", "2000-02-29", "1969-12-31", "2100-03-01", "2025-12-31")
        for ((sel, today) in cases) {
            val days = FitnessDayStrip.days(sel, today, active)!!
            out += days.joinToString(",") {
                "${it.key}|${it.weekday}|${it.dayOfMonth}|" +
                    flag(it.isActive) + flag(it.isSelected) + flag(it.isToday) + flag(it.isFuture)
            }
        }
        for ((k, n) in listOf("2024-02-29" to 1, "2024-03-01" to -1, "1999-12-31" to 1,
                              "2026-12-21" to -400, "1970-01-01" to -1, "2026-12-21" to 3650)) {
            out += "$k${if (n >= 0) "+" else ""}$n=${FitnessDayStrip.shift(k, n)}"
        }
        for (bad in listOf("2023-02-29", "2026-13-01", "2026-1-01", "20261201", "", "2026-12-32",
                           "abcd-ef-gh", "2026-00-10")) {
            out += "bad[$bad]=${if (FitnessDayStrip.shift(bad, 0) == null) "nil" else "ok"}"
        }
        out += "dist=${FitnessDayStrip.distance("2025-12-21", "2026-12-21")}"
        val acts = listOf(
            FitnessDayStrip.Activity("2026-12-21", 1800, 8.5, 250.0),
            FitnessDayStrip.Activity("2026-12-21", -60, 12.25, null),
            FitnessDayStrip.Activity("2026-12-21", 600, null, 80.5),
            FitnessDayStrip.Activity("2026-12-20", 999, 20.0, 999.0),
        )
        for (day in listOf("2026-12-21", "2026-12-20", "2026-12-19")) {
            val s = FitnessDayStrip.summarize(acts, day)
            out += "$day: ${s.count} ${s.totalDurationS} ${s.totalEnergyKcal ?: "nil"} ${s.peakStrain ?: "nil"}"
        }
        return out
    }

    @Test fun matchesTheSwiftOracle() {
        assertEquals(EXPECTED, render())
    }

    @Test fun invalidKeysYieldNoStrip() {
        assertNull(FitnessDayStrip.days("2026-02-30", "2026-12-21", emptySet()))
        assertNull(FitnessDayStrip.days("2026-12-21", "nope", emptySet()))
    }

    @Test fun summaryOfAnEmptyDayIsEmpty() {
        val s = FitnessDayStrip.summarize(emptyList(), "2026-12-21")
        assertEquals(true, s.isEmpty)
        assertNull(s.totalEnergyKcal)
        assertNull(s.peakStrain)
    }

    private companion object {
        val EXPECTED = listOf(
        "2026-12-18|5|18|0000,2026-12-19|6|19|1000,2026-12-20|0|20|0000,2026-12-21|1|21|0110,2026-12-22|2|22|0001,2026-12-23|3|23|0001,2026-12-24|4|24|0001",
        "2024-02-25|0|25|0000,2024-02-26|1|26|0000,2024-02-27|2|27|0000,2024-02-28|3|28|0100,2024-02-29|4|29|1000,2024-03-01|5|1|0000,2024-03-02|6|2|0010",
        "2000-02-27|0|27|0001,2000-02-28|1|28|0001,2000-02-29|2|29|1001,2000-03-01|3|1|0101,2000-03-02|4|2|0001,2000-03-03|5|3|0001,2000-03-04|6|4|0001",
        "1969-12-29|1|29|0000,1969-12-30|2|30|0000,1969-12-31|3|31|1000,1970-01-01|4|1|0110,1970-01-02|5|2|0001,1970-01-03|6|3|0001,1970-01-04|0|4|0001",
        "2100-02-25|4|25|0000,2100-02-26|5|26|0000,2100-02-27|6|27|0000,2100-02-28|0|28|0100,2100-03-01|1|1|1010,2100-03-02|2|2|0001,2100-03-03|3|3|0001",
        "2025-12-29|1|29|0000,2025-12-30|2|30|0010,2025-12-31|3|31|1001,2026-01-01|4|1|0101,2026-01-02|5|2|0001,2026-01-03|6|3|0001,2026-01-04|0|4|0001",
        "2024-02-29+1=2024-03-01",
        "2024-03-01-1=2024-02-29",
        "1999-12-31+1=2000-01-01",
        "2026-12-21-400=2025-11-16",
        "1970-01-01-1=1969-12-31",
        "2026-12-21+3650=2036-12-18",
        "bad[2023-02-29]=nil",
        "bad[2026-13-01]=nil",
        "bad[2026-1-01]=nil",
        "bad[20261201]=nil",
        "bad[]=nil",
        "bad[2026-12-32]=nil",
        "bad[abcd-ef-gh]=nil",
        "bad[2026-00-10]=nil",
        "dist=365",
        "2026-12-21: 3 2400 330.5 12.25",
        "2026-12-20: 1 999 999.0 20.0",
        "2026-12-19: 0 0 nil nil",
        )
    }
}
