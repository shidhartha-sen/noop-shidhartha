package com.noop.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.height
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.noop.R
import com.noop.analytics.CircadianEngine
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

// MARK: - 24 h body-clock dial (#1680)
//
// Layout, top to bottom: the night's two clock times (moon and sun, as on the Sleep window row), the dial,
// the legend and the verdict sentence. The day's naps are drawn beside the night as thinner arcs. The dial is a watch-face bezel
// (quarter-hour ticks, numerals every three hours) around ONE lane: the ideal window is a flat band in that
// lane and the night slept is a solid arc down its middle, so how far the arc runs outside the band IS the
// offset, and the centre prints it. Flat fills only: no gradients, no glow, and no icons on the dial itself.
//
// VOCABULARY. The caption measures sleepWindowOffsetHours — the distance between the band and the arc
// DRAWN — and NOT offsetVsScheduleMinutes, which compares the clock to the wearer's habitual schedule and
// is what the Health card already reports. The two disagree exactly when someone keeps a consistent
// schedule that does not suit their clock, and that is the case this dial exists to show.
//
// ONE OFFSET, TWO READOUTS. The centre and the verdict both read bodyClockRoundedOffsetMinutes and the same
// in-sync threshold, so they cannot disagree.
//
// CLOCK FORMAT. Every time on the card follows the app's Clock format setting via ClockPrefs (#1821), not
// the device switch alone.
//
// Nothing here computes a metric: the window, the offset and the chronotype all come from CircadianEngine,
// byte-identical with the Swift twin. Only the drawing is per-platform (visual parity, not pixel parity).

/**
 * The named radial bands of the dial, as offsets from the rim at the tuned rim of 140 dp, scaled with the
 * rim so the proportions hold at any card width (#2350). Twin of the Swift `DialGeometry` constants;
 * `BodyClockDialLayoutTest` asserts from these that no two bands overlap.
 */
internal object BodyClockDialBands {
    const val TUNED_RIM = 140f
    const val SIX_HOUR_TICK = 10f
    const val HOUR_TICK = 6f
    const val QUARTER_TICK = 3f
    /** Gap between the six-hour ticks and the OUTER edge of a numeral. */
    const val NUMERAL_GAP = 3f
    /** The deepest a numeral may reach, from the rim: a "12 AM" read sideways at 3 or 9 o'clock. */
    const val NUMERAL_DEPTH = 43f
    const val LANE_OUTER = 46f
    const val LANE_INNER = 80f
    const val NIGHT_WIDTH = 16f
    const val DISC = 90f
}

/**
 * The dial card. [actualBedHour] / [actualWakeHour] are the night's own clock hours (0..<24, fractional),
 * taken from the scored session by the caller. Twin of Apple `BodyClockDialCard`.
 */
