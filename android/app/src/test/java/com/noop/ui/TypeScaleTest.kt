package com.noop.ui

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Pins the shared type scale: Apple's text-style sizes, which StrandFont reads from the iOS text styles,
 * numbers at exactly the size asked for, and a tile that holds its 34sp value. Twin of
 * StrandDesignTests/TypeScaleTests.swift.
 */
class TypeScaleTest {

    @Test fun numbersRenderAtTheSizeAskedFor() {
        assertEquals(34f, NoopType.number(34f).fontSize.value, 0.01f)
        assertEquals(17f, NoopType.bodyNumber.fontSize.value, 0.01f)
    }

    @Test fun tileHoldsTheValue() {
        assertEquals(116f, Metrics.tileHeight.value, 0.01f)
    }

    @Test fun textStylesMatchApplesSizes() {
        assertEquals(34f, NoopType.title1.fontSize.value, 0.01f)
        assertEquals(22f, NoopType.title2.fontSize.value, 0.01f)
        assertEquals(17f, NoopType.headline.fontSize.value, 0.01f)
        assertEquals(17f, NoopType.body.fontSize.value, 0.01f)
        assertEquals(15f, NoopType.subhead.fontSize.value, 0.01f)
        assertEquals(13f, NoopType.footnote.fontSize.value, 0.01f)
        assertEquals(12f, NoopType.caption.fontSize.value, 0.01f)
        assertEquals(12f, NoopType.overline.fontSize.value, 0.01f)
    }
}
