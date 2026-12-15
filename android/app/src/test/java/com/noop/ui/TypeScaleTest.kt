package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Pins the 2026-11-28 type scale-up: every numeric style grows by [NoopType.NUMBER_SCALE], tiles grow
 * to hold the larger value, and titles step up one notch. Twin of StrandDesignTests/TypeScaleTests.swift.
 */
class TypeScaleTest {

    @Test fun numberStylesScaleUp() {
        assertEquals(1.3f, NoopType.NUMBER_SCALE, 0.0001f)
        assertEquals(34f * 1.3f, NoopType.number(34f).fontSize.value, 0.01f)
    }

    @Test fun tileHoldsTheLargerValue() {
        assertEquals(156f, Metrics.tileHeight.value, 0.01f)
    }

    @Test fun titlesStepUpOneNotch() {
        assertEquals(34f, NoopType.title1.fontSize.value, 0.01f)
        assertEquals(28f, NoopType.title2.fontSize.value, 0.01f)
        assertEquals(20f, NoopType.headline.fontSize.value, 0.01f)
    }

    @Test fun labelsStaySmall() {
        // The overline is a sentence-case label now, at footnote size, not an 11sp tracked cap.
        assertEquals(13f, NoopType.overline.fontSize.value, 0.01f)
        assertEquals(12f, NoopType.caption.fontSize.value, 0.01f)
    }
}
