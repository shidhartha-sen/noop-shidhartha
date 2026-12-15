package com.noop.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

// Shared metric tile + two-column grid for the Sleep, Stress and Health screens, in the reference card
// anatomy: a glyph tinted with the metric colour and a plain sentence-case label, one large value with a
// small grey unit, an optional coloured delta or a grey caption, and the metric's own recent series as an
// area graph pinned to the foot. The card itself stays neutral; colour lives in the glyph, delta and graph.
// Twin of the Apple `AreaMetricTile` (SleepStressHealthTiles.swift).

/** The change a tile reports against its own recent average, already rounded, plus how to read it. */
internal data class TileDelta(val value: Double, val text: String, val color: Color)

/**
 * The tile's "vs recent average" delta from a series, via the same [keyTileDelta] rule the Today tiles
 * use (three or more points, rounded half away from zero). Null when there is no current value or too
 * little history, so the tile simply draws no delta.
 */
internal fun tileDeltaFor(
    current: Double?,
    series: List<Double>,
    polarity: DeltaPolarity,
    decimals: Int = 0,
): TileDelta? {
    val d = keyTileDelta(current, series, decimals) ?: return null
    val color = when {
        d == 0.0 || polarity == DeltaPolarity.NEUTRAL -> Palette.textSecondary
        (d > 0) == (polarity == DeltaPolarity.HIGHER_IS_BETTER) -> Palette.statusPositive
        else -> Palette.statusWarning
    }
    return TileDelta(d, keyTileDeltaText(d, decimals), color)
}

/** A small filled direction triangle for a delta, drawn (not typed) so it centres at any font scale. */
@Composable
private fun TileDeltaTriangle(up: Boolean, color: Color) {
    Canvas(Modifier.size(width = 8.dp, height = 7.dp)) {
        val path = Path().apply {
            if (up) {
                moveTo(size.width / 2f, 0f); lineTo(size.width, size.height); lineTo(0f, size.height)
            } else {
                moveTo(0f, 0f); lineTo(size.width, 0f); lineTo(size.width / 2f, size.height)
            }
            close()
        }
        drawPath(path, color)
    }
}

/**
 * One metric tile. [delta] (with [deltaSuffix], e.g. "vs 14-day avg") reads in green or amber; [caption]
 * is the grey supporting line. [spark] draws as an [AreaSparkline] in [tint] when it has two or more points.
 * A non-null [onClick] makes the whole card tappable.
 */
@Composable
internal fun AreaMetricTile(
    label: String,
    value: String,
    icon: ImageVector?,
    tint: Color,
    modifier: Modifier = Modifier,
    unit: String? = null,
    valueColor: Color = Palette.textPrimary,
    caption: String? = null,
    delta: TileDelta? = null,
    deltaSuffix: String? = null,
    spark: List<Double> = emptyList(),
    onClick: (() -> Unit)? = null,
) {
    val interaction = remember { MutableInteractionSource() }
    val base = if (onClick != null) {
        modifier
            .liquidPress(interaction)
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
    } else {
        modifier
    }
    Column(
        modifier = base
            .heightIn(min = Metrics.tileHeight)
            .clip(RoundedCornerShape(Metrics.cardRadius))
            .frostedCardSurface(cornerRadius = Metrics.cardRadius)
            .padding(Metrics.cardPadding)
            .semantics(mergeDescendants = true) {},
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Metrics.space6),
        ) {
            if (icon != null) Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(16.dp))
            Text(label, style = NoopType.subhead, color = Palette.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.height(Metrics.space8))
        Row(verticalAlignment = Alignment.Bottom) {
            AutoSizeValue(
                value,
                style = NoopType.number(26f, FontWeight.Bold),
                color = valueColor,
                minScale = 0.5f,
                modifier = Modifier.weight(1f, fill = false),
            )
            if (unit != null) {
                Text(
                    unit, style = NoopType.subhead, color = Palette.textTertiary, maxLines = 1,
                    modifier = Modifier.padding(start = Metrics.space4, bottom = 3.dp),
                )
            }
        }
        if (delta != null) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Metrics.space4),
                modifier = Modifier.padding(top = Metrics.space2),
            ) {
                if (delta.value != 0.0) TileDeltaTriangle(up = delta.value > 0, color = delta.color)
                Text(
                    delta.text,
                    style = NoopType.footnote.copy(fontWeight = FontWeight.SemiBold),
                    color = delta.color,
                    maxLines = 1,
                )
                if (deltaSuffix != null) {
                    Text(
                        deltaSuffix, style = NoopType.footnote, color = Palette.textTertiary,
                        maxLines = 1, overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
        if (caption != null) {
            Text(
                caption, style = NoopType.footnote, color = Palette.textTertiary,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(top = Metrics.space2),
            )
        }
        Spacer(Modifier.weight(1f).heightIn(min = Metrics.space10))
        if (spark.size >= 2) {
            AreaSparkline(values = spark, color = tint, modifier = Modifier.fillMaxWidth().height(32.dp))
        }
    }
}

/** Lays tiles out two to a row, heights equalised per row; an odd last tile keeps half the width. */
@Composable
internal fun MetricTileGrid(tiles: List<@Composable (Modifier) -> Unit>, modifier: Modifier = Modifier) {
    Column(modifier = modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(Metrics.gap)) {
        tiles.chunked(2).forEach { rowTiles ->
            Row(
                modifier = Modifier.height(IntrinsicSize.Max),
                horizontalArrangement = Arrangement.spacedBy(Metrics.gap),
            ) {
                rowTiles.forEach { it(Modifier.weight(1f).fillMaxHeight()) }
                if (rowTiles.size == 1) Spacer(Modifier.weight(1f))
            }
        }
    }
}

/**
 * A flat single-value progress bar: a [Palette.surfaceInset] track with one [tint] fill to [frac] (0..1),
 * pill-ended, with no sheen, slosh or glow. Replaces the liquid tube on the Sleep, Stress and Health cards.
 */
@Composable
internal fun FlatBar(
    frac: Double,
    tint: Color,
    modifier: Modifier = Modifier,
    height: androidx.compose.ui.unit.Dp = Metrics.space8,
) {
    val f = frac.coerceIn(0.0, 1.0).toFloat()
    androidx.compose.foundation.layout.Box(
        modifier = modifier
            .height(height)
            .clip(RoundedCornerShape(50))
            .background(Palette.surfaceInset),
    ) {
        if (f > 0f) {
            androidx.compose.foundation.layout.Box(
                Modifier.fillMaxWidth(f).fillMaxHeight().clip(RoundedCornerShape(50)).background(tint),
            )
        }
    }
}
