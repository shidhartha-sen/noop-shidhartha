package com.noop.ui

import androidx.annotation.StringRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsRun
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.filled.TrendingUp
import androidx.compose.material.icons.filled.AcUnit
import androidx.compose.material.icons.filled.Air
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Hotel
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.material.icons.filled.LocalBar
import androidx.compose.material.icons.filled.MedicalServices
import androidx.compose.material.icons.filled.MonitorHeart
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.Thermostat
import androidx.compose.material.icons.filled.Watch
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material.icons.filled.Waves
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.foundation.layout.Spacer
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.noop.R
import com.noop.analytics.Baselines
import com.noop.analytics.VitalBands
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

// The metric detail page's building blocks: the smoothed trend chart, the range stepper, the header and the
// "What is it?" / "How to improve" guide cards. Twin of the iOS MetricDetailBevel.swift; `VitalDetailScreen`
// composes them from the one reading list it already loads.

/** The trailing calendar-window mean drawn as the chart's line. Twin of Swift `MetricDetailSmoothing`, pinned
 *  to the same oracle output by `MetricDetailSmoothingTest`. */
internal object MetricDetailSmoothing {
    /** Calendar days in the window, including the day being smoothed. */
    const val WINDOW_DAYS = 7

    /** For each reading, the mean of every reading dated within the [WINDOW_DAYS] calendar days ending on it.
     *  [days] are `yyyy-MM-dd`, ascending, one per value. A day that does not parse stands alone. */
    fun trailingMean(days: List<String>, values: List<Double>): List<Double> {
        require(days.size == values.size)
        val epochs = days.map(::epochDay)
        return values.indices.map { i ->
            val end = epochs[i] ?: return@map values[i]
            var sum = 0.0
            var n = 0
            var j = i
            while (j >= 0) {
                val e = epochs[j]
                if (e == null) { j--; continue }
                if (end - e >= WINDOW_DAYS) break
                sum += values[j]
                n++
                j--
            }
            sum / n
        }
    }

    /** Days since 1970-01-01 for a `yyyy-MM-dd` string, or null when it does not have that shape. */
    fun epochDay(day: String): Long? {
        val parts = day.split("-")
        if (parts.size != 3) return null
        val y = parts[0].toIntOrNull() ?: return null
        val m = parts[1].toIntOrNull() ?: return null
        val d = parts[2].toIntOrNull() ?: return null
        if (m !in 1..12 || d !in 1..31) return null
        // The civil-calendar formula, the same arithmetic as the Swift twin, so no time zone or calendar
        // library can move it and both platforms agree even on a malformed day such as 02-30.
        val yy = if (m <= 2) y - 1 else y
        val era = (if (yy >= 0) yy else yy - 399) / 400
        val yoe = yy - era * 400
        val mp = (m + 9) % 12
        val doy = (153 * mp + 2) / 5 + d - 1
        val doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097L + doe - 719_468L
    }
}

/** The 7-, 30- and 90-day means under the chart. Twin of Swift `MetricDetailAverages`, pinned to the same
 *  oracle output by `MetricDetailSmoothingTest`. */
internal object MetricDetailAverages {
    val SPANS = listOf(7, 30, 90)

    /** Indices of the readings dated within [span] calendar days ending on the newest parseable day. */
    fun indices(days: List<String>, span: Int): List<Int> {
        val epochs = days.map(MetricDetailSmoothing::epochDay)
        val end = epochs.filterNotNull().maxOrNull() ?: return emptyList()
        return epochs.indices.filter { i -> epochs[i]?.let { end - it < span } ?: false }
    }

    /** The mean of those readings, or null when fewer than half the span's days have one, so a single
     *  reading never stands in for a month. */
    fun mean(days: List<String>, values: List<Double>, span: Int): Double? {
        val idx = indices(days, span)
        if (idx.isEmpty() || idx.size * 2 < span) return null
        return idx.sumOf { values[it] } / idx.size
    }
}

