package com.noop.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.noop.analytics.FitnessOverview
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * The Fitness tab's own colours and measures. They belong to this tab only: the rest of the app keeps
 * [Palette] and [Metrics]. In dark mode the surfaces and text fall back to the app's own, and the data
 * colours stay as they are. Twin of Apple's `FitnessStyle` (StrandDesign).
 */
internal object FitnessStyle {
    private fun pick(light: Long, dark: Color): Color = if (Palette.isLight) Color(light) else dark

    val page get() = pick(0xFFF6F8FC, Palette.surfaceBase)
    val card get() = pick(0xFFFFFFFF, Palette.cardFlat)
    val border get() = pick(0xFFE6E7EA, Palette.hairline)
    val divider get() = pick(0xFFE1E2E5, Palette.hairline)
    val controlFill get() = pick(0xFFEFEFF2, Color(0xFF3F4149))
    val textPrimary get() = pick(0xFF212325, Palette.textPrimary)
    val textSecondary get() = pick(0xFF5C5D60, Palette.textSecondary)
    val textTertiary get() = pick(0xFF8E8E93, Palette.textTertiary)

    /** Unfilled wheel rings, focus bars. */
    val track get() = pick(0xFFF3F6F6, Color(0xFF3F4149))

    // Calendar cells.
    val restDay get() = pick(0xFFC5C5C5, Color(0xFF5A5D66))
    val futureDay get() = pick(0xFFE5E5E5, Color(0xFF44464E))
    val outsideDay get() = pick(0xFFF2F4F4, Color(0xFF3A3C43))
    val one = Color(0xFFA4DD5D)
    val two = Color(0xFF64C08F)
    val many = Color(0xFF04AAC4)
    val today = Color(0xFF1278D2)

    // Chart lines.
    val lineStart = Color(0xFFFFC05C)
    val lineEnd = Color(0xFFF9688F)
    val previousLine get() = pick(0xFFC9C5C9, Color(0xFF7D7F88))
    val above = Color(0xFFFAA627)
    val within = Color(0xFF66C090)
    val below = Color(0xFF9DB4F7)
    val band get() = pick(0xFFE4F6EA, Color(0xFF3A4A44))
    val purple = Color(0xFFA18FF4)
    val pink = Color(0xFFF066A2)
    val teal = Color(0xFF62BAB4)
    val focusStart = Color(0xFF7EDEDE)
    val focusEnd = Color(0xFF60D8E8)
    val stepStart = Color(0xFFAED8D4)
    val stepEnd = Color(0xFF5B9BF5)

    // The wheel: value text and fills by ring level.
    val yellow = Color(0xFFFFC700)
    val yellowText = Color(0xFFF6C60A)
    val greenText = Color(0xFF84CC20)
    val greenTint get() = pick(0xFFD9F0BC, Color(0xFF5B7340))
    val tealTints get() = listOf(
        pick(0xFFCDEAE6, Color(0xFF3F5B5C)), pick(0xFFB4DEDA, Color(0xFF4D7575)), pick(0xFF90D2CC, Color(0xFF5E9695)),
    )
    val tealDeep = Color(0xFF54BABA)

