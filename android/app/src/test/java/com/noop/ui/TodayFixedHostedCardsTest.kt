package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test

/** Home always shows the stress monitor under the metric tiles. Twin of the Swift `TodayFixedHostedCardsTests`. */
class TodayFixedHostedCardsTest {
    @Test
    fun stressMonitorIsFixedOnHome() {
        assertEquals(listOf(HostedCard.STRESS_TODAY), TODAY_FIXED_HOSTED_CARDS)
    }
}
