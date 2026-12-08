package com.noop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.ArrowDropUp
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.material.icons.rounded.Air
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material.icons.rounded.DirectionsWalk
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.FitnessCenter
import androidx.compose.material.icons.rounded.MonitorHeart
import com.noop.R
import com.noop.analytics.HRZoneSplit
import com.noop.data.DailyMetric
import com.noop.data.WorkoutRow
import java.text.NumberFormat
import java.time.LocalDate
import java.util.Locale
import kotlin.math.roundToInt

/**
 * Today's value of each input to a score, compared with the 30 days before it. Pure, so the comparison can be
 * tested without a view. Twin of Apple `ScoreInputCompare`.
 */
internal object ScoreInputCompare {
    const val WINDOW_DAYS = 30

    /** The day key [n] calendar days before [day] ("yyyy-MM-dd"), or null for an unparseable key. */
    fun dayMinus(day: String, n: Int): String? =
        runCatching { LocalDate.parse(day).minusDays(n.toLong()).toString() }.getOrNull()

    /** Mean of the values on the [WINDOW_DAYS] days BEFORE [day] (the day itself excluded); null when none has one. */
    fun priorMean(byDay: Map<String, Double>, day: String): Double? {
        var sum = 0.0
        var count = 0
        for (n in 1..WINDOW_DAYS) {
            val v = dayMinus(day, n)?.let { byDay[it] } ?: continue
            sum += v
            count++
        }
        return if (count == 0) null else sum / count
    }

    /** 1 above the 30-day mean, -1 below, 0 with nothing to compare or within 1% (too close to mean anything). */
    fun direction(today: Double?, mean: Double?): Int {
        if (today == null || mean == null) return 0
        val tolerance = maxOf(kotlin.math.abs(mean) * 0.01, 1e-9)
        return when {
            today > mean + tolerance -> 1
            today < mean - tolerance -> -1
            else -> 0
        }
    }
}

/**
 * Which workout sports count toward "Strength activity time": the strength names the workout catalog, the
 * activity-file importer and Health Connect use. Case-insensitive. Twin of Apple `StrengthSports`.
 */
internal object StrengthSports {
    val NAMES = setOf(
        "strength", "strength training", "weightlifting", "bodybuilding",
        "functional strength training", "traditional strength training",
    )

    fun isStrength(sport: String): Boolean = sport.trim().lowercase() in NAMES
}

/** One row of a score's inputs card. [direction] is [ScoreInputCompare.direction] against the 30 days before. */
internal data class ScoreInputRow(
    val id: String,
    val icon: ImageVector,
    val title: String,
    val valueText: String,
    val direction: Int,
)

/**
 * The inputs card under the Charge and Effort heroes: one divided row per input (icon, name, today's value
 * with an up or down marker against the last 30 days), and a footer saying what the markers compare. Flat,
 * design tokens only. Twin of Apple `ScoreInputsCard`.
 */
@Composable
internal fun ScoreInputsCard(rows: List<ScoreInputRow>) {
    NoopCard {
        Column(modifier = Modifier.fillMaxWidth()) {
            rows.forEachIndexed { idx, row ->
                if (idx > 0) HorizontalDivider(color = Palette.hairline)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 18.dp)
                        .clearAndSetSemantics { contentDescription = listOf(row.title, row.valueText).joinToString(", ") },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
                ) {
                    Icon(row.icon, contentDescription = null, tint = Palette.textSecondary, modifier = Modifier.size(24.dp))
                    Text(
                        row.title.uppercase(),
                        style = NoopType.subhead.copy(fontWeight = FontWeight.Bold, letterSpacing = 1.2.sp),
                        color = Palette.textPrimary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    if (row.direction != 0) Marker(up = row.direction > 0)
                    Text(row.valueText, style = NoopType.number(20f, weight = FontWeight.SemiBold), color = Palette.textPrimary)
                }
            }
            Spacer(Modifier.size(Metrics.space12))
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(Palette.surfaceInset, RoundedCornerShape(Metrics.space12))
                    .padding(Metrics.space12),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
            ) {
                Row {
                    Marker(up = true)
                    Marker(up = false)
                }
                Text(
                    buildAnnotatedString {
                        withStyle(SpanStyle(color = Palette.textPrimary)) { append(uiString(R.string.score_inputs_today)) }
                        append(" ")
                        withStyle(SpanStyle(color = Palette.textTertiary)) { append(uiString(R.string.score_inputs_vs_last_30_days)) }
                    },
                    style = NoopType.subhead,
                )
            }
        }
    }
}

@Composable
private fun Marker(up: Boolean) {
    Icon(
        if (up) Icons.Filled.ArrowDropUp else Icons.Filled.ArrowDropDown,
        contentDescription = null,
        tint = if (up) Palette.statusPositive else Palette.statusWarning,
        modifier = Modifier.size(18.dp).width(18.dp),
    )
}

/** Series ids of the Charge inputs (the Swift `chargeInputKeys`) and the Effort inputs read from workouts/steps. */
internal const val SCORE_INPUT_STRENGTH = "strength_min"
internal const val SCORE_INPUT_STEPS = "steps"