    // The lifting screens.
    val sheet get() = pick(0xFFF8F7FC, Palette.surfaceBase)
    val sheetCool get() = pick(0xFFDEE9F3, Color(0xFF1C2733))
    val sheetWarm get() = pick(0xFFF9E3D6, Color(0xFF33241D))
    val sheetGold get() = pick(0xFFFBEBDB, Color(0xFF2E271D))
    /** The page under white cards on a white sheet. Dark keeps the sheet's own colour, or the cards would vanish. */
    val sheetPlain: Color get() = if (Palette.isLight) Color.White else sheet
    val cardEdge: Color get() = if (Palette.isLight) Color(0x12202040) else Color(0x14FFFFFF)
    val cardBack get() = pick(0x99FFFFFF, Palette.cardFlat.copy(alpha = 0.6f))
    val glass: Color get() = if (Palette.isLight) Color(0x73FFFFFF) else Palette.cardFlat.copy(alpha = 0.7f)
    val inputFill get() = pick(0xFFF5F5F6, Color(0xFF34363D))
    val solid get() = pick(0xFF212325, Color(0xFFF2F2F5))
    val onSolid get() = pick(0xFFFFFFFF, Color(0xFF17181B))
    val doneFill get() = pick(0xFFDDEEE5, Color(0xFF26382F))
    val doneText = Color(0xFF7CC492)
    val finishFill get() = pick(0xFFF5DED6, Color(0xFF46302A))
    val finishText = Color(0xFFE0744A)
    val superset = Color(0xFF5E97DB)
    val warmup = Color(0xFFF5A742)
    val danger = Color(0xFFE5533D)

    val cardRadius = 16.dp
    val cardPadding = 15.dp
    val pagePadding = 20.dp
    val cardGap = 8.dp
    val sectionGap = 32.dp
    val controlSize = 32.dp
    val controlRadius = 9.dp
    val wheelRadius = 79.dp
}

/** The tab's white card: a soft lift in light mode, flat in dark. */
@Composable
internal fun FitnessCard(
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    padding: Dp = FitnessStyle.cardPadding,
    content: @Composable ColumnScope.() -> Unit,
) {
    val shape = RoundedCornerShape(FitnessStyle.cardRadius)
    val lift = if (Palette.isLight) {
        Modifier.shadow(3.dp, shape, ambientColor = Color(0x33203040), spotColor = Color(0x40203040))
    } else {
        Modifier
    }
    Column(
        modifier = modifier
            .then(lift)
            .clip(shape)
            .background(FitnessStyle.card)
            .then(if (onClick != null) Modifier.clickable(role = Role.Button, onClick = onClick) else Modifier)
            .padding(padding),
        content = content,
    )
}

/** A card's title row: grey icon, grey title, and the mark at its right edge (an arrow, or a picker). */
@Composable
internal fun FitnessCardTitle(icon: ImageVector, title: String, trailing: ImageVector?) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space4),
        modifier = Modifier.fillMaxWidth(),
    ) {
        Icon(icon, contentDescription = null, tint = FitnessStyle.textTertiary, modifier = Modifier.size(Metrics.space14))
        Text(
            title,
            style = NoopType.subhead.copy(fontWeight = FontWeight.Medium),
            color = FitnessStyle.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        trailing?.let {
            Icon(it, contentDescription = null, tint = FitnessStyle.textTertiary, modifier = Modifier.size(Metrics.space14))
        }
    }
}

/** A small square or round control: the header's "+", the template section's "…" and "+". */
@Composable
internal fun FitnessControl(icon: ImageVector, label: String, outlined: Boolean, onClick: () -> Unit) {
    val shape = RoundedCornerShape(if (outlined) FitnessStyle.controlRadius else FitnessStyle.controlSize / 2)
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(FitnessStyle.controlSize)
            .clip(shape)
            .background(if (outlined) FitnessStyle.card else FitnessStyle.controlFill)
            .then(if (outlined) Modifier.border(Metrics.divider, FitnessStyle.border, shape) else Modifier)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
    ) {
        Icon(icon, contentDescription = null, tint = if (outlined) FitnessStyle.textPrimary else FitnessStyle.textSecondary, modifier = Modifier.size(Metrics.iconSmall))
    }
}

// MARK: - Calendar

