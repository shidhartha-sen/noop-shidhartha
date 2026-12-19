package com.noop.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Pins the surface baseline in docs/DESIGN_RULES.md (rules 9-12): the page canvas, the one resting card
 * fill, the inset fill for controls inside a card, the hairline, and the card radius and padding. The
 * values are byte-identical to NoopVisualStyle on Apple. Twin of StrandDesignTests/SurfaceTokensTests.swift.
 */
class SurfaceTokensTest {

    @Test fun darkSurfaces() {
        assertEquals(Color(0xFF1F2023), DarkTokens.surfaceBase)
        assertEquals(Color(0xFF33353C), DarkTokens.cardFlat)
        assertEquals(Color(0xFF2E3037), DarkTokens.surfaceInset)
        assertEquals(Color(0xFF373A44), DarkTokens.hairline)
    }

    @Test fun lightSurfaces() {
        assertEquals(Color(0xFFF3F4F6), LightTokens.surfaceBase)
        assertEquals(Color(0xFFFFFFFF), LightTokens.cardFlat)
        assertEquals(Color(0xFFE8E9ED), LightTokens.surfaceInset)
        assertEquals(Color(0xFFD8DAE0), LightTokens.hairline)
    }

    @Test fun cardGeometry() {
        assertEquals(28.dp, Metrics.cardRadius)
        assertEquals(16.dp, Metrics.cardPadding)
    }
}
