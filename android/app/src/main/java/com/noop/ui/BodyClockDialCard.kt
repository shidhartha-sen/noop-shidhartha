package com.noop.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material.icons.filled.Alarm
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Hotel
import androidx.compose.material3.Icon
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.material3.Text
import androidx.compose.material.icons.Icons
import androidx.compose.ui.platform.LocalContext
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.noop.R
import com.noop.analytics.CircadianEngine
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

// MARK: - 24 h body-clock dial (#1680)
//
// Two concentric arcs on one ring: the outer is where the body clock wanted the night, the inner is where
// it happened. Overlap is the whole message — the card exists so "was last night's timing right" is
// answerable at a glance, which the text-only BodyClockCard on the Health screen cannot do.
//
// VOCABULARY. The caption measures sleepWindowOffsetHours — the distance between the two ARCS DRAWN — and
// NOT offsetVsScheduleMinutes, which compares the clock to the wearer's habitual schedule and is what the
// Health card already reports. The two disagree exactly when someone keeps a consistent schedule that does
// not suit their clock, and that is the case this dial exists to show, so captioning it with the other
// number would contradict the picture.
//
// Nothing here computes a metric: the window, the offset and the chronotype all come from CircadianEngine,
// byte-identical with the Swift twin. Only the drawing is per-platform (visual parity, not pixel parity).

/**
 * The dial card. [actualBedHour] / [actualWakeHour] are the night's own clock hours (0..<24, fractional),
 * taken from the scored session by the caller. Twin of Apple `BodyClockDialCard`.
 */
