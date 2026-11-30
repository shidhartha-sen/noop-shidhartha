package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Byte-identity pin for the coach's "current time" line: the same cases as the Swift twin
 * `CoachClockTests.transcript()`, pinned to that Swift code's stdout, pasted verbatim.
 */
class CoachClockTest {

    @Test fun transcriptMatchesSwiftOracle() {
        assertEquals(EXPECTED, transcript())
    }

    private fun transcript(): String {
        val out = mutableListOf<String>()
        val cases = listOf(
            Triple(1796066640L, "America/Chicago", -21600),
            Triple(0L, "UTC", 0),
            Triple(-1L, "UTC", 0),
            Triple(951782400L, "Asia/Kolkata", 19800),
            Triple(1709164800L, "Europe/Lisbon", 0),
            Triple(4102444799L, "Pacific/Kiritimati", 50400),
            Triple(-86400L * 365, "America/St_Johns", -12600),
            Triple(1700000000L, "", 3600),
            Triple(253402300799L, "UTC", 0),
        )
        for ((e, z, o) in cases) out.add(CoachClock.nowLine(e, z, o))
        for (o in listOf(0, 19800, -12600, 50400, -3600, 345)) out.add(CoachClock.utcOffset(o))
        for (d in listOf(-719468L, -1L, 0L, 59L, 10957L, 20787L, 2932896L)) {
            val (y, m, dd) = CoachClock.civil(d)
            out.add("$d=$y-$m-$dd")
        }
        return out.joinToString("\n")
    }

    private companion object {
        /** Swift oracle stdout, verbatim. */
        val EXPECTED = """
Current time: Monday, 30 November 2026, 13:24 (America/Chicago, UTC-06:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Thursday, 1 January 1970, 00:00 (UTC, UTC+00:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Wednesday, 31 December 1969, 23:59 (UTC, UTC+00:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Tuesday, 29 February 2000, 05:30 (Asia/Kolkata, UTC+05:30). Use this for today, tonight, last night and how long ago things happened.
Current time: Thursday, 29 February 2024, 00:00 (Europe/Lisbon, UTC+00:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Friday, 1 January 2100, 13:59 (Pacific/Kiritimati, UTC+14:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Tuesday, 31 December 1968, 20:30 (America/St_Johns, UTC-03:30). Use this for today, tonight, last night and how long ago things happened.
Current time: Tuesday, 14 November 2023, 23:13 (UTC+01:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Friday, 31 December 9999, 23:59 (UTC, UTC+00:00). Use this for today, tonight, last night and how long ago things happened.
UTC+00:00
UTC+05:30
UTC-03:30
UTC+14:00
UTC-01:00
UTC+00:05
-719468=0-3-1
-1=1969-12-31
0=1970-1-1
59=1970-3-1
10957=2000-1-1
20787=2026-11-30
2932896=9999-12-31
""".trimIndent()
    }
}
