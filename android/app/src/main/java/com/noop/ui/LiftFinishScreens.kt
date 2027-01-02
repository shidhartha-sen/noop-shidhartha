package com.noop.ui

import android.provider.Settings
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.noop.R
import com.noop.lift.LiftFormat
import com.noop.lift.LiftSummary
import java.time.Instant
import java.time.ZoneId
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.random.Random

// After the last set: how hard it was, then what it came to. Apple twin: `LiftFinishViews.swift`.

// MARK: - Effort

private val EFFORT_NAMES = listOf(
    R.string.lift_effort_1, R.string.lift_effort_2, R.string.lift_effort_3, R.string.lift_effort_4, R.string.lift_effort_5,
    R.string.lift_effort_6, R.string.lift_effort_7, R.string.lift_effort_8, R.string.lift_effort_9, R.string.lift_effort_10,
)
private val EFFORT_BODIES = listOf(
    R.string.lift_effort_1_body, R.string.lift_effort_2_body, R.string.lift_effort_3_body, R.string.lift_effort_4_body, R.string.lift_effort_5_body,
    R.string.lift_effort_6_body, R.string.lift_effort_7_body, R.string.lift_effort_8_body, R.string.lift_effort_9_body, R.string.lift_effort_10_body,
)

/** Blue at 1, yellow in the middle, orange and then red at 10. */
private fun effortColor(effort: Float): Color {
    val stops = listOf(1f to Color(0xFF9DB4F7), 3f to Color(0xFFF5DC8C), 5f to Color(0xFFFBC069), 6f to Color(0xFFFAA566), 8f to Color(0xFFF5805A), 10f to Color(0xFFE5533D))
    val next = stops.indexOfFirst { it.first >= effort }.coerceAtLeast(1)
    val (a, from) = stops[next - 1]
    val (b, to) = stops[next]
    return lerp(from, to, ((effort - a) / (b - a)).coerceIn(0f, 1f))
}

/** "How was the workout?": one number from 1 to 10, set by turning the dial. */
@Composable
internal fun LiftEffortScreen(saving: Boolean, onBack: () -> Unit, onSave: (Int) -> Unit) {
    var effort by remember { mutableIntStateOf(5) }
    LiftSheet(glow = lerp(FitnessStyle.sheet, if (effort >= 6) FitnessStyle.sheetWarm else FitnessStyle.sheetGold, (effort / 6f).coerceAtMost(1f))) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = FitnessStyle.pagePadding).padding(top = 108.dp, bottom = 130.dp),
        ) {
            Text(uiString(R.string.lift_how_was_it), style = NoopType.title2, color = FitnessStyle.textPrimary, textAlign = TextAlign.Center, modifier = Modifier.semantics { heading() })
            EffortDial(effort, { effort = it }, Modifier.padding(top = Metrics.space24).widthIn(max = 312.dp).fillMaxWidth())
            Text(uiString(EFFORT_NAMES[effort - 1]), style = NoopType.number(26f), color = FitnessStyle.textPrimary, modifier = Modifier.padding(top = Metrics.space16))
            Text(
                uiString(EFFORT_BODIES[effort - 1]), style = NoopType.subhead, color = FitnessStyle.textSecondary, textAlign = TextAlign.Center,
                modifier = Modifier.padding(top = Metrics.space8).widthIn(max = 290.dp),
            )
        }
        LiftRoundButton(Icons.AutoMirrored.Filled.ArrowBack, uiString(R.string.lift_back), Modifier.padding(Metrics.space16), onClick = onBack)
        LiftPill(
            uiString(R.string.lift_save_end), Modifier.align(Alignment.BottomCenter).fillMaxWidth().navigationBarsPadding().padding(FitnessStyle.pagePadding),
            solid = true, enabled = !saving,
        ) { onSave(effort) }
    }
}

private const val DIAL_START = 130f
private const val DIAL_SWEEP = 280f