@Composable
internal fun FitnessMonth(month: FitnessOverview.Month, title: String, weekdays: List<String>, modifier: Modifier = Modifier) {
    Column(modifier) {
        Text(title, style = NoopType.footnote.copy(fontWeight = FontWeight.Medium), color = FitnessStyle.textSecondary)
        Row(Modifier.fillMaxWidth().padding(top = Metrics.space10, bottom = Metrics.space4)) {
            weekdays.forEach {
                Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                    Text(it, style = NoopType.number(10f, FontWeight.Medium), color = FitnessStyle.restDay, maxLines = 1)
                }
            }
        }
        month.cells.chunked(7).forEach { week ->
            Row(Modifier.fillMaxWidth().height(17.dp), verticalAlignment = Alignment.CenterVertically) {
                week.forEach { cell -> Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { DayCell(cell) } }
            }
        }
    }
}

@Composable
private fun DayCell(cell: FitnessOverview.Cell) {
    val color = when (cell.mark) {
        FitnessOverview.DayMark.OUTSIDE -> FitnessStyle.outsideDay
        FitnessOverview.DayMark.REST -> FitnessStyle.restDay
        FitnessOverview.DayMark.ONE -> FitnessStyle.one
        FitnessOverview.DayMark.TWO -> FitnessStyle.two
        FitnessOverview.DayMark.MANY -> FitnessStyle.many
        FitnessOverview.DayMark.FUTURE -> FitnessStyle.futureDay
    }
    val lit = cell.mark == FitnessOverview.DayMark.ONE || cell.mark == FitnessOverview.DayMark.TWO ||
        cell.mark == FitnessOverview.DayMark.MANY
    Canvas(Modifier.size(width = 15.dp, height = 7.dp)) {
        val r = CornerRadius(2.5.dp.toPx())
        if (lit) {
            // The soft halo behind an active day.
            for (step in 1..3) {
                val grow = step * 1.2.dp.toPx()
                drawRoundRect(
                    color.copy(alpha = 0.12f), topLeft = Offset(-grow, -grow),
                    size = Size(size.width + 2 * grow, size.height + 2 * grow), cornerRadius = CornerRadius(r.x + grow),
                )
            }
        }
        drawRoundRect(color, cornerRadius = r)
        if (cell.isToday) {
            val out = 2.dp.toPx()
            drawRoundRect(
                FitnessStyle.today, topLeft = Offset(-out, -out), size = Size(size.width + 2 * out, size.height + 2 * out),
                cornerRadius = CornerRadius(r.x + out), style = Stroke(1.dp.toPx()),
            )
            val dot = Offset(size.width + 1.5.dp.toPx(), -1.5.dp.toPx())
            drawCircle(FitnessStyle.card, 3.2.dp.toPx(), dot)
            drawCircle(FitnessStyle.stepEnd, 2.4.dp.toPx(), dot)
        }
    }
}

/** A coloured dot and its label, under the calendar. */
@Composable
internal fun FitnessLegend(color: Color, label: String) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space4)) {
        Box(Modifier.size(5.dp).clip(RoundedCornerShape(Metrics.cornerPill)).background(color))
        Text(label, style = NoopType.caption, color = FitnessStyle.textTertiary, maxLines = 1)
    }
}

// MARK: - Lines

/** A line's last point: a soft glow, a white ring and a solid centre. */
private fun DrawScope.endDot(at: Offset, color: Color, radius: Float = 3.6.dp.toPx()) {
    drawCircle(Brush.radialGradient(listOf(color.copy(alpha = 0.45f), color.copy(alpha = 0f)), at, radius * 3.2f), radius * 3.2f, at)
    drawCircle(FitnessStyle.card, radius * 1.45f, at)
    drawCircle(color, radius, at)
}

private fun DrawScope.strokeOf(width: Dp = 2.dp) = Stroke(width.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)

private fun pathOf(points: List<Offset>): Path = Path().apply {
    points.forEachIndexed { i, p -> if (i == 0) moveTo(p.x, p.y) else lineTo(p.x, p.y) }
}

/** [points] closed down to [bottom], for the fade under a line. */
private fun areaOf(points: List<Offset>, bottom: Float): Path = pathOf(points).apply {
    lineTo(points.last().x, bottom)
    lineTo(points.first().x, bottom)
    close()
}