@Composable
fun BodyClockDialCard(
    estimate: CircadianEngine.PhaseEstimate,
    actualBedHour: Double,
    actualWakeHour: Double,
) {
    // One hue for both arcs, told apart by dash and weight rather than by a second colour. Two blues
    // competed with the background image; a single legible one plus a dashed, lighter reference does not.
    val hue = Palette.restLine
    // The night's length, taken the long way round the clock when it crosses midnight.
    val durationHours = ((actualWakeHour - actualBedHour) % 24.0).let { if (it <= 0.0) it + 24.0 else it }
    // null exactly when the night's length is non-positive or a full day — the same input that makes
    // sweepHours wrap to 24 h and draw the actual arc as a complete ring. A full circle with no ideal arc
    // beside it would state something false about the night, so the card stands down. Mirrors Swift.
    val ideal = CircadianEngine.idealSleepWindow(estimate.tempMinHour, durationHours) ?: return
    val offsetHours = CircadianEngine.sleepWindowOffsetHours(estimate.tempMinHour, actualWakeHour)
    val alignment = alignmentText(offsetHours)
    // Resolved outside the Canvas: rememberVectorPainter is a composable and cannot be called in a
    // DrawScope.
    val bedPainter = rememberVectorPainter(Icons.Filled.Hotel)
    val alarmPainter = rememberVectorPainter(Icons.Filled.Alarm)
    val sparklePainter = rememberVectorPainter(Icons.Filled.AutoAwesome)
    val sunPainter = rememberVectorPainter(Icons.Filled.WbSunny)
    // The numerals follow the system 12/24-hour setting ("06" or "6 AM").
    val context = LocalContext.current
    val uses24Hour = android.text.format.DateFormat.is24HourFormat(context)
    val amPm = remember { java.text.DateFormatSymbols.getInstance(java.util.Locale.getDefault()).amPmStrings }
    val dialLabel = uiString(R.string.l10n_body_clock_dial_card_body_clock_dial_03cdbc31)
    val durationLabel = durationText(durationHours * 60.0)

    NoopCard(tint = hue) {
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.gap)) {
            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                Column(modifier = Modifier.weight(1f)) {
                    Overline(uiString(R.string.l10n_body_clock_dial_card_body_clock_b0b9b988))
                    Text(
                        uiString(R.string.l10n_body_clock_dial_card_last_night_against_your_clock_9183a37c),
                        style = NoopType.footnote,
                        color = Palette.textTertiary,
                    )
                }
            }

            // Bedtime and wake, large, above the dial: the two clock times the capsule on the ring spans,
            // so the picture can be read without counting ticks. Twin of the Swift `timesRow`.
            Row(modifier = Modifier.fillMaxWidth()) {
                DialTimeColumn(Icons.Filled.Hotel, uiString(R.string.body_clock_bedtime),
                    bodyClockTimeLabel(actualBedHour, uses24Hour, amPm[0], amPm[1]), hue, Modifier.weight(1f))
                DialTimeColumn(Icons.Filled.Alarm, uiString(R.string.body_clock_wake),
                    bodyClockTimeLabel(actualWakeHour, uses24Hour, amPm[0], amPm[1]), hue, Modifier.weight(1f))
            }

            // Paint hoisted and remembered, the idiom `Charts.kt` uses for canvas text. Size and weight
            // are set per numeral inside the draw, in dp scaled with the dial — NEVER sp, which follows
            // the system font scale and would grow the numerals into the ticks of a fixed-radius dial.
            val labelPaint = remember {
                android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
                    textAlign = android.graphics.Paint.Align.CENTER
                }
            }
            val primaryArgb = Palette.textPrimary.toArgb()
            val tertiaryArgb = Palette.textTertiary.toArgb()

            Canvas(
                modifier = Modifier
                    .fillMaxWidth()
                    // 2026-12: 320dp (was 260), sized like a phone's sleep-schedule dial.
                    .height(320.dp)
                    .semantics { contentDescription = dialLabel },
            ) {
                val side = min(size.width, size.height)
                val centre = Offset(size.width / 2f, size.height / 2f)
                // NAMED BANDS, outermost first, twin of the Swift `DialGeometry`: a thick day TRACK
                // holding the night CAPSULE, the dashed REFERENCE arc just inside it, then the clock FACE
                // with its tick band, numerals and the night/day glyphs. The offsets are a FRACTION of the
                // rim (exactly 1 at the tuned 150 dp), so a narrow card keeps its proportions, and
                // `BodyClockDialLayoutTest` asserts the bands cannot overlap (#2350).
                val rim = side / 2f - 4.dp.toPx()
                val scale = rim / 150.dp.toPx()
                fun k(v: Float) = v.dp.toPx() * scale
                val ring = rim - k(22f)
                val reference = rim - k(50f)
                val face = rim - k(58f)
                val numeralRadius = rim - k(84f)
                val glyphRadius = rim - k(108f)
                fun at(hour: Double, radius: Float): Offset {
                    val a = Math.toRadians(hourAngleDegrees(hour))
                    return Offset(centre.x + (cos(a) * radius).toFloat(), centre.y + (sin(a) * radius).toFloat())
                }
                fun glyphAt(painter: androidx.compose.ui.graphics.vector.VectorPainter, c: Offset, s: Float,
                            tint: androidx.compose.ui.graphics.Color) {
                    translate(left = c.x - s / 2f, top = c.y - s / 2f) {
                        with(painter) { draw(Size(s, s), colorFilter = ColorFilter.tint(tint)) }
                    }
                }

                // The whole day as a thick, recessed ring: the night capsule rides in it, so the picture
                // reads as "this slice of the day".
                drawCircle(color = Palette.surfaceInset, radius = ring, center = centre,
                    style = Stroke(width = k(44f)))

                // The clock face: a raised disc with a soft shadow beneath it.
                drawCircle(color = androidx.compose.ui.graphics.Color.Black.copy(alpha = 0.12f),
                    radius = face + k(1.5f), center = centre + Offset(0f, k(2f)))
                drawCircle(color = Palette.surfaceRaised, radius = face, center = centre)

                // A tick every quarter hour, longer at each hour and longest at the four cardinal hours.
                val tickOuter = face - k(4f)
                for (q in 0 until 96) {
                    val isHour = q % 4 == 0
                    val isCardinal = q % 24 == 0
                    val len = k(if (isCardinal) 10f else if (isHour) 8f else 3f)
                    drawLine(
                        color = if (isCardinal) Palette.textSecondary
                        else Palette.textTertiary.copy(alpha = if (isHour) 0.7f else 0.4f),
                        start = at(q / 4.0, tickOuter - len),
                        end = at(q / 4.0, tickOuter),
                        strokeWidth = k(if (isHour) 1.5f else 1f),
                    )
                }

                // Numerals every two hours in the wearer's clock format: the four cardinal hours bold, the
                // rest lighter. `drawText` places the BASELINE, so it is nudged down by about a third of
                // the text size to centre on the radius.
                for (h in 0 until 24 step 2) {
                    val isCardinal = h % 6 == 0
                    val text = bodyClockHourLabel(h, uses24Hour)
                    labelPaint.textSize = 15.dp.toPx() * scale
                    labelPaint.isFakeBoldText = isCardinal
                    labelPaint.color = if (isCardinal) primaryArgb else tertiaryArgb
                    val p = at(h.toDouble(), numeralRadius)
                    drawContext.canvas.nativeCanvas.drawText(text, p.x, p.y + labelPaint.textSize * 0.35f, labelPaint)
                }

                // Sparkles under midnight and a sun above noon, so night and day read at a glance.
                glyphAt(sparklePainter, at(0.0, glyphRadius), k(18f), hue)
                glyphAt(sunPainter, at(12.0, glyphRadius), k(18f), Palette.metricAmber)

                fun arcStroke(radius: Float, from: Double, to: Double,
                              colour: androidx.compose.ui.graphics.Color, style: Stroke) {
                    drawArc(
                        color = colour,
                        startAngle = hourAngleDegrees(from).toFloat(),
                        sweepAngle = (sweepHours(from, to) / 24.0 * 360.0).toFloat(),
                        useCenter = false,
                        topLeft = Offset(centre.x - radius, centre.y - radius),
                        size = Size(radius * 2, radius * 2),
                        style = style,
                    )
                }

                // The chronotype-ideal window, dashed, just inside the track. BUTT caps (a round cap
                // closes the gaps into a line that looks solid), and each dash LONGER than the stroke is
                // wide, or it reads as a radial hash (#2350).
                arcStroke(reference, ideal.bedHour, ideal.wakeHour, hue.copy(alpha = 0.7f),
                    Stroke(width = k(5f), cap = StrokeCap.Butt,
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(k(10f), k(8f)))))

                // Last night as a raised capsule riding in the track, from bedtime to wake: a soft shadow,
                // a raised fill tinted with the hue, fine stripes every ten minutes, and round ends holding
                // a bed at ONSET and an alarm at WAKE so the two ends cannot be confused.
                val capsule = k(32f)
                arcStroke(ring, actualBedHour, actualWakeHour,
                    androidx.compose.ui.graphics.Color.Black.copy(alpha = 0.18f),
                    Stroke(width = capsule + k(3f), cap = StrokeCap.Round))
                arcStroke(ring, actualBedHour, actualWakeHour, Palette.surfaceRaised,
                    Stroke(width = capsule, cap = StrokeCap.Round))
                arcStroke(ring, actualBedHour, actualWakeHour, hue.copy(alpha = 0.28f),
                    Stroke(width = capsule, cap = StrokeCap.Round))
                val span = sweepHours(actualBedHour, actualWakeHour)
                val clearHours = ((k(16f) + 6.dp.toPx() * scale) / ring) / (2 * Math.PI) * 24.0
                var t = clearHours
                while (t <= span - clearHours) {
                    val hour = actualBedHour + t
                    drawLine(
                        color = hue.copy(alpha = 0.55f),
                        start = at(hour, ring - k(7f)),
                        end = at(hour, ring + k(7f)),
                        strokeWidth = k(2f),
                        cap = StrokeCap.Round,
                    )
                    t += 10.0 / 60.0
                }
                glyphAt(bedPainter, at(actualBedHour, ring), k(16f), hue)
                glyphAt(alarmPainter, at(actualWakeHour, ring), k(16f), hue)
            }

            // The night's length, large and centred under the dial, then the verdict beneath it.
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(durationLabel, style = NoopType.number(28f, FontWeight.Bold), color = Palette.textPrimary)
                Text(alignment, style = NoopType.subhead, color = Palette.textSecondary, textAlign = TextAlign.Center)
                CircadianEngine.chronotype(estimate)?.let { c ->
                    Text(chronotypeText(c), style = NoopType.footnote, color = Palette.textTertiary)
                }
            }

            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
                DialLegend(hue)
            }
        }
    }
}