@Composable
private fun EffortDial(effort: Int, onChange: (Int) -> Unit, modifier: Modifier) {
    val change by rememberUpdatedState(onChange)
    val label = uiString(R.string.lift_effort_label)
    val color = effortColor(effort.toFloat())
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .aspectRatio(1f)
            .semantics {
                contentDescription = label
                progressBarRangeInfo = ProgressBarRangeInfo(effort.toFloat(), 1f..10f, 8)
                setProgress { change(it.roundToInt().coerceIn(1, 10)); true }
            }
            .pointerInput(Unit) {
                fun turn(at: Offset) {
                    val angle = Math.toDegrees(atan2(at.y - size.height / 2.0, at.x - size.width / 2.0)).toFloat()
                    val along = ((angle - DIAL_START) % 360f + 360f) % 360f
                    // In the gap at the foot, the nearer end wins.
                    val turned = if (along <= DIAL_SWEEP) along else if (along < (DIAL_SWEEP + 360f) / 2) DIAL_SWEEP else 0f
                    change((1 + turned / DIAL_SWEEP * 9).roundToInt())
                }
                awaitEachGesture {
                    val down = awaitFirstDown()
                    down.consume()
                    turn(down.position)
                    drag(down.id) { it.consume(); turn(it.position) }
                }
            },
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val width = 20.dp.toPx()
            val inset = width / 2 + 4.dp.toPx()
            val box = Size(size.width - inset * 2, size.height - inset * 2)
            val at = Offset(inset, inset)
            drawArc(FitnessStyle.track.copy(alpha = 1f).let { if (Palette.isLight) Color(0xFFEAEAEC) else it }, DIAL_START, DIAL_SWEEP, false, at, box, style = Stroke(width, cap = StrokeCap.Round))
            val filled = DIAL_SWEEP * (effort - 1) / 9f
            // Short pieces, each in its own shade: a sweep gradient would tear where the circle closes.
            val step = 3f
            var done = 0f
            while (done < filled) {
                drawArc(
                    effortColor(1 + 9 * done / DIAL_SWEEP), DIAL_START + done, minOf(step + 0.6f, filled - done), false, at, box,
                    style = Stroke(width, cap = if (done == 0f) StrokeCap.Round else StrokeCap.Butt),
                )
                done += step
            }
            val radius = box.width / 2
            for (i in 0..9) {
                val a = (DIAL_START + DIAL_SWEEP * i / 9f) * PI.toFloat() / 180f
                val dot = Offset(center.x + radius * cos(a), center.y + radius * sin(a))
                if (i == effort - 1) {
                    drawCircle(Color(0x22000000), 14.dp.toPx(), dot + Offset(0f, 1.5.dp.toPx()))
                    drawCircle(Color.White, 13.dp.toPx(), dot)
                    drawCircle(color, 7.dp.toPx(), dot)
                } else {
                    drawCircle(Color.White, 3.5.dp.toPx(), dot)
                }
            }
        }
        Text(
            effort.toString(),
            style = NoopType.number(64f).copy(shadow = Shadow(color.copy(alpha = 0.55f), blurRadius = 34f)), color = color,
            modifier = Modifier.clearAndSetSemantics {},
        )
        for ((value, side) in listOf("1" to -1, "10" to 1)) {
            Text(
                value, style = NoopType.number(15f, FontWeight.Medium), color = FitnessStyle.textSecondary,
                modifier = Modifier.align(Alignment.BottomCenter).offset(x = (56 * side).dp, y = (-26).dp).clearAndSetSemantics {},
            )
        }
    }
}

// MARK: - Summary

/** What the heart rate came to once the strap's readings are in. Null parts are still waiting, or never measured. */
internal data class LiftMeasured(val strain: Double? = null, val activeKcal: Double? = null, val totalKcal: Double? = null)