@Composable
fun BodyClockDialCard(
    estimate: CircadianEngine.PhaseEstimate,
    actualBedHour: Double,
    actualWakeHour: Double,
    // The day's naps as (start, end) clock hours, drawn beside the night. Empty with none.
    naps: List<Pair<Double, Double>> = emptyList(),
    // The header's top-right control (the Sleep screen's nap button). Null draws none.
    headerAction: (@Composable () -> Unit)? = null,
) {
    val nightColour = Palette.restLine
    val windowColour = Palette.metricCyan
    // The night's length, taken the long way round the clock when it crosses midnight.
    val durationHours = sweepHours(actualBedHour, actualWakeHour)
    // null exactly when the night's length is non-positive or a full day — the same input that makes
    // sweepHours wrap to 24 h and draw the actual arc as a complete ring. A full circle with no ideal band
    // beside it would state something false about the night, so the card stands down. Mirrors Swift.
    val ideal = CircadianEngine.idealSleepWindow(estimate.tempMinHour, durationHours) ?: return
    val offsetMinutes = bodyClockRoundedOffsetMinutes(
        CircadianEngine.sleepWindowOffsetHours(estimate.tempMinHour, actualWakeHour),
    )
    val inSync = abs(offsetMinutes) < 30
    val context = LocalContext.current
    val uses24Hour = ClockPrefs.uses24Hour(context)
    val amPm = remember { java.text.DateFormatSymbols.getInstance(java.util.Locale.getDefault()).amPmStrings }
    val dialLabel = uiString(R.string.l10n_body_clock_dial_card_body_clock_dial_03cdbc31)

    NoopCard {
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.gap)) {
            Row(verticalAlignment = Alignment.Top) {
                Column(modifier = Modifier.weight(1f)) {
                    // 2026-12 reference look: icon + plain sentence-case label, not an overline.
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(Metrics.space6),
                    ) {
                        Icon(
                            Icons.Filled.Bedtime,
                            contentDescription = null,
                            tint = Palette.restColor,
                            modifier = Modifier.size(16.dp),
                        )
                        Text(
                            uiString(R.string.l10n_body_clock_dial_card_body_clock_b0b9b988),
                            style = NoopType.subhead,
                            color = Palette.textSecondary,
                        )
                    }
                    Text(
                        uiString(R.string.l10n_body_clock_dial_card_last_night_against_your_clock_9183a37c),
                        style = NoopType.footnote,
                        color = Palette.textTertiary,
                    )
                }
                headerAction?.invoke()
            }

            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                TimeColumn(
                    icon = Icons.Filled.Bedtime,
                    label = uiString(R.string.l10n_sleep_screen_asleep_b9692bbe),
                    time = clockHourLabel(actualBedHour, uses24Hour),
                    modifier = Modifier.weight(1f),
                )
                Box(Modifier.width(1.dp).height(30.dp).background(Palette.hairline))
                Spacer(Modifier.width(Metrics.space12))
                TimeColumn(
                    icon = Icons.Filled.WbSunny,
                    label = uiString(R.string.l10n_sleep_screen_woke_cfbb59a8),
                    time = clockHourLabel(actualWakeHour, uses24Hour),
                    modifier = Modifier.weight(1f),
                )
            }

            Box(
                // Square, as wide as the card: the dial grows with the screen instead of sitting in a
                // fixed 300 dp box with empty margins either side. Twin of the Swift aspectRatio(1).
                modifier = Modifier.fillMaxWidth().aspectRatio(1f),
                contentAlignment = Alignment.Center,
            ) {
                Dial(
                    bedHour = actualBedHour,
                    wakeHour = actualWakeHour,
                    idealBed = ideal.bedHour,
                    idealWake = ideal.wakeHour,
                    uses24Hour = uses24Hour,
                    am = amPm[0],
                    pm = amPm[1],
                    nightColour = nightColour,
                    windowColour = windowColour,
                    naps = naps,
                    modifier = Modifier.fillMaxSize().semantics { contentDescription = dialLabel },
                )
                CentreReadout(offsetMinutes, inSync, (durationHours * 60).roundToInt(), windowColour)
            }

            DialLegend(nightColour, windowColour, showNaps = naps.isNotEmpty())

            Text(alignmentText(offsetMinutes, inSync), style = NoopType.title2, color = Palette.textPrimary)

        }
    }
}

/** Fell asleep / woke, laid out like the Sleep window row: the moon or sun, an overline, the time. */
@Composable
private fun TimeColumn(icon: ImageVector, label: String, time: String, modifier: Modifier) {
    Row(modifier = modifier, verticalAlignment = Alignment.CenterVertically) {
        // Coloured through LocalContentColor, Icon's default tint: the card's flat-drawing test bans tints.
        CompositionLocalProvider(LocalContentColor provides Palette.restColor) {
            Icon(icon, contentDescription = null, modifier = Modifier.size(20.dp))
        }
        Spacer(Modifier.width(Metrics.space10))
        Column {
            Text(label, style = NoopType.footnote, color = Palette.textSecondary, maxLines = 1)
            Text(time, style = NoopType.number(22f, FontWeight.Bold), color = Palette.textPrimary, maxLines = 1)
        }
    }
}