/** `7-day   62 ms   ⁓⁓` rows: the mean, or "Not enough data", and a small line of the readings behind it. */
@Composable
internal fun MetricDetailAveragesList(days: List<String>, values: List<Double>, format: (Double) -> String, accent: Color) {
    Column(Modifier.fillMaxWidth()) {
        MetricDetailAverages.SPANS.forEachIndexed { i, span ->
            val mean = MetricDetailAverages.mean(days, values, span)
            val spark = if (mean == null) emptyList() else MetricDetailAverages.indices(days, span).map { values[it] }
            if (i > 0) Box(Modifier.fillMaxWidth().height(Metrics.divider).background(Palette.hairline))
            Row(
                modifier = Modifier.fillMaxWidth().padding(vertical = Metrics.space16),
                horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    uiString(when (span) { 7 -> R.string.metric_detail_avg_7; 30 -> R.string.metric_detail_avg_30; else -> R.string.metric_detail_avg_90 }),
                    style = NoopType.body,
                    color = Palette.textPrimary,
                    modifier = Modifier.width(80.dp),
                )
                Text(
                    mean?.let(format) ?: uiString(R.string.metric_detail_not_enough_data),
                    style = if (mean == null) NoopType.body else NoopType.body.copy(fontWeight = FontWeight.SemiBold),
                    color = if (mean == null) Palette.textSecondary else Palette.textPrimary,
                    maxLines = 1,
                    modifier = Modifier.weight(1f),
                )
                MetricDetailSparkline(spark, accent, Modifier.width(100.dp).height(24.dp))
            }
        }
    }
}