/** One header column: icon + overline title, then the clock time large. Twin of the Swift `timeColumn`. */
@Composable
private fun DialTimeColumn(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    title: String,
    time: String,
    hue: androidx.compose.ui.graphics.Color,
    modifier: Modifier,
) {
    Column(modifier = modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, contentDescription = null, tint = hue, modifier = Modifier.size(14.dp))
            Spacer(Modifier.width(4.dp))
            Overline(title)
        }
        Text(time, style = NoopType.number(30f, FontWeight.Bold), color = Palette.textPrimary)
    }
}

/**
 * Which arc is which. Without this the card shows two bands and no way to tell them apart — "outer means
 * ideal" is an arbitrary choice, not something a reader can infer. The swatches are drawn with the SAME
 * stroke style as the arcs so the mapping cannot drift apart from the drawing. Twin of Apple `legend`.
 */
@Composable
private fun DialLegend(hue: androidx.compose.ui.graphics.Color) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        LegendItem(hue, dashed = false, label = uiString(R.string.l10n_body_clock_dial_card_last_night_6eaba4dd))
        Spacer(Modifier.width(14.dp))
        LegendItem(hue.copy(alpha = 0.7f), dashed = true, label = uiString(R.string.l10n_body_clock_dial_card_your_clock_1b91f5ee))
    }
}

