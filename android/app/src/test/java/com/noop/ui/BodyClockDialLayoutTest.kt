package com.noop.ui

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The body clock dial's radial bands may not overlap (#2350), and the card keeps to its two standing rules:
 * times follow the app's Clock format setting, and the drawing stays flat (no gradient or glow).
 *
 * What a test can honestly own here is arithmetic and source shape: given the named offsets in
 * [BodyClockDialBands], no two bands may share space at any card width. Whether the result READS well
 * still needs eyes on a device.
 *
 * Twin of the Swift `BodyClockDialLayoutTests`, same numbers, since the two dials are drawn to one spec.
 */
class BodyClockDialLayoutTest {

    /** A band is the radial span a drawn element occupies, from the dial centre outwards. */
    private data class Band(val name: String, val from: Double, val to: Double)

    /** Outermost first. */
    private fun bands(rim: Double): List<Band> {
        val k = rim / BodyClockDialBands.TUNED_RIM
        val b = BodyClockDialBands
        return listOf(
            Band("ticks", rim - b.SIX_HOUR_TICK * k, rim),
            Band("numerals", rim - b.NUMERAL_DEPTH * k, rim - (b.SIX_HOUR_TICK + b.NUMERAL_GAP) * k),
            Band("lane", rim - b.LANE_INNER * k, rim - b.LANE_OUTER * k),
            Band("centre disc", 0.0, rim - b.DISC * k),
        )
    }

    /** Rims a real card can actually be handed, from a narrow split pane up to the tuned size. */
    private val rimsToCheck = listOf(40.0, 70.0, 100.0, 120.0, 140.0)

    @Test fun noTwoBandsOverlapAtAnySize() {
        for (rim in rimsToCheck) {
            for ((outerBand, innerBand) in bands(rim).zipWithNext()) {
                val gap = outerBand.from - innerBand.to
                assertTrue("at rim $rim, ${innerBand.name} runs into ${outerBand.name}: gap is $gap", gap > 0.0)
            }
        }
    }

    /** The centre disc must keep a positive radius at every size, or the readout has nowhere to sit. */
    @Test fun theCentreDiscStaysOpenAtAnySize() {
        for (rim in rimsToCheck) {
            assertTrue("at rim $rim the centre disc collapses", bands(rim).last().to > 0.0)
        }
    }

    /** The night arc runs down the lane's middle, so it must be narrower than the lane the window fills. */
    @Test fun theNightArcIsNarrowerThanTheLane() {
        assertTrue(BodyClockDialBands.NIGHT_WIDTH < BodyClockDialBands.LANE_INNER - BodyClockDialBands.LANE_OUTER)
    }

    /** Numerals are sized in dp: sp scales with the system font setting and would grow into the ticks. */
    @Test fun theHourNumeralsDoNotScaleWithTheFontSetting() {
        val code = codeLines()
        assertTrue(code.any { it.contains("textSize = with(density) { 10.dp.toPx() }") })
        assertTrue(code.any { it.contains("textSize = with(density) { 11.dp.toPx() }") })
        assertFalse("the sp import should stay out", code.any { it.contains("androidx.compose.ui.unit.sp") })
    }

    /** Every time on the card follows the app's Clock format setting, not the device switch alone (#1821). */
    @Test fun timesFollowTheAppClockSetting() {
        val code = codeLines()
        assertTrue(code.any { it.contains("ClockPrefs.uses24Hour(context)") })
        assertFalse("the dial must not read the device clock format directly", code.any { it.contains("is24HourFormat") })
    }

    /** The dial is drawn flat: no gradient brushes, no shadow or blur glow, no tinted card. */
    @Test fun theDialIsDrawnFlat() {
        val code = codeLines()
        for (banned in listOf("Brush.", "Gradient", ".shadow(", ".blur(")) {
            assertFalse("$banned adds a glow to a flat dial", code.any { it.contains(banned) })
        }
        // A tinted SURFACE is banned; the label's small glyph carries the metric colour by design
        // (the reference card anatomy), so a `tint =` that belongs to an Icon call is allowed.
        code.forEachIndexed { i, line ->
            if (line.contains("tint =")) {
                val call = code.subList(maxOf(0, i - 4), i).joinToString("\n")
                assertTrue("tint = outside an Icon tints the card surface", call.contains("Icon("))
            }
        }
    }

    /** Source lines with comment-only lines dropped, so prose about a rule cannot trip the rule. */
    private fun codeLines(): List<String> = cardSource().lines().filterNot {
        val t = it.trimStart()
        t.startsWith("//") || t.startsWith("*") || t.startsWith("/**")
    }

    private fun cardSource(): String {
        var root = java.io.File(System.getProperty("user.dir") ?: ".").canonicalFile
        repeat(4) {
            val f = java.io.File(root, "android/app/src/main/java/com/noop/ui/BodyClockDialCard.kt")
            if (f.isFile) return f.readText()
            root = root.parentFile ?: root
        }
        throw IllegalStateException("BodyClockDialCard.kt not found")
    }
}
