package com.noop.ui

import com.noop.analytics.VitalBands
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * The Health vital tile's range pill (2026-11-28 reference card) only re-presents the banding the
 * vital already carries: in range → check, out of range → warning, no data or raw SpO₂ → no pill.
 * Twin of the Swift `BodyVitalReading.pillStatus` mapping.
 */
class VitalTilePresentationTest {

    private fun r(band: VitalBands.Band) = VitalBands.Result(band, VitalBands.Basis.PERSONAL, 20)

    @Test fun inRangeIsWithin() {
        assertEquals(RangeStatus.Within, vitalPillStatus("hrv", r(VitalBands.Band.IN_RANGE), caveat = null))
    }

    @Test fun outOfRangeIsElevated() {
        assertEquals(RangeStatus.Elevated, vitalPillStatus("rhr", r(VitalBands.Band.OUT_OF_RANGE), caveat = null))
    }

    @Test fun noDataHasNoPill() {
        assertNull(vitalPillStatus("hrv", r(VitalBands.Band.NO_DATA), caveat = null))
    }

    @Test fun rawSpo2NeverClaimsARange() {
        assertNull(vitalPillStatus("spo2raw", r(VitalBands.Band.IN_RANGE), caveat = null))
    }

    /** #1118: an unverified reading must not wear a green check the caveat contradicts. */
    @Test fun caveatedInRangeIsAWarning() {
        assertEquals(RangeStatus.Elevated, vitalPillStatus("hrv", r(VitalBands.Band.IN_RANGE), caveat = "unverified"))
    }
}