@Composable
private fun Dial(
    bedHour: Double,
    wakeHour: Double,
    idealBed: Double,
    idealWake: Double,
    uses24Hour: Boolean,
    am: String,
    pm: String,
    nightColour: Color,
    windowColour: Color,
    naps: List<Pair<Double, Double>>,
    modifier: Modifier,
) {
    // Numerals sized in dp, NOT sp: the dial's radii do not grow with the system font scale, so an sp size
    // would push the numerals into the ticks at large font settings. Paints hoisted and remembered, the
    // idiom Charts.kt uses for canvas text.
    val density = LocalDensity.current
    val majorPaint = remember(density) {
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = Palette.textPrimary.toArgb()
            textSize = with(density) { 11.dp.toPx() }
            isFakeBoldText = true
            textAlign = android.graphics.Paint.Align.CENTER
        }
    }
    val minorPaint = remember(density) {
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = Palette.textTertiary.toArgb()
            textSize = with(density) { 10.dp.toPx() }
            textAlign = android.graphics.Paint.Align.CENTER
        }
    }
    val hairline = Palette.hairline
    val inset = Palette.surfaceInset
    val primary = Palette.textPrimary
    val tertiary = Palette.textTertiary

    Canvas(modifier = modifier) {
        val side = min(size.width, size.height)
        val centre = Offset(size.width / 2f, size.height / 2f)
        val rim = side / 2f - 5.dp.toPx()
        val k = rim / BodyClockDialBands.TUNED_RIM.dp.toPx()
        val laneOuter = rim - BodyClockDialBands.LANE_OUTER.dp.toPx() * k
        val laneInner = rim - BodyClockDialBands.LANE_INNER.dp.toPx() * k
        val laneMid = (laneOuter + laneInner) / 2f
        val laneWidth = laneOuter - laneInner
        val numeralOuter = rim - (BodyClockDialBands.SIX_HOUR_TICK + BodyClockDialBands.NUMERAL_GAP).dp.toPx() * k

        // Rim hairline and 96 ticks: quarter-hours faint, hours longer, every six hours longest and in the
        // primary text colour, so midnight, 06, noon and 18 anchor the ring at a glance.
        drawCircle(hairline, radius = rim, center = centre, style = Stroke(width = 1.dp.toPx()))
        for (i in 0 until 96) {
            val sixHour = i % 24 == 0
            val hour = i % 4 == 0
            val len = when {
                sixHour -> BodyClockDialBands.SIX_HOUR_TICK
                hour -> BodyClockDialBands.HOUR_TICK
                else -> BodyClockDialBands.QUARTER_TICK
            }.dp.toPx() * k
            radial(
                centre, i / 4.0, rim - len, rim,
                colour = when {
                    sixHour -> primary
                    hour -> tertiary
                    else -> tertiary.copy(alpha = 0.45f)
                },
                width = (if (sixHour) 2f else if (hour) 1.2f else 0.8f).dp.toPx(),
            )
        }

        // Numerals every three hours, in the app's Clock format. Each is MEASURED and pulled inward by its
        // own extent along the radius so its outer edge sits just inside the ticks whatever its width; on
        // a 12-hour clock only the six-hour marks carry AM/PM, keeping the widest label clear of the lane.
        for (step in 0 until 8) {
            val h = step * 3
            val major = h % 6 == 0
            val paint = if (major) majorPaint else minorPaint
            val text = bodyClockHourLabel(h, uses24Hour, am, pm, withPeriod = major)
            val a = Math.toRadians(hourAngleDegrees(h.toDouble()))
            val c = cos(a).toFloat()
            val s = sin(a).toFloat()
            val w = paint.measureText(text)
            val ht = paint.textSize
            val r = numeralOuter - (abs(c) * w / 2f + abs(s) * ht / 2f)
            drawContext.canvas.nativeCanvas.drawText(
                text, centre.x + c * r, centre.y + s * r + ht * 0.35f, paint,
            )
        }

        // The full-day lane both marks live in.
        drawCircle(inset, radius = laneMid, center = centre, style = Stroke(width = laneWidth))

        // The body clock's best window: a flat band filling the lane, with a solid hairline at each end.
        drawArc(
            color = windowColour.copy(alpha = 0.28f),
            startAngle = hourAngleDegrees(idealBed).toFloat(),
            sweepAngle = (sweepHours(idealBed, idealWake) / 24.0 * 360.0).toFloat(),
            useCenter = false,
            topLeft = Offset(centre.x - laneMid, centre.y - laneMid),
            size = Size(laneMid * 2, laneMid * 2),
            style = Stroke(width = laneWidth, cap = StrokeCap.Butt),
        )
        radial(centre, idealBed, laneInner, laneOuter, windowColour, 2.dp.toPx())
        radial(centre, idealWake, laneInner, laneOuter, windowColour, 2.dp.toPx())

        // The day's naps: thinner arcs down the same lane, in a lighter shade of the night's colour.
        for ((napStart, napEnd) in naps) {
            drawArc(
                color = nightColour.copy(alpha = NAP_ALPHA),
                startAngle = hourAngleDegrees(napStart).toFloat(),
                sweepAngle = (sweepHours(napStart, napEnd) / 24.0 * 360.0).toFloat(),
                useCenter = false,
                topLeft = Offset(centre.x - laneMid, centre.y - laneMid),
                size = Size(laneMid * 2, laneMid * 2),
                style = Stroke(width = BodyClockDialBands.NIGHT_WIDTH.dp.toPx() * 0.6f * k, cap = StrokeCap.Round),
            )
        }

        // The night slept: one solid arc down the middle of the lane, round-capped.
        drawArc(
            color = nightColour,
            startAngle = hourAngleDegrees(bedHour).toFloat(),
            sweepAngle = (sweepHours(bedHour, wakeHour) / 24.0 * 360.0).toFloat(),
            useCenter = false,
            topLeft = Offset(centre.x - laneMid, centre.y - laneMid),
            size = Size(laneMid * 2, laneMid * 2),
            style = Stroke(width = BodyClockDialBands.NIGHT_WIDTH.dp.toPx() * k, cap = StrokeCap.Round),
        )

        // The centre disc's hairline, which frames the readout.
        drawCircle(
            hairline,
            radius = rim - BodyClockDialBands.DISC.dp.toPx() * k,
            center = centre,
            style = Stroke(width = 1.dp.toPx()),
        )
    }
}