@Composable
internal fun LiftSummaryScreen(
    summary: LiftSummary, measured: LiftMeasured, canUpdate: Boolean, celebrate: Boolean,
    onDone: () -> Unit, onDelete: () -> Unit, onUpdate: () -> Unit, onView: () -> Unit,
) {
    val context = LocalContext.current
    val units = UnitPrefs.system(context)
    val scroll = rememberScrollState()
    val compact by remember { derivedStateOf { scroll.value > 420 } }
    var deleting by remember { mutableStateOf(false) }
    val name = summary.session.programName ?: uiString(R.string.fitness_strength)
    val started = remember(summary) {
        val at = Instant.ofEpochSecond(summary.session.startTs).atZone(ZoneId.systemDefault())
        formatDay(at.toLocalDate(), "MMMd") + " · " + android.text.format.DateFormat.getTimeFormat(context).format(java.util.Date(summary.session.startTs * 1000))
    }
    LiftSheet {
        if (celebrate) Confetti(Modifier.fillMaxWidth().height(330.dp))
        Column(
            verticalArrangement = Arrangement.spacedBy(Metrics.space12),
            modifier = Modifier.fillMaxSize().verticalScroll(scroll).padding(horizontal = Metrics.space16).padding(top = 72.dp, bottom = 190.dp),
        ) {
            Column(Modifier.fillMaxWidth().padding(bottom = 36.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Text("👏", style = NoopType.number(48f), modifier = Modifier.clearAndSetSemantics {})
                Text(name, style = NoopType.title2, color = FitnessStyle.textPrimary, textAlign = TextAlign.Center, modifier = Modifier.padding(top = Metrics.space12).semantics { heading() })
                Text(started, style = liftDetail, color = FitnessStyle.textTertiary)
            }
            LiftCard {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space16)) {
                    StrainRing(measured.strain)
                    Column {
                        Text(uiString(R.string.lift_activity_strain), style = NoopType.headline, color = FitnessStyle.textPrimary)
                        Text(strainLine(measured.strain), style = liftDetail, color = FitnessStyle.textTertiary)
                    }
                }
            }
            LiftCard {
                Column(verticalArrangement = Arrangement.spacedBy(Metrics.space16)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(36.dp)) {
                        Figure(uiString(R.string.lift_active_duration), LiftFormat.clock(summary.activeSeconds).removePrefix("0"), null)
                        Figure(uiString(R.string.lift_total_duration), LiftFormat.clock(summary.seconds).removePrefix("0"), null)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(36.dp)) {
                        Figure(uiString(R.string.lift_total_reps), summary.totalReps.toString(), null)
                        Figure(uiString(R.string.lift_total_weight), LiftFormat.trim(LiftFormat.display(summary.totalKg, units).roundToInt().toDouble()), UnitFormatter.massUnit(units))
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(36.dp)) {
                        Figure(uiString(R.string.lift_active_energy), measured.activeKcal?.roundToInt()?.toString() ?: "—", uiString(R.string.lift_kcal))
                        Figure(uiString(R.string.lift_total_energy), measured.totalKcal?.roundToInt()?.toString() ?: "—", uiString(R.string.lift_kcal))
                    }
                }
            }
            summary.exercises.forEach { (exercise, sets) ->
                LiftCard {
                    LiftCardHead(exercise, exerciseLine(exercise, sets.size), large = false)
                    Spacer(Modifier.height(Metrics.space12))
                    LiftTable(sets.map { LiftTableRow(it.isWarmup, it.weightKg, it.reps, it.restSec?.takeIf { s -> s > 0 }?.let(LiftFormat::rest)) }, rest = true)
                }
            }
        }
        Row(
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space8),
            modifier = Modifier.fillMaxWidth().padding(Metrics.space16),
        ) {
            LiftRoundButton(Icons.Filled.Close, uiString(R.string.lift_close), onClick = onDone)
            Column(Modifier.weight(1f).alpha(if (compact) 1f else 0f).clearAndSetSemantics {}, horizontalAlignment = Alignment.CenterHorizontally) {
                Text(name, style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(started, style = NoopType.caption, color = FitnessStyle.textTertiary)
            }
            LiftRoundButton(Icons.Filled.DeleteOutline, uiString(R.string.lift_delete_workout), fill = FitnessStyle.finishFill, tint = FitnessStyle.finishText) { deleting = true }
        }
        Column(
            verticalArrangement = Arrangement.spacedBy(Metrics.space12),
            modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth().navigationBarsPadding().padding(Metrics.space16),
        ) {
            LiftPill(uiString(R.string.lift_done), Modifier.fillMaxWidth(), solid = true, onClick = onDone)
            Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space12)) {
                if (canUpdate) LiftPill(uiString(R.string.lift_update_template), Modifier.weight(1f), onClick = onUpdate)
                LiftPill(uiString(R.string.lift_view_activity), Modifier.weight(1f), onClick = onView)
            }
        }
    }
    if (deleting) LiftConfirm(uiString(R.string.lift_delete_body), uiString(R.string.lift_delete_workout), { deleting = false }, onConfirm = onDelete)
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.Figure(name: String, value: String, unit: String?) {
    Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
        Text(name, style = liftDetail, color = FitnessStyle.textTertiary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Row(verticalAlignment = Alignment.Bottom) {
            Text(value, style = NoopType.number(24f), color = FitnessStyle.textPrimary)
            unit?.let { Text(" " + it, style = liftDetail, color = FitnessStyle.textTertiary, modifier = Modifier.padding(bottom = 3.dp)) }
        }
    }
}

