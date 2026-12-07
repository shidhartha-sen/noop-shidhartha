package com.noop.ui

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The body clock dial's radial bands may not overlap (#2350).
 *
 * The reported symptom was that the "your clock" arc read as radial hash marks running into the six-hour
 * ticks. Two separate causes: the arc was stroked at the SAME radius the ticks occupy, and its dashes were
 * shorter than the stroke was wide, so each one rendered as a stubby rectangle pointing outwards.
 *
 * Neither is catchable by compiling, and neither is visible in a unit test either. What IS checkable is the
 * arithmetic: given the named radii and widths, no two bands may share space, and a dash must be longer
 * than its stroke is wide. That is the part of "does this look right" a test can honestly own. Whether the
 * result READS well still needs eyes on a device.
 *
 * Twin of the Swift `BodyClockDialLayoutTests`, same numbers, since the two dials are drawn to one spec.
 */
class BodyClockDialLayoutTest {

    /** A band is the radial span a drawn element occupies, from the dial centre outwards. */
    private data class Band(val name: String, val from: Double, val to: Double)

    // The 2026-12 dial: tuned at a 150 dp rim, band offsets a fraction of it.
    private val tunedRim = 150.0
    private val trackWidth = 44.0
    private val capsuleWidth = 32.0
    private val capsuleGlyph = 16.0
    private val referenceWidth = 5.0
    private val faceOffset = 58.0
    private val cardinalTick = 10.0
    private val numeralHalf = 9.0          // half of a two-digit 15 dp numeral's width, rounded up
    private val faceGlyph = 18.0

    /**
     * Mirrors the drawing's named bands, outermost first. The capsule and its glyphs ride INSIDE the track
     * band, which the capsule test below checks separately.
     */
    private fun bands(rim: Double = tunedRim): List<Band> {
        val k = rim / tunedRim
        val face = rim - faceOffset * k
        return listOf(
            Band("track", rim - trackWidth * k, rim),
            Band("reference arc", (rim - 50 * k) - referenceWidth * k / 2, (rim - 50 * k) + referenceWidth * k / 2),
            Band("ticks", face - 4 * k - cardinalTick * k, face - 4 * k),
            Band("numerals", (rim - 84 * k) - numeralHalf * k, (rim - 84 * k) + numeralHalf * k),
            Band("face glyphs", (rim - 108 * k) - faceGlyph * k / 2, (rim - 108 * k) + faceGlyph * k / 2),
        )
    }

    /** Rims a real card can actually be handed, from a narrow split pane up to the tuned size. */
    private val rimsToCheck = listOf(25.0, 40.0, 70.0, 100.0, 150.0, 200.0)

    @Test fun noTwoBandsOverlapAtAnySize() {
        for (rim in rimsToCheck) {
            for ((outerBand, innerBand) in bands(rim).zipWithNext()) {
                val gap = outerBand.from - innerBand.to
                assertTrue(
                    "at rim $rim, ${innerBand.name} runs into ${outerBand.name}: gap is $gap",
                    gap > 0.0,
                )
            }
        }
    }

    /** The innermost element must clear the centre AT EVERY SIZE, not only the tuned one. */
    @Test fun theInnermostBandClearsTheCentreAtAnySize() {
        for (rim in rimsToCheck) {
            val innermost = bands(rim).last()
            assertTrue(
                "at rim $rim, ${innermost.name} reaches the centre (from ${innermost.from})",
                innermost.from > 0.0,
            )
        }
    }

    /** The face's edge sits between the reference arc and the ticks, so the dashes stay on the track side. */
    @Test fun theFaceEdgeSeparatesTheReferenceArcFromTheTicks() {
        for (rim in rimsToCheck) {
            val b = bands(rim)
            val face = rim - faceOffset * rim / tunedRim
            assertTrue("at rim $rim the face covers the reference arc", face < b[1].from)
            assertTrue("at rim $rim the ticks run off the face", face > b[2].to)
        }
    }

    /** The night capsule rides inside the track, and its end glyphs fit inside the capsule. */
    @Test fun theCapsuleAndItsGlyphsFitTheTrack() {
        assertTrue("the capsule spills out of the track", capsuleWidth < trackWidth)
        assertTrue("the bed and alarm spill out of the capsule", capsuleGlyph < capsuleWidth)
    }

    /** A dash shorter than the stroke is wide is not a dash, it is a hash mark pointing outwards (#2350). */
    @Test fun theReferenceDashIsLongerThanItIsWide() {
        val dashLength = 10.0
        assertTrue(
            "a $dashLength dp dash under a $referenceWidth dp stroke reads as a hash mark",
            dashLength > referenceWidth,
        )
    }

    /**
     * The numerals must be a FIXED size scaled with the dial, not an sp size, which follows the system
     * font scale and would grow them into the ticks. Asserted as source on both platforms because a font
     * choice has no unit seam.
     */
    @Test fun theHourNumeralsDoNotScaleWithTheFontSetting() {
        val src = cardSource()
        assertTrue(
            "dial numerals must be sized in dp; sp scales with the system font setting",
            src.contains("labelPaint.textSize = 15.dp.toPx() * scale"),
        )
        // CODE only, for the reason the Swift twin records: a comment naming the thing it warns against
        // will trip an assertion that the thing is absent.
        val code = src.lines().filterNot { it.trimStart().startsWith("//") }
        assertFalse(
            "the sp import should be gone with its last use",
            code.any { it.contains("androidx.compose.ui.unit.sp") },
        )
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