/** A plain polyline scaled to its own range; a flat hairline when there is nothing to draw. */
@Composable
private fun MetricDetailSparkline(values: List<Double>, color: Color, modifier: Modifier) {
    val hairline = Palette.hairline
    Canvas(modifier) {
        if (values.size < 2) {
            drawLine(hairline, Offset(0f, size.height / 2), Offset(size.width, size.height / 2), strokeWidth = 1.dp.toPx())
            return@Canvas
        }
        val lo = values.min()
        val hi = values.max()
        val range = if (hi - lo == 0.0) 1.0 else hi - lo
        val path = Path()
        values.forEachIndexed { i, v ->
            val x = size.width * i / (values.size - 1)
            val y = size.height * (1f - ((v - lo) / range).toFloat())
            if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
        }
        drawPath(path, color, style = Stroke(width = 1.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

/** One plotted day: the reading (a faint bar) and its smoothed value (the line). */
internal data class MetricDetailPoint(
    val day: String,
    val value: Double,
    val smoothed: Double,
    /** Readings in different segments are never joined by the line (VO2max splits on an estimator change). */
    val segment: String,
)

/** The window's readings with their smoothed values. The mean also reads the [lead] readings (the six days
 *  before the window), so its first points are not averaged over less than the rest. Segmented series
 *  (VO2max) smooth within each run only and ignore the lead. Twin of Swift `detailPoints`. */
internal fun metricDetailPoints(
    window: List<VitalReading>,
    lead: List<VitalReading>,
    segmentIds: List<String>?,
): List<MetricDetailPoint> {
    val days = window.map { it.day }
    val values = window.map { it.value }
    val segments = segmentIds ?: List(window.size) { "default" }
    val smoothed = if (segmentIds != null) {
        val out = mutableListOf<Double>()
        var start = 0
        while (start < window.size) {
            var end = start
            while (end + 1 < window.size && segments[end + 1] == segments[start]) end++
            out += MetricDetailSmoothing.trailingMean(days.subList(start, end + 1), values.subList(start, end + 1))
            start = end + 1
        }
        out
    } else {
        MetricDetailSmoothing.trailingMean(lead.map { it.day } + days, lead.map { it.value } + values)
            .takeLast(window.size)
    }
    return window.indices.map { MetricDetailPoint(days[it], values[it], smoothed[it], segments[it]) }
}

/** Readings in the six days before [day], oldest first. */
internal fun metricDetailLead(readings: List<VitalReading>, day: String?): List<VitalReading> {
    val end = day?.let(MetricDetailSmoothing::epochDay) ?: return emptyList()
    return readings.filter { r ->
        val e = MetricDetailSmoothing.epochDay(r.day)
        r.day < day && e != null && end - e < MetricDetailSmoothing.WINDOW_DAYS
    }
}

/** The history up to the end of the window the ‹ › buttons have stepped to: every reading on or before the
 *  newest day minus [offset] whole windows. Each range's slice is then taken back from its last reading.
 *  Twin of Swift `anchoredSeries`. */
internal fun anchorVitalReadings(readings: List<VitalReading>, range: VitalDetailRange, offset: Int): List<VitalReading> {
    val days = range.days ?: return readings
    if (offset <= 0) return readings
    val last = readings.lastOrNull()?.day?.let { runCatching { LocalDate.parse(it) }.getOrNull() } ?: return readings
    val anchor = last.minusDays(days * offset).toString()
    return readings.filter { it.day <= anchor }
}

/** The header's state line: a word for the scores, the baseline band for the vitals. */
internal data class MetricDetailStatus(val top: String, val bottom: String?, val tint: Color)

/** Where a vital sits against the reader's normal: the same `VitalBands.band` call, with the same ranges,
 *  that the Today vital tiles make, so the two cannot disagree about the same night. Keys are the Android
 *  vital-detail keys. */
internal fun metricDetailVitalBand(key: String, readings: List<VitalReading>, day: String, value: Double): VitalBands.Result? {
    val history = VitalBands.calendarSeries(readings.filter { it.day < day }.map { it.day to it.value })
    return when (key) {
        "hrv" -> VitalBands.band(value, history, 40.0..120.0, Baselines.hrvCfg)
        "rhr" -> VitalBands.band(value, history, 40.0..60.0, Baselines.restingHRCfg)
        "resp" -> VitalBands.band(value, history, 12.0..20.0, Baselines.respCfg)
        "spo2" -> VitalBands.band(value, emptyList(), 95.0..100.0, null)
        "skin" -> {
            val absolute = VitalBands.isAbsoluteSkinTemp(value)
            VitalBands.band(
                value = value,
                history = VitalBands.skinTempHistory(value, history),
                populationRange = if (absolute) 33.0..36.0 else -0.6..0.6,
                cfg = if (absolute) Baselines.metricCfg.getValue("skin_temp") else VitalBands.skinTempDeviationCfg,
            )
        }
        else -> null
    }
}

@Composable
internal fun metricDetailStatus(key: String, readings: List<VitalReading>, day: String, value: Double,
                                effortScale: EffortScale, fallbackTint: Color): MetricDetailStatus? {
    when (key) {
        HERO_CHARGE_METRIC_KEY, HERO_EFFORT_METRIC_KEY, HERO_REST_METRIC_KEY -> {
            // The header already reads "/100" (or "/21") beside the number, so the state is the word alone,
            // in the colour the chart line uses.
            val tint = if (key == HERO_CHARGE_METRIC_KEY) Palette.recoveryColor(value) else fallbackTint
            return MetricDetailStatus(top = metricScoreHeroWord(key, value), bottom = null, tint = tint)
        }
    }
    val result = metricDetailVitalBand(key, readings, day, value) ?: return null
    if (result.band == VitalBands.Band.NO_DATA) return null
    val inRange = result.band == VitalBands.Band.IN_RANGE
    val personal = result.basis == VitalBands.Basis.PERSONAL
    val text = uiString(
        when {
            inRange && personal -> R.string.metric_detail_within_baseline
            !inRange && personal -> R.string.metric_detail_outside_baseline
            inRange -> R.string.metric_detail_typical_range
            else -> R.string.metric_detail_outside_typical_range
        },
    )
    return MetricDetailStatus(text, null, if (inRange) Palette.textSecondary else Palette.statusWarning)
}

/** Big value, its date, and the state on the right; "No data" in both lines when there is nothing. */
@Composable
internal fun MetricDetailHeader(number: String?, unit: String?, dateLine: String?, status: MetricDetailStatus?) {
    val noData = uiString(R.string.metric_detail_no_data)
    Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Metrics.labelGap)) {
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(Metrics.unitGap)) {
                Text(
                    number ?: noData,
                    style = NoopType.number(if (number == null) 32f else 42f),
                    color = if (number == null) Palette.textTertiary else Palette.textPrimary,
                    maxLines = 1,
                )
                if (number != null && !unit.isNullOrBlank()) {
                    Text(unit, style = NoopType.subhead, color = Palette.textSecondary,
                        modifier = Modifier.padding(bottom = Metrics.space6))
                }
            }
            Text(dateLine ?: noData, style = NoopType.subhead.copy(fontWeight = FontWeight.Medium), color = Palette.textSecondary)
        }
        if (status != null) {
            Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(Metrics.labelGap)) {
                Text(status.top, style = NoopType.headline, color = status.tint, textAlign = TextAlign.End)
                status.bottom?.let {
                    Text(it, style = NoopType.subhead.copy(fontWeight = FontWeight.Medium), color = Palette.textSecondary)
                }
            }
        }
    }
}

