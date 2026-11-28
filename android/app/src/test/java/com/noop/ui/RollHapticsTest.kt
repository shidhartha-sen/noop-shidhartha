package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * The haptic schedule for a rolling hero number (2026-11-28 reference look): light ticks every interval
 * strictly before the roll ends, then the caller's firmer landing tap at the duration.
 * Twin of StrandDesignTests/RollHapticsTests.swift.
 */
class RollHapticsTest {

    @Test fun nineHundredMsRollTicksEverySixtyMs() {
        assertEquals((1..14).map { it * 60 }, RollHaptics.tickTimesMs(900))
    }

    @Test fun shortRollGetsOneTick() {
        assertEquals(listOf(60), RollHaptics.tickTimesMs(100, 60))
    }

    @Test fun noDurationNoTicks() {
        assertEquals(emptyList<Int>(), RollHaptics.tickTimesMs(0))
        assertEquals(emptyList<Int>(), RollHaptics.tickTimesMs(900, 0))
    }

    @Test fun durationIsTheSharedRollLength() {
        assertEquals(900, RollHaptics.ROLL_DURATION_MS)
    }
}
