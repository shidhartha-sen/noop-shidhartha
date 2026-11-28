package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * The reference card's range pill: a green check when the value is within its range, an amber warning
 * otherwise. The pill only renders a status a call site already holds; this pins its colour mapping.
 */
class RangeStatusPillTest {

    @Test fun withinIsGreenCheck() {
        assertEquals(Palette.statusPositive, rangeStatusIconTint(RangeStatus.Within))
    }

    @Test fun elevatedIsAmberWarning() {
        assertEquals(Palette.statusWarning, rangeStatusIconTint(RangeStatus.Elevated))
    }

    @Test fun lowIsAmberWarning() {
        assertEquals(Palette.statusWarning, rangeStatusIconTint(RangeStatus.Low))
    }
}