/** Past this many points a marker per day turns the line into beads, so only the line is drawn. */
private const val MARKER_LIMIT = 45

/**
 * The detail chart: faint bars for each day's reading, the smoothed line coloured by value with hollow
 * markers, the newest point lit, a dotted reference line when the metric has one, and the value axis on the
 * right. Points are placed by date, so a gap in wear reads as a gap.
 */
@Composable
internal fun MetricDetailChart(
    points: List<MetricDetailPoint>,
    color: Color,
    reference: Double?,
    formatValue: (Double) -> String,
    description: String,
    modifier: Modifier = Modifier,
) {
    val measurer = rememberTextMeasurer()
    val axisStyle = NoopType.caption.copy(color = Palette.textTertiary)
    val dateFormat = remember { DateTimeFormatter.ofPattern("MMM d", Locale.getDefault()) }
    val barColor = Palette.textTertiary.copy(alpha = 0.22f)
    val gridColor = Palette.hairline
    val refColor = Palette.textTertiary
    val surface = Palette.surfaceBase
    Canvas(modifier = modifier.semantics { contentDescription = description }) {
        if (points.isEmpty()) return@Canvas
        val span = points.flatMap { listOf(it.value, it.smoothed) } + listOfNotNull(reference)
        var lo = span.min()
        var hi = span.max()
        if (hi <= lo) { lo -= 1; hi += 1 } else { val pad = (hi - lo) * 0.12; lo -= pad; hi += pad }
        val axisW = 48.dp.toPx()
        val labelH = 22.dp.toPx()
        val plotW = size.width - axisW
        val plotH = size.height - labelH
        val epochs = points.map { MetricDetailSmoothing.epochDay(it.day) }
        val e0 = epochs.firstOrNull { it != null }
        val e1 = epochs.lastOrNull { it != null }
        val daySpan = if (e0 != null && e1 != null) (e1 - e0).coerceAtLeast(1) else (points.size - 1).coerceAtLeast(1).toLong()
        val inset = 8.dp.toPx()
        fun x(i: Int): Float {
            if (points.size == 1) return plotW / 2
            val e = epochs[i]
            val frac = if (e != null && e0 != null) (e - e0).toFloat() / daySpan else i.toFloat() / (points.size - 1)
            return inset + frac * (plotW - 2 * inset)
        }
        fun y(v: Double): Float = (plotH * (1 - (v - lo) / (hi - lo))).toFloat()

        // Grid + right-hand value labels.
        for (k in 0..3) {
            val v = lo + (hi - lo) * (k + 0.5) / 4
            val yy = y(v)
            drawLine(gridColor, Offset(0f, yy), Offset(plotW, yy), strokeWidth = 1f)
            val layout = measurer.measure(formatValue(v), axisStyle)
            drawText(layout, topLeft = Offset(plotW + 6.dp.toPx(), yy - layout.size.height / 2f))
        }
        // Bars for the readings themselves.
        val floor = reference ?: lo
        val barW = (plotW / points.size * 0.45f).coerceIn(1.5.dp.toPx(), 6.dp.toPx())
        points.forEachIndexed { i, p ->
            val top = y(maxOf(p.value, floor))
            val bottom = y(minOf(p.value, floor))
            drawRect(barColor, topLeft = Offset(x(i) - barW / 2, top), size = androidx.compose.ui.geometry.Size(barW, (bottom - top).coerceAtLeast(1f)))
        }
        // The reference line.
        if (reference != null) {
            drawLine(
                refColor, Offset(0f, y(reference)), Offset(plotW, y(reference)), strokeWidth = 1.dp.toPx(),
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 3.dp.toPx())),
            )
        }
        // The smoothed line, one path per segment, curved through midpoints.
        val brush = Brush.verticalGradient(listOf(color, color.copy(alpha = 0.55f)), startY = 0f, endY = plotH)
        var start = 0
        while (start < points.size) {
            var end = start
            while (end + 1 < points.size && points[end + 1].segment == points[start].segment) end++
            val path = Path()
            path.moveTo(x(start), y(points[start].smoothed))
            for (i in start + 1..end) {
                val px = x(i - 1); val py = y(points[i - 1].smoothed)
                val cx = x(i); val cy = y(points[i].smoothed)
                path.quadraticBezierTo(px, py, (px + cx) / 2, (py + cy) / 2)
                if (i == end) path.lineTo(cx, cy)
            }
            drawPath(path, brush, style = Stroke(width = 2.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            start = end + 1
        }
        // Markers: hollow per day while they fit, the newest one lit.
        val last = points.lastIndex
        if (points.size <= MARKER_LIMIT) {
            for (i in 0 until last) {
                val c = Offset(x(i), y(points[i].smoothed))
                drawCircle(surface, radius = 3.5.dp.toPx(), center = c)
                drawCircle(color, radius = 3.5.dp.toPx(), center = c, style = Stroke(width = 1.5.dp.toPx()))
            }
        }
        val lc = Offset(x(last), y(points[last].smoothed))
        drawCircle(color.copy(alpha = 0.25f), radius = 11.dp.toPx(), center = lc)
        drawCircle(surface, radius = 7.5.dp.toPx(), center = lc)
        drawCircle(color, radius = 5.5.dp.toPx(), center = lc)
        // Date labels along the bottom.
        val labelCount = minOf(5, points.size)
        for (k in 0 until labelCount) {
            val i = if (labelCount == 1) 0 else (k * last) / (labelCount - 1)
            val text = runCatching { LocalDate.parse(points[i].day).format(dateFormat) }.getOrDefault(points[i].day)
            val layout = measurer.measure(text, axisStyle)
            val lx = (x(i) - layout.size.width / 2f).coerceIn(0f, plotW - layout.size.width)
            drawText(layout, topLeft = Offset(lx, plotH + 6.dp.toPx()))
        }
    }
}

