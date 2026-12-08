package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test

/** The body-clock dial numerals follow the app's clock format. Twin of the Swift `BodyClockHourLabelTests`. */
class BodyClockHourLabelTest {
    @Test
    fun twentyFourHourReadsTwoDigits() {
        assertEquals(listOf("00", "06", "12", "18"), listOf(0, 6, 12, 18).map { bodyClockHourLabel(it, true, "AM", "PM") })
    }

    @Test
    fun twelveHourReadsWithAmPm() {
        assertEquals(listOf("12 AM", "6 AM", "12 PM", "6 PM"), listOf(0, 6, 12, 18).map { bodyClockHourLabel(it, false, "AM", "PM") })
    }

    /** On a 12-hour clock the three-hour numerals drop AM/PM so the widest label clears the lane. */
    @Test
    fun twelveHourThreeHourMarksAreBare() {
        assertEquals(listOf("3", "9", "3", "9"), listOf(3, 9, 15, 21).map { bodyClockHourLabel(it, false, "AM", "PM", withPeriod = false) })
        assertEquals("15", bodyClockHourLabel(15, true, "AM", "PM", withPeriod = false))
    }
}
