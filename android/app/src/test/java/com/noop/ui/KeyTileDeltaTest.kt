package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Locale

/** The Key-Metric tile "vs N-day avg" delta. Expected values match the iOS `keyTileDelta` twin. */
class KeyTileDeltaTest {
    @Test fun needsCurrentAndThreePoints() {
        assertNull(keyTileDelta(null, listOf(1.0, 2.0, 3.0)))
        assertNull(keyTileDelta(5.0, listOf(1.0, 2.0)))
    }

    @Test fun differenceFromWindowMean() {
        // mean 60 -> 64 is +4
        assertEquals(4.0, keyTileDelta(64.0, listOf(58.0, 60.0, 62.0, 60.0))!!, 0.0)
        // mean 52 -> 49 is -3
        assertEquals(-3.0, keyTileDelta(49.0, listOf(50.0, 52.0, 54.0))!!, 0.0)
    }

    @Test fun roundsHalfAwayFromZero() {
        assertEquals(1.0, keyTileDelta(1.5, listOf(1.0, 1.0, 1.0))!!, 0.0)
        assertEquals(-1.0, keyTileDelta(0.5, listOf(1.0, 1.0, 1.0))!!, 0.0)
        assertEquals(0.4, keyTileDelta(15.4, listOf(15.0, 15.0, 15.0), decimals = 1)!!, 1e-9)
    }

    @Test fun tinyDifferenceIsZeroNotNegativeZero() {
        val d = keyTileDelta(60.2, listOf(60.0, 60.0, 60.0))!!
        assertEquals("0", keyTileDeltaText(d, locale = Locale.US))
    }

    @Test fun textIsUnsignedLocaleMagnitude() {
        assertEquals("4", keyTileDeltaText(4.0, locale = Locale.US))
        assertEquals("3", keyTileDeltaText(-3.0, locale = Locale.US))
        assertEquals("1,240", keyTileDeltaText(1240.0, locale = Locale.US))
        assertEquals("0,4", keyTileDeltaText(0.4, decimals = 1, locale = Locale.GERMANY))
    }
}