/** Running time active: this window over the one before it, with a ring on each active day. */
@Composable
internal fun ActivityTotalChart(summary: FitnessOverview.ActivitySummary, topSeconds: Int, modifier: Modifier = Modifier) {
    val current = summary.cumulativeS
    val previous = summary.previousCumulativeS
    val top = maxOf(topSeconds, 1)
    val hollow = FitnessStyle.card
    Canvas(modifier) {
        val inset = 5.dp.toPx()
        val w = size.width - inset * 2
        val h = size.height - inset * 2
        fun at(i: Int, v: Int, count: Int) =
            Offset(inset + w * i / (count - 1).coerceAtLeast(1), inset + h * (1f - v.toFloat() / top))
        if (previous.size > 1) {
            drawPath(pathOf(previous.mapIndexed { i, v -> at(i, v, previous.size) }), FitnessStyle.previousLine, style = strokeOf())
        }
        if (current.size < 2) return@Canvas
        val line = current.mapIndexed { i, v -> at(i, v, current.size) }
        drawPath(
            areaOf(line, size.height),
            Brush.verticalGradient(listOf(FitnessStyle.lineEnd.copy(alpha = 0.20f), FitnessStyle.lineEnd.copy(alpha = 0.04f))),
        )
        val along = Brush.horizontalGradient(listOf(FitnessStyle.lineStart, FitnessStyle.lineEnd), startX = inset, endX = inset + w * 0.6f)
        drawPath(pathOf(line), along, style = strokeOf(2.2.dp))
        for (i in summary.activeDays) {
            if (i == current.size - 1) continue
            drawCircle(hollow, 2.6.dp.toPx(), line[i])
            drawCircle(along, 2.9.dp.toPx(), line[i], style = Stroke(1.6.dp.toPx()))
        }
        endDot(line.last(), FitnessStyle.lineEnd, 4.dp.toPx())
    }
}

/** The day ticks under the activity chart, the labelled ones darker. */
@Composable
internal fun DayTicks(count: Int, marked: Set<Int>, modifier: Modifier = Modifier) {
    Canvas(modifier.height(4.dp)) {
        val inset = 5.dp.toPx()
        val w = size.width - inset * 2
        for (i in 0 until count) {
            val x = inset + w * i / (count - 1).coerceAtLeast(1)
            drawLine(
                if (i in marked) FitnessStyle.textTertiary else FitnessStyle.divider,
                Offset(x, 0f), Offset(x, size.height), 1.dp.toPx(), StrokeCap.Round,
            )
        }
    }
}

/** Each day's strain against its own target, which is drawn as one level band. */
@Composable
internal fun StrainBandChart(performance: FitnessOverview.StrainPerformance, modifier: Modifier = Modifier) {
    val points = performance.points
    Canvas(modifier) {
        val inset = 6.dp.toPx()
        val low = minOf(-0.6, points.minOf { it.position }).toFloat()
        val high = maxOf(1.6, points.maxOf { it.position }).toFloat()
        val h = size.height - inset * 2
        fun y(p: Float) = inset + h * (high - p) / (high - low)
        val span = (FitnessOverview.WINDOW_DAYS - 1).toFloat()
        val w = size.width - inset * 2
        val line = points.map { Offset(inset + w * it.index / span, y(it.position.toFloat())) }
        val top = y(1f)
        val bottom = y(0f)
        drawRect(FitnessStyle.band, Offset(0f, top), Size(size.width - inset, bottom - top))
        val path = pathOf(line)
        if (line.size > 1) {
            clipRect(bottom = top) { drawPath(path, FitnessStyle.above, style = strokeOf()) }
            clipRect(top = top, bottom = bottom) { drawPath(path, FitnessStyle.within, style = strokeOf()) }
            clipRect(top = bottom) { drawPath(path, FitnessStyle.below, style = strokeOf()) }
        }
        endDot(line.last(), againstColor(performance.latest))
    }
}