/** The key under the chart: what the line and the bars each are. */
@Composable
internal fun MetricDetailChartLegend(color: Color) {
    Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space16), verticalAlignment = Alignment.CenterVertically) {
        Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space6), verticalAlignment = Alignment.CenterVertically) {
            Box(contentAlignment = Alignment.Center) {
                Box(Modifier.width(14.dp).height(2.dp).background(color))
                Box(Modifier.size(7.dp).clip(CircleShape).background(color).padding(1.5.dp).clip(CircleShape).background(Palette.surfaceBase))
            }
            Text(uiString(R.string.metric_detail_smoothed_average), style = NoopType.footnote, color = Palette.textTertiary)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space6), verticalAlignment = Alignment.CenterVertically) {
            Row(horizontalArrangement = Arrangement.spacedBy(1.5.dp), verticalAlignment = Alignment.Bottom) {
                listOf(6.dp, 10.dp, 8.dp).forEach { h ->
                    Box(Modifier.width(2.5.dp).height(h).background(Palette.textTertiary.copy(alpha = 0.6f)))
                }
            }
            Text(uiString(R.string.metric_detail_actual_data), style = NoopType.footnote, color = Palette.textTertiary)
        }
    }
}

/** The empty chart area, at the chart's own height so the page does not jump when data lands. */
@Composable
internal fun MetricDetailChartEmpty(modifier: Modifier = Modifier) {
    Column(
        modifier = modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Metrics.space8, Alignment.CenterVertically),
    ) {
        Text(uiString(R.string.metric_detail_no_data_available), style = NoopType.headline, color = Palette.textSecondary)
        Text(uiString(R.string.metric_detail_no_data_body), style = NoopType.subhead, color = Palette.textTertiary, textAlign = TextAlign.Center)
    }
}

private val RANGE_PILLS = listOf(VitalDetailRange.MONTH, VitalDetailRange.THREE_MONTH, VitalDetailRange.SIX_MONTH, VitalDetailRange.YEAR)
private val RANGE_MORE = listOf(VitalDetailRange.WEEK, VitalDetailRange.ALL)

