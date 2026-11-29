package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test

/** The body-clock dial numerals follow the system clock format. Twin of the Swift `BodyClockHourLabelTests`. */
class BodyClockHourLabelTest {
    @Test
    fun twentyFourHourReadsTwoDigits() {
        assertEquals(listOf("00", "06", "12", "18"), listOf(0, 6, 12, 18).map { bodyClockHourLabel(it, true, "AM", "PM") })
    }

    @Test
    fun twelveHourReadsWithAmPm() {
        assertEquals(listOf("12 AM", "6 AM", "12 PM", "6 PM"), listOf(0, 6, 12, 18).map { bodyClockHourLabel(it, false, "AM", "PM") })
    }
}