/** The colour a strain standing takes in both the chart and its label. */
internal fun againstColor(against: FitnessOverview.Against): Color = when (against) {
    FitnessOverview.Against.ABOVE -> FitnessStyle.above
    FitnessOverview.Against.WITHIN -> FitnessStyle.within
    FitnessOverview.Against.BELOW -> FitnessStyle.below
}

/**
 * A plain trend line with an end dot. [usual] is a second, faint line on the same scale. [bleed] runs the
 * line to the left edge, for a card whose chart has no margin there.
 */
@Composable
internal fun TrendLine(
    values: List<Double>,
    start: Color,
    end: Color,
    modifier: Modifier = Modifier,
    usual: List<Double> = emptyList(),
    dot: Color = end,
    fade: Boolean = true,
    bleed: Boolean = false,
) {
    if (values.isEmpty()) return
    Canvas(modifier) {
        val inset = 8.dp.toPx()
        val all = values + usual
        val low = all.min()
        val range = (all.max() - low).takeIf { it > 0 } ?: 1.0
        val left = if (bleed) 0f else 2.dp.toPx()
        val w = size.width - left - inset
        val h = size.height - inset * 2
        fun place(v: List<Double>) = v.mapIndexed { i, x ->
            val fx = if (v.size == 1) 1f else i.toFloat() / (v.size - 1)
            Offset(left + w * fx, inset + h * (1f - ((x - low) / range).toFloat()))
        }
        if (usual.size > 1) drawPath(pathOf(place(usual)), start.copy(alpha = 0.3f), style = strokeOf(1.5.dp))
        val line = place(values)
        if (line.size > 1) {
            if (fade) {
                drawPath(areaOf(line, size.height), Brush.verticalGradient(listOf(end.copy(alpha = 0.12f), end.copy(alpha = 0f))))
            }
            drawPath(pathOf(line), Brush.horizontalGradient(listOf(start, end), startX = left, endX = left + w), style = strokeOf())
        }
        endDot(line.last(), dot)
    }
}

/** The three cardio-focus bars, largest first. */
@Composable
internal fun FocusBars(shares: List<Double>) {
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.space8)) {
        shares.forEach { share ->
            Canvas(Modifier.fillMaxWidth().height(8.dp)) {
                val r = CornerRadius(3.dp.toPx())
                drawRoundRect(FitnessStyle.track, cornerRadius = r)
                if (share > 0) {
                    val w = (size.width * share.toFloat()).coerceAtLeast(size.height)
                    drawRoundRect(
                        Brush.horizontalGradient(listOf(FitnessStyle.focusStart, FitnessStyle.focusEnd), endX = w),
                        size = Size(w, size.height), cornerRadius = r,
                    )
                }
            }
        }
    }
}

// MARK: - The wheel

/** One sector's label: its figure over its name, both drawn outside the wheel. */
internal data class WheelLabel(val value: String, val name: String)

/** Six sectors of four rings, filled from the centre out. [levels] and [labels] are in wheel order. */
@Composable
internal fun RegionWheel(levels: List<Int>, labels: List<WheelLabel>, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(262.dp), contentAlignment = Alignment.Center) {
        Canvas(Modifier.size(FitnessStyle.wheelRadius * 2)) {
            val outer = size.minDimension / 2
            val hole = outer * 0.15f
            val step = (outer - hole) / RINGS
            val gap = 2.dp.toPx()
            // Each segment is drawn smaller by this much and then outlined by it, which rounds its corners.
            val round = 1.5.dp.toPx()
            val outline = Stroke(round * 2, join = StrokeJoin.Round)
            levels.forEachIndexed { sector, level ->
                val middle = sector * 60f - 90f
                for (ring in 0 until RINGS) {
                    val inner = hole + step * ring + gap / 4 + round
                    val path = sectorPath(center, inner, hole + step * (ring + 1) - gap / 4 - round, middle, gap + round * 2)
                    val brush = ringBrush(level, ring, center, outer)
                    drawPath(path, brush)
                    drawPath(path, brush, style = outline)
                }
            }
        }
        labels.forEachIndexed { i, label ->
            val (x, y) = LABEL_OFFSETS[i]
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = Modifier.offset(x.dp, y.dp).width(104.dp).semantics(mergeDescendants = true) {},
            ) {
                Text(label.value, style = NoopType.number(15f), color = levelColor(levels[i]), maxLines = 1)
                Text(
                    label.name,
                    style = NoopType.footnote.copy(fontWeight = FontWeight.Medium),
                    color = FitnessStyle.textSecondary,
                    maxLines = 1,
                )
            }
        }
    }
}

