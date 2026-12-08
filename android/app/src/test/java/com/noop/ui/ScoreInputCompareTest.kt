package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Twin of the Apple `ScoreInputCompareTests`: today against the mean of the 30 days before it. */
class ScoreInputCompareTest {
    @Test fun dayMinusCrossesMonthAndYear() {
        assertEquals("2025-12-31", ScoreInputCompare.dayMinus("2026-01-01", 1))
        assertEquals("2026-02-28", ScoreInputCompare.dayMinus("2026-03-30", 30))
        assertNull(ScoreInputCompare.dayMinus("not-a-day", 1))
    }

    @Test fun priorMeanUsesOnlyTheThirtyDaysBefore() {
        val byDay = mapOf(
            "2026-03-31" to 999.0, // today: excluded
            "2026-03-30" to 10.0,
            "2026-03-01" to 20.0,  // 30 days before: included
            "2026-02-28" to 999.0, // 31 days before: excluded
        )
        assertEquals(15.0, ScoreInputCompare.priorMean(byDay, "2026-03-31")!!, 1e-9)
        assertNull(ScoreInputCompare.priorMean(emptyMap(), "2026-03-31"))
    }

    @Test fun directionHasAOnePercentDeadBand() {
        assertEquals(1, ScoreInputCompare.direction(102.0, 100.0))
        assertEquals(-1, ScoreInputCompare.direction(98.0, 100.0))
        assertEquals(0, ScoreInputCompare.direction(100.5, 100.0))
        assertEquals(0, ScoreInputCompare.direction(null, 100.0))
        assertEquals(0, ScoreInputCompare.direction(5.0, null))
    }

    @Test fun strengthSportsMatchCaseInsensitively() {
        assertTrue(StrengthSports.isStrength("Weightlifting"))
        assertTrue(StrengthSports.isStrength(" Traditional Strength Training "))
        assertFalse(StrengthSports.isStrength("Running"))
    }
}
