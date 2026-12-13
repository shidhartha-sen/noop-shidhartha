package com.noop.ui

import androidx.compose.ui.graphics.Color
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

/**
 * Pins the 2026-11-28 UI refresh: the teal/mint green is retired from the default (non-Classic) palette.
 * Charge and the mint accent world take the Effort blue ramp; the range-pill check takes a true green.
 * Twin of StrandDesignTests/PaletteBlueChargeTests.swift.
 */
class PaletteBlueChargeTest {

    private val teal = listOf(Color(0xFF03E095), Color(0xFF0B9D62), Color(0xFF6BF0B4), Color(0xFF69DDB8))

    @Test fun darkChargeIsEffortBlue() {
        assertEquals(Color(0xFF4090E0), DarkTokens.chargeColor)
        assertEquals(Color(0xFF2A6FB0), DarkTokens.chargeDeep)
        assertEquals(Color(0xFF74B6F0), DarkTokens.chargeBright)
        assertEquals(Color(0xFF4090E0), DarkTokens.chargeGlow)
    }

    @Test fun lightChargeIsEffortBlue() {
        assertEquals(Color(0xFF2A78C8), LightTokens.chargeColor)
        assertEquals(Color(0xFF1E5B96), LightTokens.chargeDeep)
        assertEquals(Color(0xFF5AA0E0), LightTokens.chargeBright)
        assertEquals(Color(0xFF2A78C8), LightTokens.chargeGlow)
    }

    @Test fun recoveryRampIsBlue() {
        assertEquals(DarkTokens.chargeDeep, DarkTokens.recovery000)
        assertEquals(DarkTokens.chargeBright, DarkTokens.recovery100)
        assertEquals(LightTokens.chargeDeep, LightTokens.recovery000)
        assertEquals(LightTokens.chargeBright, LightTokens.recovery100)
    }

    @Test fun statusPositiveIsTrueGreen() {
        assertEquals(Color(0xFF30D158), DarkTokens.statusPositive)
        assertEquals(Color(0xFF248A3D), LightTokens.statusPositive)
    }

    /** The accent is the brand-blue ramp step that carries text at >= 4.5:1 on its mode's cards. */
    @Test fun mintAccentWorldIsBrandBlue() {
        assertEquals(Color(0xFF4897E7), DarkTokens.accent)
        assertEquals(Color(0xFF166EBC), LightTokens.accent)
        assertEquals(Color(0xFF1A2D42), DarkTokens.accentMuted)
        assertEquals(Color(0xFFE6EFFA), LightTokens.accentMuted)
    }

    @Test fun cardFlatAndEdge() {
        assertEquals(Color(0xFF33353C), DarkTokens.cardFlat)
        assertEquals(Color(0xFFFFFFFF), LightTokens.cardFlat)
        // A faint edge in both themes: the charcoal card must stay distinct from the dark canvas
        // (review finding: #232323 on the Apple canvas is ~1.07:1) and white must read on paper.
        assertEquals(Color(0x14FFFFFF), DarkTokens.cardEdge)
        assertEquals(Color(0x0F000000), LightTokens.cardEdge)
    }

    /** Neutrals match NoopVisualStyle on iOS: cool grey light canvas, one hue for the dark greys. */
    @Test fun neutralsMatchApple() {
        assertEquals(Color(0xFFF3F4F6), LightTokens.surfaceBase)
        assertEquals(Color(0xFFE8E9ED), LightTokens.surfaceInset)
        assertEquals(Color(0xFFE4E5E9), LightTokens.hairline)
        assertEquals(Color(0xFFD8DAE0), LightTokens.hairlineStrong)
        assertEquals(Color(0xFF2A2C34), DarkTokens.surfaceRaised)
        assertEquals(Color(0xFF383A43), DarkTokens.hairline)
        assertEquals(Color(0xFF4B4E59), DarkTokens.hairlineStrong)
        assertEquals(Color(0x00000000), DarkTokens.cardShadow)
        assertEquals(Color(0x14000000), LightTokens.cardShadow)
    }

    /** The reference look (2026-11-28): a charcoal canvas the lit glass cards sit on, not pure black. */
    @Test fun darkCanvasIsCharcoal() {
        assertEquals(Color(0xFF1F2023), DarkTokens.surfaceBase)
        assertEquals(Color(0xFF1F2023), DarkTokens.scenicCenter)
        assertEquals(Color(0xFF1F2023), DarkTokens.scenicEdge)
    }

    @Test fun cardIsLitGlass() {
        assertEquals(Color(0xFF33353C), DarkTokens.cardFlat)
        assertEquals(Color(0xFF373940), DarkTokens.cardTop)
        assertEquals(Color(0xFF303238), DarkTokens.cardBottom)
        assertEquals(Color(0x17FFFFFF), DarkTokens.cardHighlight)
        assertEquals(Color(0xFF2E3037), DarkTokens.surfaceInset)
        assertEquals(LightTokens.cardFlat, LightTokens.cardTop)
        assertEquals(LightTokens.cardFlat, LightTokens.cardBottom)
    }

    @Test fun pillFillIsVisibleOnTheCard() {
        // The range pill's capsule must differ from the card it sits on (surfaceInset ≈ card in dark).
        assertEquals(Color(0x1AFFFFFF), DarkTokens.pillFill)
        assertEquals(Color(0x0F000000), LightTokens.pillFill)
    }

    /** Classic keeps its red-to-green readiness ramp, but Recovery's identity colour is the default blue. */
    @Test fun classicChargeIdentityIsBlue() {
        assertEquals(Color(0xFF4090E0), ClassicDark.chargeColor)
        assertEquals(Color(0xFF2A6FB0), ClassicDark.chargeDeep)
        assertEquals(Color(0xFF74B6F0), ClassicDark.chargeBright)
        assertEquals(Color(0xFF2A78C8), ClassicLight.chargeColor)
        assertEquals(Color(0xFF1E5B96), ClassicLight.chargeDeep)
        assertEquals(Color(0xFF5AA0E0), ClassicLight.chargeBright)
    }

    @Test fun noTealLeftInDefaultTokens() {
        for (tokens in listOf(DarkTokens, LightTokens)) {
            val all = tokens.toString()
            for (c in teal) assertFalse("teal $c still present", all.contains(c.toString()))
        }
    }
}