private const val RINGS = 4

/** Where each sector's label sits from the wheel's centre, clockwise from the top. */
private val LABEL_OFFSETS = listOf(0 to -106, 111 to -62, 111 to 62, 0 to 106, -111 to 62, -111 to -62)

private fun levelColor(level: Int): Color = when (level) {
    0 -> FitnessStyle.textTertiary
    1 -> FitnessStyle.yellowText
    2 -> FitnessStyle.greenText
    else -> FitnessStyle.teal
}

/** The fill of one ring: the outermost filled ring carries the full colour, those inside it a tint. */
private fun ringBrush(level: Int, ring: Int, center: Offset, outer: Float): Brush {
    val solid = { c: Color -> Brush.linearGradient(listOf(c, c)) }
    if (ring >= level) return solid(FitnessStyle.track)
    val last = ring == level - 1
    return when (level) {
        1 -> solid(FitnessStyle.yellow)
        2 -> solid(if (last) FitnessStyle.one else FitnessStyle.greenTint)
        else -> if (last) {
            Brush.radialGradient(0.7f to FitnessStyle.tealDeep, 1f to FitnessStyle.many, center = center, radius = outer)
        } else {
            solid(FitnessStyle.tealTints[ring])
        }
    }
}

/** A 60-degree ring segment centred on [middle] degrees, with [gap] pixels kept clear between sectors. */
private fun sectorPath(center: Offset, inner: Float, outer: Float, middle: Float, gap: Float): Path {
    fun half(r: Float) = 30f - (gap / r * 90f / PI.toFloat())
    fun point(r: Float, degrees: Float): Offset {
        val a = degrees * PI.toFloat() / 180f
        return Offset(center.x + r * cos(a), center.y + r * sin(a))
    }
    val hi = half(inner)
    val ho = half(outer)
    return Path().apply {
        val start = point(inner, middle - hi)
        moveTo(start.x, start.y)
        val a = point(outer, middle - ho)
        lineTo(a.x, a.y)
        arcTo(Rect(center, outer), middle - ho, ho * 2, false)
        val b = point(inner, middle + hi)
        lineTo(b.x, b.y)
        arcTo(Rect(center, inner), middle + hi, -hi * 2, false)
        close()
    }
}

// MARK: - Templates

/** A weight as split-flap digits with its unit. */
@Composable
internal fun FlapNumber(digits: String, unit: String) {
    Row(
        verticalAlignment = Alignment.Bottom,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        modifier = Modifier.semantics(mergeDescendants = true) { contentDescription = digits + " " + unit },
    ) {
        digits.forEach { digit ->
            val shape = RoundedCornerShape(5.dp)
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier.size(24.dp, 32.dp).clip(shape).background(FitnessStyle.card).border(Metrics.divider, FitnessStyle.border, shape),
            ) {
                Text(digit.toString(), style = NoopType.number(16f), color = FitnessStyle.textPrimary)
                Box(Modifier.fillMaxWidth().height(1.5.dp).background(FitnessStyle.card))
            }
        }
        Text(unit, style = NoopType.subhead, color = FitnessStyle.textTertiary, modifier = Modifier.padding(start = Metrics.space4))
    }
}
