package com.noop.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseOut
import androidx.compose.animation.core.tween
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity

// MARK: - Chart data transition (2026-11-29)
//
// One smooth, simple motion for every chart when what it shows changes: a range tab, a metric switch,
// a different day. The chart dips to a faint, slightly lowered pose and eases back to full over ~320ms,
// so a swap reads as a deliberate change instead of a jump. Reduce Motion skips it and the new data
// simply appears. Twin of the iOS `chartDataTransition` (StrandDesign/ChartTransition.swift).

/** Timing and pose of the chart data transition, shared with the iOS twin. */
internal object ChartTransitionStyle {
    /** Settle duration. */
    const val DURATION_MS = 320
    /** Opacity of the momentary "changing" pose. */
    const val DIMMED_ALPHA = 0.35f
    /** How far (dp) the chart sits below its resting place in that pose. */
    const val DROP_DP = 6f
}

/**
 * Eases the chart in whenever [key] changes (new range, metric or day). Pass a value that changes when
 * the chart starts showing something else, and NOT when a live sample is appended, such as the first
 * plotted value. The first composition does not animate; only a later change does.
 */
fun Modifier.chartDataTransition(key: Any?): Modifier = composed {
    val reduced = rememberReduceMotion()
    val progress = remember { Animatable(1f) }
    val first = remember { booleanArrayOf(true) }
    LaunchedEffect(key) {
        if (first[0]) { first[0] = false; return@LaunchedEffect }
        if (reduced) return@LaunchedEffect
        progress.snapTo(0f)
        progress.animateTo(1f, tween(ChartTransitionStyle.DURATION_MS, easing = EaseOut))
    }
    val dropPx = with(LocalDensity.current) { ChartTransitionStyle.DROP_DP * density }
    graphicsLayer {
        val p = progress.value
        alpha = ChartTransitionStyle.DIMMED_ALPHA + (1f - ChartTransitionStyle.DIMMED_ALPHA) * p
        translationY = dropPx * (1f - p)
    }
}