@Composable
private fun strainLine(strain: Double?): String = uiString(
    when {
        strain == null -> R.string.lift_strain_waiting
        strain < 100 * 10 / 21.0 -> R.string.lift_strain_light
        strain < 100 * 14 / 21.0 -> R.string.lift_strain_moderate
        strain < 100 * 18 / 21.0 -> R.string.lift_strain_hard
        else -> R.string.lift_strain_max
    },
)

/** The workout's strain in the user's own scale, inside a ring filled as far as it goes. */
@Composable
private fun StrainRing(strain: Double?) {
    val scale = UnitPrefs.effortScale(LocalContext.current)
    Box(Modifier.size(50.dp), contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val width = 5.dp.toPx()
            val box = Size(size.width - width, size.height - width)
            val at = Offset(width / 2, width / 2)
            drawArc(if (Palette.isLight) Color(0xFFF0F0F2) else FitnessStyle.track, 0f, 360f, false, at, box, style = Stroke(width))
            if (strain != null) drawArc(FitnessStyle.warmup, -90f, (360 * strain / 100).toFloat(), false, at, box, style = Stroke(width, cap = StrokeCap.Round))
        }
        Text(strain?.let { UnitFormatter.effortValue(it, scale).roundToInt().toString() } ?: "—", style = NoopType.number(18f), color = FitnessStyle.warmup)
    }
}

/** Paper falling once, then lying where it landed, faint. Held still when the system asks for less motion. */
@Composable
private fun Confetti(modifier: Modifier) {
    val still = Settings.Global.getFloat(LocalContext.current.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    val fall = remember { Animatable(if (still) 1f else 0f) }
    LaunchedEffect(Unit) { fall.animateTo(1f, tween(2600, easing = LinearEasing)) }
    val bits = remember { Random(7).let { r -> List(90) { FloatArray(6) { r.nextFloat() } } } }
    val colors = remember { listOf(0xFFF7B5C4, 0xFFBFD3F7, 0xFFF9DC9C, 0xFFBDE5CF, 0xFFD5C3F2, 0xFFF9C6A5).map { Color(it) } }
    Canvas(modifier) {
        bits.forEachIndexed { i, b ->
            // Each bit starts above the sheet, falls at its own pace, and stays at its own height.
            val rest = b[1] * b[1] * size.height
            val t = (fall.value * (1.2f + b[2])).coerceAtMost(1f)
            val y = -20.dp.toPx() + (rest + 20.dp.toPx()) * (1 - (1 - t) * (1 - t))
            val x = b[0] * size.width + sin((t * 2 + b[3]) * 2 * PI.toFloat()) * 10.dp.toPx() * (1 - t)
            rotate(b[4] * 360 + 300 * (1 - t), Offset(x, y)) {
                drawRect(colors[i % colors.size].copy(alpha = 1f - 0.6f * b[1]), Offset(x, y), Size((4 + 6 * b[5]).dp.toPx(), (7 + 5 * b[2]).dp.toPx()))
            }
        }
    }
}