/**
 * Per-day history of each input to [key]'s score, keyed by input id then "yyyy-MM-dd". Recovery reads HRV,
 * resting HR and respiratory rate off the cached daily rows and Rest off the same resolved series as its own
 * detail; Effort reads the stored zone split, the strength sessions in [workouts] (the Workouts screen's
 * cross-source-deduplicated list) and the resolved step count. Twin of the
 * Apple `loadScoreInputs`.
 */
internal suspend fun loadScoreInputSeries(
    vm: AppViewModel,
    key: String,
    days: List<DailyMetric>,
    workouts: List<WorkoutRow>,
): Map<String, Map<String, Double>> {
    return if (key == "recovery") {
        mapOf(
            "hrv" to days.mapNotNull { r -> r.avgHrv?.let { r.day to it } }.toMap(),
            "rhr" to days.mapNotNull { r -> r.restingHr?.let { r.day to it.toDouble() } }.toMap(),
            "resp_rate" to days.mapNotNull { r -> r.respRateBpm?.let { r.day to it } }.toMap(),
            "sleep_performance" to vm.repo.resolvedSeries("sleep_performance", "my-whoop", "0000-00-00", "9999-99-99",
                strapDeviceId = vm.activeStrapId).points.associate { it.day to it.value },
        )
    } else {
        val zones = listOf(HRZoneSplit.LOW_KEY, HRZoneSplit.HIGH_KEY).associateWith { k ->
            vm.repo.resolvedSeries(k, "my-whoop", "0000-00-00", "9999-99-99", strapDeviceId = vm.activeStrapId)
                .points.associate { it.day to it.value }
        }
        val strength = HashMap<String, Double>()
        for (w in workouts) {
            if (!StrengthSports.isStrength(w.sport)) continue
            val day = localDayString(w.startTs)
            val minutes = (w.durationS ?: (w.endTs - w.startTs).toDouble()) / 60.0
            strength[day] = (strength[day] ?: 0.0) + maxOf(0.0, minutes)
        }
        val steps = buildSeriesVitalDetail(vm, "steps_est")?.readings?.associate { it.day to it.value } ?: emptyMap()
        zones + mapOf(SCORE_INPUT_STRENGTH to strength, SCORE_INPUT_STEPS to steps)
    }
}

/** The rows of [key]'s inputs card from [series] (see [loadScoreInputSeries]), today against the 30 days before. */
internal fun scoreInputRows(key: String, series: Map<String, Map<String, Double>>, today: String): List<ScoreInputRow> {
    fun row(id: String, icon: ImageVector, title: String, absentIsZero: Boolean = false, format: (Double) -> String): ScoreInputRow {
        val byDay = series[id] ?: emptyMap()
        val value = byDay[today] ?: if (absentIsZero) 0.0 else null
        val history = if (!absentIsZero) byDay else HashMap(byDay).also { h ->
            // A day with no strength workout is a day of zero strength time, not a missing day.
            for (n in 1..ScoreInputCompare.WINDOW_DAYS) ScoreInputCompare.dayMinus(today, n)?.let { h.putIfAbsent(it, 0.0) }
        }
        return ScoreInputRow(
            id = id, icon = icon, title = title,
            valueText = value?.let(format) ?: "—",
            direction = ScoreInputCompare.direction(value, ScoreInputCompare.priorMean(history, today)),
        )
    }
    if (key == "recovery") return listOf(
        row("hrv", Icons.Rounded.MonitorHeart, uiString(R.string.l10n_health_screen_heart_rate_variability_20f0069e)) {
            listOf(it.roundToInt().toString(), "ms").joinToString(" ")
        },
        row("rhr", Icons.Rounded.FavoriteBorder, uiString(R.string.l10n_health_screen_resting_heart_rate_9700f4d8)) {
            listOf(it.roundToInt().toString(), "bpm").joinToString(" ")
        },
        row("resp_rate", Icons.Rounded.Air, uiString(R.string.l10n_health_screen_respiratory_rate_3fbb532f)) {
            listOf(String.format(Locale.US, "%.1f", it), "rpm").joinToString(" ")
        },
        row("sleep_performance", Icons.Rounded.Bedtime, uiString(R.string.l10n_health_screen_rest_b79e5f48)) {
            it.roundToInt().toString() + "%"
        },
    )
    val steps = NumberFormat.getIntegerInstance()
    return listOf(
        row(HRZoneSplit.LOW_KEY, Icons.Rounded.FavoriteBorder, uiString(R.string.score_inputs_zones_1_3), format = ::durationText),
        row(HRZoneSplit.HIGH_KEY, Icons.Rounded.Favorite, uiString(R.string.score_inputs_zones_4_5), format = ::durationText),
        row(SCORE_INPUT_STRENGTH, Icons.Rounded.FitnessCenter, uiString(R.string.score_inputs_strength_time),
            absentIsZero = true, format = ::durationText),
        row(SCORE_INPUT_STEPS, Icons.Rounded.DirectionsWalk, uiString(R.string.l10n_health_screen_steps_cdde4f20)) {
            steps.format(it.roundToInt())
        },
    )
}