private fun DrawScope.radial(centre: Offset, hour: Double, r0: Float, r1: Float, colour: Color, width: Float) {
    val a = Math.toRadians(hourAngleDegrees(hour))
    val c = cos(a).toFloat()
    val s = sin(a).toFloat()
    drawLine(
        color = colour,
        start = Offset(centre.x + c * r0, centre.y + s * r0),
        end = Offset(centre.x + c * r1, centre.y + s * r1),
        strokeWidth = width,
        cap = StrokeCap.Round,
    )
}

/**
 * Late / early by how much, and the night's length. Sized in dp (via toSp) for the reason the numerals
 * give: the centre disc does not grow with the font scale.
 */
@Composable
private fun CentreReadout(offsetMinutes: Int, inSync: Boolean, asleepMinutes: Int, windowColour: Color) {
    val density = LocalDensity.current
    val big = NoopType.number(1f, FontWeight.Bold).copy(fontSize = with(density) { 26.dp.toSp() })
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier.widthIn(max = 96.dp).clearAndSetSemantics { },
    ) {
        if (inSync) {
            Text(uiString(R.string.l10n_body_clock_dial_card_on_time_7c1e9b42), style = big, color = windowColour, maxLines = 1)
        } else {
            Text(
                uiString(
                    if (offsetMinutes > 0) R.string.l10n_body_clock_dial_card_late_4f8a2d10
                    else R.string.l10n_body_clock_dial_card_early_a93b7e55,
                ),
                style = NoopType.overline.copy(fontSize = with(density) { 11.dp.toSp() }),
                color = Palette.textTertiary,
                maxLines = 1,
            )
            Text(
                (if (offsetMinutes > 0) "+" else "−") + durationText(abs(offsetMinutes).toDouble()),
                style = big,
                color = Palette.statusWarning,
                maxLines = 1,
            )
        }
        Text(
            uiString(R.string.l10n_body_clock_dial_card_s_asleep_e2c94f07, durationText(asleepMinutes.toDouble())),
            style = NoopType.caption.copy(fontSize = with(density) { 12.dp.toSp() }),
            color = Palette.textTertiary,
            maxLines = 1,
            textAlign = TextAlign.Center,
        )
    }
}

/**
 * Which mark is which. Swatches drawn in the same treatment as the dial (solid night, flat band with end
 * hairlines) so the mapping cannot drift from the drawing. Twin of Apple `legend`.
 */
