package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * The body-clock dial numerals and header times follow the system clock format. Twin of the Swift
 * `BodyClockHourLabelTests`, same inputs and expected strings. The times avoid half-minute inputs, where
 * the two platforms' rounding conventions are the only thing that could differ.
 */
class BodyClockHourLabelTest {
    private val hours = listOf(0, 2, 6, 10, 12, 14, 18, 22)

    @Test
    fun twentyFourHourNumeralsReadTwoDigits() {
        assertEquals(
            listOf("00", "02", "06", "10", "12", "14", "18", "22"),
            hours.map { bodyClockHourLabel(it, true) },
        )
    }

    /** No AM/PM on the dial: the sparkles at midnight and the sun at noon carry it. */
    @Test
    fun twelveHourNumeralsAreBareHours() {
        assertEquals(
            listOf("12", "2", "6", "10", "12", "2", "6", "10"),
            hours.map { bodyClockHourLabel(it, false) },
        )
    }

    private val clock = listOf(0.0, 22.0, 6.0, 23.5, 7.25, 12.0, 23.999, 21.76)

    @Test
    fun twentyFourHourTimes() {
        assertEquals(
            listOf("00:00", "22:00", "06:00", "23:30", "07:15", "12:00", "00:00", "21:46"),
            clock.map { bodyClockTimeLabel(it, true, "AM", "PM") },
        )
    }

    @Test
    fun twelveHourTimes() {
        assertEquals(
            listOf("12:00 AM", "10:00 PM", "6:00 AM", "11:30 PM", "7:15 AM", "12:00 PM", "12:00 AM", "9:46 PM"),
            clock.map { bodyClockTimeLabel(it, false, "AM", "PM") },
        )
    }
}
