package com.noop.analytics

import com.noop.data.HrSample
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Twin of Swift `HRZoneSplitTests`: the same probe, the same expected buckets and split. */
class HRZoneSplitTest {
    /** bpm values straddling every Edwards threshold from both sides (the EffortScoreFunnelTest probe). */
    private val zoneProbe = listOf(60, 60, 60, 119, 120, 131, 132, 143, 144, 155, 156, 167, 168)

    /** The probe twice over, one minute apart: 26 readings spanning 25 minutes, past the sparse-stream gate. */
    private fun dayOfProbe() = (zoneProbe + zoneProbe).mapIndexed { i, bpm ->
        HrSample(deviceId = "d", ts = 1_700_000_000L + i * 60L, bpm = bpm)
    }

    @Test
    fun `day zone minutes bucket a scorable day`() {
        assertEquals(
            listOf(8.0, 4.0, 4.0, 4.0, 4.0, 2.0),
            StrainScorer.dayZoneMinutes(dayOfProbe(), maxHR = 180.0, restingHR = 60.0),
        )
    }

    @Test
    fun `day zone minutes refuse what the strain score refuses`() {
        val thin = dayOfProbe().take(10)
        assertNull(StrainScorer.dayZoneMinutes(thin, maxHR = 180.0, restingHR = 60.0))
        assertNull(StrainScorer.strain(thin, maxHR = 180.0, restingHR = 60.0))
        assertNull(StrainScorer.dayZoneMinutes(dayOfProbe(), maxHR = 60.0, restingHR = 60.0))
    }

    @Test
    fun `split folds zones 1-3 and 4-5 and leaves below-zone time out`() {
        assertEquals(Pair(12.0, 6.0), HRZoneSplit.split(listOf(8.0, 4.0, 4.0, 4.0, 4.0, 2.0)))
        assertNull(HRZoneSplit.split(null))
        assertNull(HRZoneSplit.split(listOf(1.0, 2.0)))
    }
}