@Composable
private fun DialLegend(nightColour: Color, windowColour: Color, showNaps: Boolean) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(width = 18.dp, height = 6.dp).clip(RoundedCornerShape(Metrics.cornerXs)).background(nightColour))
        Spacer(Modifier.width(Metrics.space6))
        Text(uiString(R.string.l10n_body_clock_dial_card_last_night_6eaba4dd), style = NoopType.footnote, color = Palette.textTertiary)
        if (showNaps) {
            Spacer(Modifier.width(Metrics.space18))
            Box(Modifier.size(width = 18.dp, height = 4.dp).clip(RoundedCornerShape(Metrics.cornerXs)).background(nightColour.copy(alpha = NAP_ALPHA)))
            Spacer(Modifier.width(Metrics.space6))
            Text(uiString(R.string.l10n_sleep_screen_naps_2f83e350), style = NoopType.footnote, color = Palette.textTertiary)
        }
        Spacer(Modifier.width(Metrics.space18))
        Canvas(modifier = Modifier.size(width = 18.dp, height = 10.dp)) {
            drawRect(windowColour.copy(alpha = 0.28f))
            drawRect(windowColour, size = Size(2.dp.toPx(), size.height))
            drawRect(windowColour, topLeft = Offset(size.width - 2.dp.toPx(), 0f), size = Size(2.dp.toPx(), size.height))
        }
        Spacer(Modifier.width(Metrics.space6))
        Text(uiString(R.string.l10n_body_clock_dial_card_your_clock_1b91f5ee), style = NoopType.footnote, color = Palette.textTertiary)
    }
}

/** How much of the night's colour a nap arc carries: the same hue, lighter. Twin of Swift `napColour`. */
private const val NAP_ALPHA = 0.55f

/** A unix second as a fractional LOCAL clock hour — the dial's only input beyond the phase estimate. */
internal fun localClockHour(ts: Long): Double {
    val c = java.util.Calendar.getInstance()
    c.timeInMillis = ts * 1000L
    return c.get(java.util.Calendar.HOUR_OF_DAY) + c.get(java.util.Calendar.MINUTE) / 60.0
}

/**
 * A fractional clock hour as a time label in the app's Clock format setting (#1821). Anchored on today's
 * midnight purely to have an instant to format. Twin of Swift `BodyClockDialCard.clockLabel(hour:)`.
 */
internal fun clockHourLabel(hour: Double, is24h: Boolean): String {
    val c = java.util.Calendar.getInstance()
    c.set(java.util.Calendar.HOUR_OF_DAY, 0)
    c.set(java.util.Calendar.MINUTE, 0)
    c.set(java.util.Calendar.SECOND, 0)
    c.set(java.util.Calendar.MILLISECOND, 0)
    return clockTimeLabel(c.timeInMillis / 1000L + (hour * 60).roundToInt() * 60L, is24h)
}

/**
 * One dial numeral in the wearer's clock format: "06" on a 24-hour clock, "6 AM" on a 12-hour one
 * (midnight and noon read "12"), or a bare "3" when [withPeriod] is false. Twin of the Swift
 * `bodyClockHourLabel`.
 */
internal fun bodyClockHourLabel(hour: Int, uses24Hour: Boolean, am: String, pm: String, withPeriod: Boolean = true): String {
    if (uses24Hour) return String.format(java.util.Locale.ROOT, "%02d", hour)
    val h12 = if (hour % 12 == 0) 12 else hour % 12
    return if (withPeriod) "$h12 ${if (hour < 12) am else pm}" else "$h12"
}

/** Midnight at the top, clocking round to the right. Compose's zero angle is at 3 o'clock, hence the −90. */
internal fun hourAngleDegrees(hour: Double): Double = hour / 24.0 * 360.0 - 90.0

/** Sweep from [from] to [to] clockwise, always positive so an arc crossing midnight still draws. */
internal fun sweepHours(from: Double, to: Double): Double =
    ((to - from) % 24.0).let { if (it <= 0.0) it + 24.0 else it }

/**
 * The offset rounded to five minutes: the underlying phase is an activity fit, so a to-the-minute readout
 * would imply a precision the estimate does not carry. The ONE value both offset readouts use.
 */
internal fun bodyClockRoundedOffsetMinutes(offsetHours: Double): Int = (offsetHours * 60 / 5).roundToInt() * 5

/** The verdict, from the same rounded offset as the centre so the two cannot disagree. */
@Composable
private fun alignmentText(offsetMinutes: Int, inSync: Boolean): String {
    if (inSync) return uiString(R.string.l10n_body_clock_dial_card_in_sync_with_your_body_clock_4b5181c8)
    val amount = durationText(abs(offsetMinutes).toDouble())
    return if (offsetMinutes > 0) uiString(R.string.l10n_body_clock_dial_card_1_s_later_than_your_body_50b7d966, amount) else uiString(R.string.l10n_body_clock_dial_card_1_s_earlier_than_your_body_68877f50, amount)
}