@Composable
private fun rangeShortLabel(r: VitalDetailRange): String = when (r) {
    VitalDetailRange.WEEK -> uiString(R.string.metric_detail_range_7d)
    VitalDetailRange.MONTH -> uiString(R.string.metric_detail_range_30d)
    VitalDetailRange.ALL -> uiString(R.string.metric_detail_range_all)
    else -> r.label
}

/** `‹ 30D 3M 6M 1Y 📅 ›`: step the window back and forward, pick its length, and reach the rarer lengths from
 *  the calendar menu. The lengths are Material's segmented button row (DESIGN_RULES rule 13); a length that
 *  has not unlocked yet is left out of it, as on Apple. While the selection lives in the calendar menu
 *  (7D, All) no segment is selected. Twin of Swift `MetricDetailRangeStepper`. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun MetricDetailRangeStepper(
    selected: VitalDetailRange,
    unlocked: List<VitalDetailRange>,
    canGoBack: Boolean,
    canGoForward: Boolean,
    onSelect: (VitalDetailRange) -> Unit,
    onBack: () -> Unit,
    onForward: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(modifier = modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space4)) {
        IconButton(onClick = onBack, enabled = canGoBack) {
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowLeft, uiString(R.string.metric_detail_previous_range),
                tint = if (canGoBack) Palette.textPrimary else Palette.textTertiary)
        }
        val segments = RANGE_PILLS.filter { it in unlocked }
        if (segments.isEmpty()) {
            // Under a month of history: 7D and All in the calendar menu are the whole choice.
            Spacer(Modifier.weight(1f))
        } else {
            SingleChoiceSegmentedButtonRow(modifier = Modifier.weight(1f)) {
                segments.forEachIndexed { i, r ->
                    SegmentedButton(
                        selected = r == selected,
                        onClick = { onSelect(r) },
                        shape = SegmentedButtonDefaults.itemShape(index = i, count = segments.size),
                        colors = SegmentedButtonDefaults.colors(
                            activeContainerColor = Palette.surfaceOverlay,
                            activeContentColor = Palette.textPrimary,
                            activeBorderColor = Palette.hairline,
                            inactiveContainerColor = Palette.surfaceInset,
                            inactiveContentColor = Palette.textSecondary,
                            inactiveBorderColor = Palette.hairline,
                        ),
                        // No checkmark: the filled segment already says which length is on, as on Apple.
                        icon = {},
                    ) {
                        Text(rangeShortLabel(r), style = NoopType.subhead, maxLines = 1)
                    }
                }
            }
        }
        var menuOpen by remember { mutableStateOf(false) }
        Box {
            val moreOn = selected in RANGE_MORE
            IconButton(
                onClick = { menuOpen = true },
                modifier = Modifier.clip(CircleShape).background(if (moreOn) Palette.surfaceOverlay else Palette.surfaceInset),
            ) {
                Icon(Icons.Filled.CalendarMonth, uiString(R.string.metric_detail_more_ranges),
                    tint = if (moreOn) Palette.textPrimary else Palette.textSecondary, modifier = Modifier.size(Metrics.iconSmall))
            }
            DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                RANGE_MORE.forEach { r ->
                    DropdownMenuItem(
                        text = { Text(rangeShortLabel(r), style = NoopType.body.copy(fontWeight = if (r == selected) FontWeight.SemiBold else FontWeight.Normal)) },
                        enabled = r in unlocked,
                        onClick = { menuOpen = false; onSelect(r) },
                    )
                }
            }
        }
        IconButton(onClick = onForward, enabled = canGoForward) {
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, uiString(R.string.metric_detail_next_range),
                tint = if (canGoForward) Palette.textPrimary else Palette.textTertiary)
        }
    }
}

/** What a metric is and a few everyday ways to improve it. Only the headline metrics carry one; every other
 *  detail page simply ends after its chart. Twin of Swift `MetricGuide`. */
internal class MetricGuide(@StringRes val whatIs: Int, val tips: List<Tip>, val pace: Pace) {
    class Tip(val icon: ImageVector, @StringRes val title: Int, @StringRes val body: Int)

    /** How quickly the metric moves with habits: a short label and a point on a Days–Weeks–Months track. */
    class Pace(@StringRes val label: Int, val position: Float)

