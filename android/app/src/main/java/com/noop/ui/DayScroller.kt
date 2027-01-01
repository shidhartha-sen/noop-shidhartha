package com.noop.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsRun
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import kotlin.math.abs

/**
 * A strip of day pills that scrolls like a picker wheel: it follows the finger, flings, and snaps so one
 * pill sits under the marker at its centre. The pill under the marker is the selected day, so the
 * highlight moves while the strip scrolls and each day that passes the marker plays a tick; where the
 * strip will land is always the highlighted pill. Tapping a pill scrolls it to the marker.
 *
 * Fitness and Journal both use it. Twin of the Swift `DayScroller` (Strand/Screens/DayScroller.swift).
 */
internal object DayScrollerSpec {
    val pillWidth = 40.dp
    val markSize = 20.dp

    /** A programmatic jump further than this many pills skips the animation instead of sliding past every day. */
    const val ANIMATE_LIMIT = 21
}

/** One pill. [key] is the day's `yyyy-MM-dd`. */
internal data class DayScrollerDay(
    val key: String,
    val letter: String,
    val dayOfMonth: Int,
    val mark: Mark,
    /** A day that cannot have anything on it yet, drawn faded. */
    val dimmed: Boolean = false,
    val accessibilityLabel: String,
) {
    enum class Mark { ACTIVE, REST, LOGGED, OPEN }
}

/** [days] oldest first. [onSelect] fires with the day under the marker as the strip scrolls, and on tap. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun DayScroller(days: List<DayScrollerDay>, selectedKey: String, onSelect: (String) -> Unit) {
    if (days.isEmpty()) return
    val selectedIndex = days.indexOfFirst { it.key == selectedKey }.coerceAtLeast(0)
    val state = rememberLazyListState(initialFirstVisibleItemIndex = selectedIndex)
    val fling = rememberSnapFlingBehavior(lazyListState = state)
    val haptics = LocalHapticFeedback.current
    val currentDays by rememberUpdatedState(days)
    val currentSelect by rememberUpdatedState(onSelect)
    val currentKey by rememberUpdatedState(selectedKey)
    // True while the strip is being moved by code (a tap, back-to-today, a deep link) rather than the finger,
    // so the days it slides past neither tick nor become the selection on the way.
    var programmatic by remember { mutableStateOf(false) }

    val centeredIndex by remember {
        derivedStateOf {
            val info = state.layoutInfo
            val center = (info.viewportStartOffset + info.viewportEndOffset) / 2
            info.visibleItemsInfo.minByOrNull { abs(it.offset + it.size / 2 - center) }?.index
                ?: state.firstVisibleItemIndex
        }
    }

    // The finger moved a new day under the marker: tick, and make it the selection.
    LaunchedEffect(state) {
        snapshotFlow { centeredIndex }.collect { index ->
            if (programmatic || !state.isScrollInProgress) return@collect
            val day = currentDays.getOrNull(index) ?: return@collect
            if (day.key != currentKey) {
                haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                currentSelect(day.key)
            }
        }
    }

    // The selection changed from outside the scroll: bring that day under the marker.
    LaunchedEffect(selectedIndex) {
        if (state.isScrollInProgress && !programmatic) return@LaunchedEffect
        if (centeredIndex == selectedIndex) return@LaunchedEffect
        programmatic = true
        try {
            if (abs(centeredIndex - selectedIndex) > DayScrollerSpec.ANIMATE_LIMIT) {
                state.scrollToItem(selectedIndex)
            } else {
                state.animateScrollToItem(selectedIndex)
            }
        } finally {
            programmatic = false
        }
    }

    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Metrics.space2),
    ) {
        // The landing marker: whatever sits under it when the strip stops is the selected day.
        Icon(Icons.Filled.ArrowDropDown, contentDescription = null, tint = Palette.effortColor,
            modifier = Modifier.size(Metrics.iconSmall))
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val side = ((maxWidth - DayScrollerSpec.pillWidth) / 2).coerceAtLeast(0.dp)
            LazyRow(
                state = state,
                flingBehavior = fling,
                contentPadding = PaddingValues(horizontal = side),
                horizontalArrangement = Arrangement.spacedBy(Metrics.space8),
                modifier = Modifier
                    .fillMaxWidth()
                    // Fade the ends so the strip reads as something that keeps going.
                    .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                    .drawWithContent {
                        drawContent()
                        drawRect(
                            brush = Brush.horizontalGradient(
                                0f to Color.Transparent, 0.12f to Color.Black,
                                0.88f to Color.Black, 1f to Color.Transparent,
                            ),
                            blendMode = BlendMode.DstIn,
                        )
                    },
            ) {
                itemsIndexed(days, key = { _, d -> d.key }) { index, day ->
                    val highlighted = if (programmatic || !state.isScrollInProgress) day.key == selectedKey else index == centeredIndex
                    DayScrollerPill(day, highlighted) { currentSelect(day.key) }
                }
            }
        }
    }
}

@Composable
private fun DayScrollerPill(day: DayScrollerDay, highlighted: Boolean, onClick: () -> Unit) {
    val shape = RoundedCornerShape(Metrics.cornerPill)
    val fade = if (day.dimmed) 0.6f else 1f
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Metrics.space4),
        modifier = Modifier
            .width(DayScrollerSpec.pillWidth)
            .graphicsLayer { alpha = fade }
            .clip(shape)
            .background(if (highlighted) Palette.surfaceRaised else Palette.cardFlat)
            .border(1.dp, if (highlighted) Palette.hairlineStrong else Palette.cardFlat, shape)
            .clickable(onClick = onClick)
            .semantics {
                contentDescription = day.accessibilityLabel
                selected = highlighted
            }
            .padding(vertical = Metrics.space8),
    ) {
        Text(day.letter, style = NoopType.caption, color = Palette.textTertiary)
        Text(
            day.dayOfMonth.toString(),
            style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold),
            color = if (day.dimmed) Palette.textTertiary else Palette.textPrimary,
        )
        DayScrollerMark(day.mark)
    }
}

@Composable
private fun DayScrollerMark(mark: DayScrollerDay.Mark) {
    val base = Modifier.size(DayScrollerSpec.markSize)
    when (mark) {
        DayScrollerDay.Mark.ACTIVE -> Box(
            base.clip(CircleShape).background(Palette.effortColor.copy(alpha = 0.18f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.AutoMirrored.Filled.DirectionsRun, contentDescription = null, tint = Palette.effortColor,
                modifier = Modifier.size(Metrics.iconTiny))
        }
        DayScrollerDay.Mark.REST -> {
            val dashed = Palette.hairlineStrong
            Box(
                base.drawBehind {
                    drawCircle(
                        color = dashed,
                        radius = size.minDimension / 2 - 1f,
                        style = Stroke(width = 1.5f, pathEffect = PathEffect.dashPathEffect(floatArrayOf(4f, 4f))),
                    )
                },
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.Bedtime, contentDescription = null, tint = Palette.textTertiary,
                    modifier = Modifier.size(Metrics.iconTiny))
            }
        }
        DayScrollerDay.Mark.LOGGED -> Box(
            base.clip(CircleShape).background(Palette.accent),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Filled.Check, contentDescription = null, tint = Palette.surfaceBase,
                modifier = Modifier.size(Metrics.iconTiny))
        }
        DayScrollerDay.Mark.OPEN -> Box(
            base.clip(CircleShape).border(1.5.dp, Palette.hairline, CircleShape),
        )
    }
}
