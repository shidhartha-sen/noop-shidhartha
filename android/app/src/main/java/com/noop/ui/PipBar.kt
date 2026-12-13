package com.noop.ui

import com.noop.R
import androidx.compose.animation.core.EaseOut
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// MARK: - PipBar (the NOOP count-up progress bar)
//
// Compose port of StrandDesign/PipBar.swift. 2026-11-29: a continuous progress bar — a rounded
// `surfaceInset` track with a single rounded `tint` fill up to the value's fraction. It replaced the
// segmented "pip" look app-wide; the name and API are unchanged so every call site keeps working.
//
// COUNT-UP: on first composition AND on every value change, the fill sweeps from 0 up to the value in
// a quick eased motion (~0.6s), driven by ONE animated fraction. Reduce Motion → the fraction is set
// instantly and the bar renders static at its final frame.
//
// HARD constraints honoured: NO GLOW (flat fills only), TOKENS only (`Palette.surfaceInset`
// track, `tint` fill), crisp high-contrast, public stable API.

// MARK: - PipBar

/**
 * The count-up progress bar. Mirrors iOS `PipBar(value:range:segments:tint:height:)`.
 *
 * @param value the value to display, in [range].
 * @param range the value's domain (mapped to 0…1 across the bar). Defaults to a 0…100 scale.
 * @param segments kept for API stability; the bar is continuous and no longer draws segments.
 * @param tint the fill colour for lit segments (a domain / status / score token).
 * @param height bar height. Default 10dp.
 */
@Composable
fun PipBar(
    value: Float,
    range: ClosedFloatingPointRange<Float> = 0f..100f,
    segments: Int = 24,
    tint: Color,
    height: Dp = 10.dp,
    modifier: Modifier = Modifier,
) {
    val reduced = rememberReduceMotion()

    // The target fill fraction (value mapped into 0…1, clamped).
    val targetFraction = run {
        val lo = range.start
        val hi = range.endInclusive
        if (hi <= lo) 0f else min(max((value - lo) / (hi - lo), 0f), 1f)
    }

    // The single animated driver: a 0…1 fraction the whole bar derives from. One eased sweep moves
    // it 0 → target; Reduce Motion snaps it with no animation.
    var driver by remember { mutableStateOf(if (reduced) targetFraction else 0f) }
    LaunchedEffect(targetFraction, reduced) { driver = targetFraction }

    val animatedFraction by animateFloatAsState(
        targetValue = driver,
        // Quick eased sweep (~0.6s) left→right; instant under Reduce Motion.
        animationSpec = if (reduced) tween(0) else tween(durationMillis = 600, easing = EaseOut),
        label = uiString(R.string.l10n_pip_bar_pipbar_197c22c4),
    )
    val f = if (reduced) targetFraction else animatedFraction

    val axValue = run {
        val v = (value * 10f).roundToInt() / 10f
        if (v % 1f == 0f) v.toInt().toString() else v.toString()
    }

    // 2026-11-29: a continuous progress bar, not segmented pips. A rounded track with one rounded fill that
    // sweeps from 0 to the value. `segments` is kept for API stability and no longer drawn.
    val shape = RoundedCornerShape(percent = 50)
    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(height)
            .clip(shape)
            .background(Palette.surfaceInset)
            .clearAndSetSemantics { contentDescription = axValue },
    ) {
        if (f > 0f) {
            Box(
                modifier = Modifier
                    .fillMaxWidth(f)
                    .widthIn(min = height)
                    .height(height)
                    .clip(shape)
                    .background(tint),
            )
        }
    }
}

// MARK: - PipBarRow (card-ready WHOOP metric row)

/**
 * A card-ready row: UPPERCASE label + big white value/unit on top, the [PipBar] beneath. Matches
 * the WHOOP metric-row type — bold white number with a smaller-weight unit suffix over a tracked
 * overline label. Drop into a card for an instant metric tile. Mirrors iOS `PipBarRow`.
 *
 * @param label the label (rendered uppercased with overline tracking).
 * @param value the value for the bar, in [range].
 * @param range the value's domain.
 * @param tint lit-segment fill colour.
 * @param valueText the big value string shown on top (already formatted, e.g. "87" or "9.0").
 * @param unit optional smaller-weight unit suffix (e.g. "%", "bpm"). null hides it.
 * @param segments segment count, forwarded to the bar.
 */
@Composable
fun PipBarRow(
    label: String,
    value: Float,
    tint: Color,
    valueText: String,
    range: ClosedFloatingPointRange<Float> = 0f..100f,
    unit: String? = null,
    segments: Int = 24,
    modifier: Modifier = Modifier,
) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .clearAndSetSemantics {
                contentDescription = if (unit != null) "$label: $valueText $unit" else "$label: $valueText"
            },
        verticalArrangement = Arrangement.spacedBy(Metrics.space8),
    ) {
        // UPPERCASE label.
        Text(
            text = label.uppercase(),
            style = NoopType.overline,
            color = Palette.textSecondary,
        )

        // Big white value + smaller-weight unit suffix.
        Row(verticalAlignment = Alignment.Bottom) {
            Text(
                text = valueText,
                style = NoopType.number(30f, weight = FontWeight.Bold),
                color = Palette.textPrimary,
            )
            if (unit != null) {
                Text(
                    text = unit,
                    style = NoopType.headline,
                    color = Palette.textTertiary,
                    modifier = Modifier.padding(start = Metrics.space4, bottom = Metrics.space2),
                )
            }
        }

        // The segmented count-up bar.
        PipBar(value = value, range = range, segments = segments, tint = tint)
    }
}