    companion object {
        /** Keyed by the Android vital-detail keys. */
        fun forKey(key: String): MetricGuide? = when (key) {
            HERO_CHARGE_METRIC_KEY -> MetricGuide(R.string.metric_guide_recovery_what, listOf(
                Tip(Icons.Filled.Hotel, R.string.metric_guide_recovery_tip1_title, R.string.metric_guide_recovery_tip1_body),
                Tip(Icons.Filled.LocalBar, R.string.metric_guide_recovery_tip2_title, R.string.metric_guide_recovery_tip2_body),
                Tip(Icons.AutoMirrored.Filled.DirectionsWalk, R.string.metric_guide_recovery_tip3_title, R.string.metric_guide_recovery_tip3_body),
            ), Pace(R.string.metric_guide_pace_day_to_day, 0.08f))
            HERO_EFFORT_METRIC_KEY -> MetricGuide(R.string.metric_guide_strain_what, listOf(
                Tip(Icons.Filled.MonitorHeart, R.string.metric_guide_strain_tip1_title, R.string.metric_guide_strain_tip1_body),
                Tip(Icons.AutoMirrored.Filled.TrendingUp, R.string.metric_guide_strain_tip2_title, R.string.metric_guide_strain_tip2_body),
                Tip(Icons.AutoMirrored.Filled.DirectionsWalk, R.string.metric_guide_strain_tip3_title, R.string.metric_guide_strain_tip3_body),
            ), Pace(R.string.metric_guide_pace_day_to_day, 0.08f))
            HERO_REST_METRIC_KEY -> MetricGuide(R.string.metric_guide_sleep_what, listOf(
                Tip(Icons.Filled.Schedule, R.string.metric_guide_sleep_tip1_title, R.string.metric_guide_sleep_tip1_body),
                Tip(Icons.Filled.Bedtime, R.string.metric_guide_sleep_tip2_title, R.string.metric_guide_sleep_tip2_body),
                Tip(Icons.Filled.AcUnit, R.string.metric_guide_sleep_tip3_title, R.string.metric_guide_sleep_tip3_body),
            ), Pace(R.string.metric_guide_pace_day_to_day, 0.08f))
            "hrv" -> MetricGuide(R.string.metric_guide_hrv_what, listOf(
                Tip(Icons.Filled.Hotel, R.string.metric_guide_hrv_tip1_title, R.string.metric_guide_hrv_tip1_body),
                Tip(Icons.Filled.LocalBar, R.string.metric_guide_hrv_tip2_title, R.string.metric_guide_hrv_tip2_body),
                Tip(Icons.Filled.Air, R.string.metric_guide_hrv_tip3_title, R.string.metric_guide_hrv_tip3_body),
            ), Pace(R.string.metric_guide_pace_weeks_4_8, 0.75f))
            "rhr" -> MetricGuide(R.string.metric_guide_rhr_what, listOf(
                Tip(Icons.AutoMirrored.Filled.DirectionsRun, R.string.metric_guide_rhr_tip1_title, R.string.metric_guide_rhr_tip1_body),
                Tip(Icons.Filled.WaterDrop, R.string.metric_guide_rhr_tip2_title, R.string.metric_guide_rhr_tip2_body),
                Tip(Icons.Filled.MedicalServices, R.string.metric_guide_rhr_tip3_title, R.string.metric_guide_rhr_tip3_body),
            ), Pace(R.string.metric_guide_pace_weeks_2_6, 0.6f))
            "resp" -> MetricGuide(R.string.metric_guide_resp_what, listOf(
                Tip(Icons.Filled.Waves, R.string.metric_guide_resp_tip1_title, R.string.metric_guide_resp_tip1_body),
                Tip(Icons.Filled.Air, R.string.metric_guide_resp_tip2_title, R.string.metric_guide_resp_tip2_body),
                Tip(Icons.Filled.Hotel, R.string.metric_guide_resp_tip3_title, R.string.metric_guide_resp_tip3_body),
            ), Pace(R.string.metric_guide_pace_months, 0.95f))
            "skin" -> MetricGuide(R.string.metric_guide_skin_what, listOf(
                Tip(Icons.Filled.Thermostat, R.string.metric_guide_skin_tip1_title, R.string.metric_guide_skin_tip1_body),
                Tip(Icons.Filled.Watch, R.string.metric_guide_skin_tip2_title, R.string.metric_guide_skin_tip2_body),
                Tip(Icons.Filled.CalendarMonth, R.string.metric_guide_skin_tip3_title, R.string.metric_guide_skin_tip3_body),
            ), Pace(R.string.metric_guide_pace_night_to_night, 0.08f))
            "spo2" -> MetricGuide(R.string.metric_guide_spo2_what, listOf(
                Tip(Icons.Filled.Watch, R.string.metric_guide_spo2_tip1_title, R.string.metric_guide_spo2_tip1_body),
                Tip(Icons.Filled.Landscape, R.string.metric_guide_spo2_tip2_title, R.string.metric_guide_spo2_tip2_body),
                Tip(Icons.Filled.Air, R.string.metric_guide_spo2_tip3_title, R.string.metric_guide_spo2_tip3_body),
            ), Pace(R.string.metric_guide_pace_months, 0.95f))
            else -> null
        }
    }
}

