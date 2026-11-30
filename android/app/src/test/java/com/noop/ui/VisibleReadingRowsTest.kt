package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test

/** The Readings table draws the newest five rows until expanded. Twin of the Swift `VisibleReadingRowsTests`. */
class VisibleReadingRowsTest {
    private fun rows(n: Int) = (1..n).map { VitalReadingRow("d$it", "$it", DisplayText.Dynamic("Whoop")) }

    @Test
    fun collapsedShowsTheNewestFive() {
        assertEquals(rows(12).take(5), visibleReadingRows(rows(12), expanded = false))
    }

    @Test
    fun expandedShowsEveryRow() {
        assertEquals(12, visibleReadingRows(rows(12), expanded = true).size)
    }

    @Test
    fun shortListsAreUntouched() {
        assertEquals(rows(3), visibleReadingRows(rows(3), expanded = false))
    }
}
