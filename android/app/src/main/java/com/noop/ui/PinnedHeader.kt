package com.noop.ui

import androidx.compose.foundation.ScrollState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableFloatState
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex

/**
 * The scroll container of the enclosing [ScreenScaffold]: its scroll position and the window y of its
 * viewport's top edge. Null outside a scaffold, where [pinnedOnScroll] does nothing.
 */
internal class ScreenScroll(val state: ScrollState, val viewportTop: MutableFloatState)

internal val LocalScreenScroll = staticCompositionLocalOf<ScreenScroll?> { null }

/** Remembers the [ScreenScroll] a scaffold provides to its content. */
@Composable
internal fun rememberScreenScroll(state: ScrollState): ScreenScroll =
    remember(state) { ScreenScroll(state, mutableFloatStateOf(0f)) }

/**
 * DESIGN_RULES rule 14: keeps a control that sets what the page shows (the metric detail range control)
 * reachable. It sits in the flow until the page scrolls it up to [inset] below the scaffold's top edge,
 * then holds there over a band of [band] while the rest of the page passes beneath. The Compose twin of a
 * SwiftUI `LazyVStack(pinnedViews: [.sectionHeaders])` header.
 *
 * The pin is a draw-time translation read from the scroll position, so it moves in the same frame as the
 * content and costs no recomposition. [inset] defaults to the scaffold's top edge fade, so the pinned
 * control sits below the fade rather than inside it; [bleed] widens the band over the screen padding.
 */
@Composable
internal fun Modifier.pinnedOnScroll(
    band: androidx.compose.ui.graphics.Color,
    inset: Dp = 24.dp,
    bleed: Dp = 28.dp,
    padding: Dp = Metrics.space8,
): Modifier {
    val scroll = LocalScreenScroll.current ?: return this
    // The control's top in scroll-content coordinates: constant while the page scrolls, so the pin can be
    // derived from the scroll position alone at draw time.
    val contentTop = remember { mutableFloatStateOf(Float.NaN) }
    fun pin(insetPx: Float): Float {
        val top = contentTop.floatValue
        if (top.isNaN()) return 0f
        return (scroll.state.value - (top - insetPx)).coerceAtLeast(0f)
    }
    return this
        .zIndex(1f)
        .onGloballyPositioned { coords ->
            // Outer coordinates, before the translation below, so this tracks the control's place in the flow.
            contentTop.floatValue = coords.positionInWindow().y - scroll.viewportTop.floatValue + scroll.state.value
        }
        .graphicsLayer { translationY = pin(inset.toPx()) }
        .drawBehind {
            if (pin(inset.toPx()) <= 0f) return@drawBehind
            // Cover whatever scrolls under the pinned control, from the viewport's top edge (the band itself
            // dissolves in the scaffold's edge fade) to a little below the control.
            val side = bleed.toPx()
            val above = inset.toPx()
            drawRect(
                color = band,
                topLeft = Offset(-side, -above),
                size = Size(size.width + 2 * side, size.height + above + padding.toPx()),
            )
        }
}