/** The guide under the chart: how to improve, how fast it changes, and what the metric is. */
@Composable
internal fun MetricGuideSections(title: String, guide: MetricGuide, accent: Color) {
    val hairline = @Composable { Box(Modifier.fillMaxWidth().height(Metrics.divider).background(Palette.hairline)) }
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.sectionGap)) {
        hairline()
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.space16)) {
            Overline(uiString(R.string.metric_guide_how_to_improve), modifier = Modifier.semantics { heading() })
            guide.tips.forEach { tip ->
                Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space16), verticalAlignment = Alignment.Top) {
                    Icon(tip.icon, contentDescription = null, tint = accent, modifier = Modifier.size(24.dp))
                    Column(verticalArrangement = Arrangement.spacedBy(Metrics.labelGap)) {
                        Text(uiString(tip.title), style = NoopType.headline, color = Palette.textPrimary)
                        Text(uiString(tip.body), style = NoopType.subhead, color = Palette.textSecondary)
                    }
                }
            }
        }
        hairline()
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.space16)) {
            Overline(uiString(R.string.metric_guide_how_fast), modifier = Modifier.semantics { heading() })
            Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space18), verticalAlignment = Alignment.CenterVertically) {
                Text(uiString(guide.pace.label), style = NoopType.title2, color = Palette.textPrimary)
                MetricDetailPaceTrack(guide.pace.position, accent, Modifier.weight(1f))
            }
        }
        hairline()
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.space12)) {
            Overline(uiString(R.string.metric_guide_about, title), modifier = Modifier.semantics { heading() })
            Text(uiString(guide.whatIs), style = NoopType.body, color = Palette.textPrimary)
            Text(
                uiString(R.string.metric_guide_disclaimer),
                style = NoopType.footnote,
                color = Palette.textTertiary,
                modifier = Modifier.padding(top = Metrics.space8),
            )
        }
    }
}

/** A track from Days to Months with a dot where the metric sits. */
@Composable
private fun MetricDetailPaceTrack(position: Float, accent: Color, modifier: Modifier = Modifier) {
    val inset = Palette.surfaceInset
    Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(Metrics.space8)) {
        Canvas(Modifier.fillMaxWidth().height(14.dp)) {
            val y = size.height / 2
            val x = size.width * position.coerceIn(0f, 1f)
            val stroke = 4.dp.toPx()
            drawLine(inset, Offset(0f, y), Offset(size.width, y), strokeWidth = stroke, cap = StrokeCap.Round)
            drawLine(accent, Offset(0f, y), Offset(x, y), strokeWidth = stroke, cap = StrokeCap.Round)
            drawCircle(accent, radius = 7.dp.toPx(), center = Offset(x.coerceIn(7.dp.toPx(), size.width - 7.dp.toPx()), y))
        }
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(uiString(R.string.metric_guide_pace_days), style = NoopType.subhead, color = Palette.textSecondary)
            Text(uiString(R.string.metric_guide_pace_weeks), style = NoopType.subhead, color = Palette.textSecondary)
            Text(uiString(R.string.metric_guide_pace_months), style = NoopType.subhead, color = Palette.textSecondary)
        }
    }
}
