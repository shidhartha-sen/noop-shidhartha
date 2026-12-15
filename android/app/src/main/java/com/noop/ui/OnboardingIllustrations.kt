package com.noop.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * The motifs the onboarding illustrations draw. Simple geometric shapes in palette colours, drawn in
 * code: no brand assets, no bitmaps. Twin of the iOS `OnboardingIllustration`.
 */
internal enum class OnboardingMotif { Strap, Heart, Moon, Signal, Done }

/**
 * A flat onboarding illustration: a soft disc in the raised surface with one motif drawn over it. Colour
 * lives in the motif (the strap's sensor, the heart, the moon), never in the disc.
 */
@Composable
internal fun OnboardingIllustration(motif: OnboardingMotif, modifier: Modifier = Modifier, size: Dp = 168.dp) {
    val disc = Palette.surfaceRaised
    val ring = Palette.hairline
    val ink = Palette.textTertiary
    val accent = Palette.accent
    val heart = Palette.metricRose
    val moon = Palette.restColor
    val positive = Palette.statusPositive
    Canvas(modifier = modifier.size(size)) {
        val c = center
        val r = this.size.minDimension / 2f
        drawCircle(color = disc, radius = r, center = c)
        drawCircle(color = ring, radius = r, center = c, style = Stroke(width = 1.dp.toPx()))
        // A faint inner orbit gives every motif the same quiet frame.
        drawCircle(color = ring, radius = r * 0.72f, center = c, style = Stroke(width = 1.dp.toPx()))
        when (motif) {
            OnboardingMotif.Strap -> drawStrap(c, r, ink, accent)
            OnboardingMotif.Heart -> drawHeart(c, r, heart, ink)
            OnboardingMotif.Moon -> drawMoon(c, r, moon, ink, disc)
            OnboardingMotif.Signal -> drawSignal(c, r, accent, ink)
            OnboardingMotif.Done -> drawDone(c, r, positive)
        }
    }
}

/** A band seen from above: two strap halves and a rounded sensor pod with a lit sensor window. */
private fun DrawScope.drawStrap(c: Offset, r: Float, ink: Color, accent: Color) {
    val bandW = r * 0.46f
    val bandH = r * 1.36f
    drawRoundRect(
        color = ink.copy(alpha = 0.55f),
        topLeft = Offset(c.x - bandW / 2f, c.y - bandH / 2f),
        size = Size(bandW, bandH),
        cornerRadius = CornerRadius(bandW / 2f, bandW / 2f),
    )
    val podW = r * 0.74f
    val podH = r * 0.62f
    drawRoundRect(
        color = ink,
        topLeft = Offset(c.x - podW / 2f, c.y - podH / 2f),
        size = Size(podW, podH),
        cornerRadius = CornerRadius(r * 0.16f, r * 0.16f),
    )
    val winW = podW * 0.46f
    val winH = podH * 0.22f
    drawRoundRect(
        color = accent,
        topLeft = Offset(c.x - winW / 2f, c.y - winH / 2f),
        size = Size(winW, winH),
        cornerRadius = CornerRadius(winH / 2f, winH / 2f),
    )
}

/** A heart with a heartbeat trace running through it. */
private fun DrawScope.drawHeart(c: Offset, r: Float, heart: Color, ink: Color) {
    val s = r * 0.62f
    val path = Path().apply {
        moveTo(c.x, c.y + s * 0.78f)
        cubicTo(c.x - s * 1.25f, c.y - s * 0.05f, c.x - s * 0.62f, c.y - s * 1.0f, c.x, c.y - s * 0.42f)
        cubicTo(c.x + s * 0.62f, c.y - s * 1.0f, c.x + s * 1.25f, c.y - s * 0.05f, c.x, c.y + s * 0.78f)
        close()
    }
    drawPath(path, color = heart)
    val pulse = Path().apply {
        val y = c.y - s * 0.05f
        moveTo(c.x - r * 0.88f, y)
        lineTo(c.x - s * 0.45f, y)
        lineTo(c.x - s * 0.25f, y - s * 0.42f)
        lineTo(c.x + s * 0.02f, y + s * 0.38f)
        lineTo(c.x + s * 0.22f, y - s * 0.16f)
        lineTo(c.x + s * 0.4f, y)
        lineTo(c.x + r * 0.88f, y)
    }
    drawPath(
        pulse,
        color = ink,
        style = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round),
    )
}

/** A crescent moon (a disc with a second disc of the background cut across it) and three small stars. */
private fun DrawScope.drawMoon(c: Offset, r: Float, moon: Color, ink: Color, disc: Color) {
    val mr = r * 0.46f
    drawCircle(color = moon, radius = mr, center = Offset(c.x - r * 0.04f, c.y + r * 0.02f))
    drawCircle(color = disc, radius = mr * 0.86f, center = Offset(c.x + mr * 0.42f, c.y - mr * 0.30f))
    val dot = 2.5.dp.toPx()
    drawCircle(color = ink, radius = dot, center = Offset(c.x + r * 0.42f, c.y + r * 0.30f))
    drawCircle(color = ink, radius = dot * 0.8f, center = Offset(c.x + r * 0.22f, c.y + r * 0.52f))
    drawCircle(color = ink, radius = dot * 1.1f, center = Offset(c.x - r * 0.40f, c.y - r * 0.46f))
}

/** A central dot with three arcs radiating to the right: the strap talking to the phone. */
private fun DrawScope.drawSignal(c: Offset, r: Float, accent: Color, ink: Color) {
    val origin = Offset(c.x - r * 0.30f, c.y)
    drawCircle(color = accent, radius = r * 0.11f, center = origin)
    val stroke = Stroke(width = 2.5.dp.toPx(), cap = StrokeCap.Round)
    listOf(0.30f, 0.52f, 0.74f).forEachIndexed { i, k ->
        val rr = r * k
        drawArc(
            color = if (i == 0) accent else ink,
            startAngle = -45f,
            sweepAngle = 90f,
            useCenter = false,
            topLeft = Offset(origin.x - rr, origin.y - rr),
            size = Size(rr * 2f, rr * 2f),
            style = stroke,
        )
    }
}

/** A filled disc in the success colour carrying a check mark in the page colour. */
private fun DrawScope.drawDone(c: Offset, r: Float, positive: Color) {
    val dr = r * 0.46f
    drawCircle(color = positive, radius = dr, center = c)
    val tick = Path().apply {
        moveTo(c.x - dr * 0.42f, c.y + dr * 0.02f)
        lineTo(c.x - dr * 0.10f, c.y + dr * 0.34f)
        lineTo(c.x + dr * 0.46f, c.y - dr * 0.30f)
    }
    drawPath(
        tick,
        color = Palette.surfaceBase,
        style = Stroke(width = 4.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round),
    )
}