@Composable
private fun LegendItem(colour: androidx.compose.ui.graphics.Color, dashed: Boolean, label: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Canvas(modifier = Modifier.size(width = 18.dp, height = 4.dp)) {
            drawLine(
                color = colour,
                start = Offset(0f, size.height / 2f),
                end = Offset(size.width, size.height / 2f),
                strokeWidth = 3.dp.toPx(),
                cap = if (dashed) StrokeCap.Butt else StrokeCap.Round,
                pathEffect = if (dashed) {
                    PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 3.dp.toPx()))
                } else {
                    null
                },
            )
        }
        Spacer(Modifier.width(5.dp))
        Text(label, style = NoopType.footnote, color = Palette.textTertiary)
    }
}

/** A unix second as a fractional LOCAL clock hour — the dial's only input beyond the phase estimate. */
internal fun localClockHour(ts: Long): Double {
    val c = java.util.Calendar.getInstance()
    c.timeInMillis = ts * 1000L
    return c.get(java.util.Calendar.HOUR_OF_DAY) + c.get(java.util.Calendar.MINUTE) / 60.0
}

/**
 * One dial numeral in the wearer's clock format: "06" on a 24-hour clock, a bare "6" on a 12-hour one
 * (midnight and noon read "12"). No AM/PM suffix: "6 AM" is twice as wide and would run into the ticks,
 * and the sparkles at midnight and the sun at noon already say which half of the day a numeral is in.
 * Twin of the Swift `bodyClockHourLabel`.
 */
internal fun bodyClockHourLabel(hour: Int, uses24Hour: Boolean): String {
    if (uses24Hour) return String.format(java.util.Locale.ROOT, "%02d", hour)
    return "${if (hour % 12 == 0) 12 else hour % 12}"
}

/**
 * A fractional clock hour as "22:05" on a 24-hour clock or "10:05 PM" on a 12-hour one, rounded to the
 * minute. Twin of the Swift `bodyClockTimeLabel`.
 */
internal fun bodyClockTimeLabel(hour: Double, uses24Hour: Boolean, am: String, pm: String): String {
    val total = ((Math.round(hour * 60.0).toInt() % 1440) + 1440) % 1440
    val h = total / 60
    val m = total % 60
    if (uses24Hour) return String.format(java.util.Locale.ROOT, "%02d:%02d", h, m)
    val h12 = if (h % 12 == 0) 12 else h % 12
    return String.format(java.util.Locale.ROOT, "%d:%02d", h12, m) + " " + (if (h < 12) am else pm)
}

/** Midnight at the top, clocking round to the right. Compose's zero angle is at 3 o'clock, hence the −90. */
internal fun hourAngleDegrees(hour: Double): Double = hour / 24.0 * 360.0 - 90.0

/** Sweep from [from] to [to] clockwise, always positive so an arc crossing midnight still draws. */
internal fun sweepHours(from: Double, to: Double): Double =
    ((to - from) % 24.0).let { if (it <= 0.0) it + 24.0 else it }

/**
 * Rounded to five minutes: the underlying phase is an activity fit, so a to-the-minute caption would imply
 * a precision the estimate does not carry.
 */
@Composable
private fun alignmentText(offsetHours: Double): String {
    val minutes = (offsetHours * 60 / 5).roundToInt() * 5
    if (kotlin.math.abs(minutes) < 30) return uiString(R.string.l10n_body_clock_dial_card_in_sync_with_your_body_clock_4b5181c8)
    val absMinutes = kotlin.math.abs(minutes)
    val amount = if (absMinutes >= 60) String.format(java.util.Locale.getDefault(), "%.1f h", absMinutes / 60.0) else "$absMinutes min"
    return if (minutes > 0) uiString(R.string.l10n_body_clock_dial_card_1_s_later_than_your_body_50b7d966, amount) else uiString(R.string.l10n_body_clock_dial_card_1_s_earlier_than_your_body_68877f50, amount)
}

@Composable
private fun chronotypeText(c: CircadianEngine.Chronotype): String = when (c) {
    CircadianEngine.Chronotype.MORNING -> uiString(R.string.l10n_body_clock_dial_card_morning_type_289dd7bf)
    CircadianEngine.Chronotype.INTERMEDIATE -> uiString(R.string.l10n_body_clock_dial_card_intermediate_type_a7b6b74c)
    CircadianEngine.Chronotype.EVENING -> uiString(R.string.l10n_body_clock_dial_card_evening_type_3e1ce111)
}
