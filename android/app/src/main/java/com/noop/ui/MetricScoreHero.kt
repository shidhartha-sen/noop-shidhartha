package com.noop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.noop.R

/** The detail keys that open on the Sleep-style score hero: Charge and Effort, the two other Today rings. */
internal val METRIC_SCORE_HERO_KEYS = setOf(HERO_CHARGE_METRIC_KEY, HERO_EFFORT_METRIC_KEY)

/**
 * The state word under the Charge / Effort score hero. Charge uses the Today synthesis bands (Depleted / Low /
 * Steady / Strong / Peak); Effort uses the strain gauge's load bands, read off the fill fraction so the 0–100
 * and 0–21 scales agree. Twin of Apple `MetricScoreHeroWords.word`.
 */
@Composable
internal fun metricScoreHeroWord(key: String, rawValue: Double): String =
    if (key == HERO_EFFORT_METRIC_KEY) {
        strainBandWord((rawValue / 100.0).coerceIn(0.0, 1.0)).lowercase().replaceFirstChar { it.uppercase() }
    } else {
        when {
            rawValue < 25 -> uiString(R.string.today_synthesis_depleted)
            rawValue < 50 -> uiString(R.string.today_synthesis_low)
            rawValue < 70 -> uiString(R.string.today_synthesis_steady)
            rawValue < 88 -> uiString(R.string.today_synthesis_strong)
            else -> uiString(R.string.today_synthesis_peak)
        }
    }

/**
 * The Charge / Effort detail's opening hero, built exactly like the Sleep screen's [RestHero]: a section
 * header naming the score, then the frosted hero card with the 184dp liquid vessel filled to the score and the
 * number counting up over it, the state word under it, and the "as of" day. [rawValue] is the stored 0–100
 * figure (it sets the fill and the word); [format] prints it on the user's display scale, the same formatter
 * the detail's chart and readings use, so the hero and the rows can never disagree.
 */
@Composable
internal fun MetricScoreHero(
    key: String,
    title: String,
    rawValue: Double,
    format: (Double) -> String,
    asOf: String,
    trailing: String?,
) {
    val tint = if (key == HERO_EFFORT_METRIC_KEY) Palette.effortColor else Palette.recoveryColor(rawValue)
    val word = metricScoreHeroWord(key, rawValue)
    // 26dp: the same corner as the Sleep and Today liquid hero cards (their private LIQUID_HERO_RADIUS).
    val shape = RoundedCornerShape(Metrics.cardRadius)
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.gap)) {
        SectionHeader(title, trailing = trailing)
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .background(Palette.heroFill.copy(alpha = Palette.heroFill.alpha * CardAppearance.opacity), shape)
                .border(1.dp, Palette.heroBorder.copy(alpha = Palette.heroBorder.alpha * CardAppearance.opacity), shape)
                .semantics { contentDescription = listOf(title, format(rawValue), word).joinToString(", ") },
        ) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(Metrics.space24),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(Metrics.space14),
            ) {
                SleepHeroVessel(
                    fraction = (rawValue / 100.0).coerceIn(0.0, 1.0),
                    value = rawValue,
                    tint = tint,
                    diameter = 184.dp,
                    format = format,
                )
                Text(word, style = NoopType.subhead, color = Palette.textSecondary)
                Text(asOf, style = NoopType.footnote, color = Palette.textTertiary)
            }
        }
    }
}

/**
 * The Charge / Effort detail's Info sheet: the score's name and a few lines on what it measures, about a third
 * of the screen tall. Twin of Apple `MetricDetailView.scoreInfoSheet`.
 */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
internal fun MetricInfoSheet(key: String, title: String, onDismiss: () -> Unit) {
    val sheetState = androidx.compose.material3.rememberModalBottomSheetState(skipPartiallyExpanded = true)
    androidx.compose.material3.ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = Palette.surfaceRaised,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .fillMaxHeight(0.34f)
                .padding(horizontal = Metrics.space24),
            verticalArrangement = Arrangement.spacedBy(Metrics.space12),
        ) {
            Text(title, style = NoopType.title2, color = Palette.textPrimary)
            Text(
                uiString(if (key == HERO_EFFORT_METRIC_KEY) R.string.metric_info_effort_body else R.string.metric_info_charge_body),
                style = NoopType.body,
                color = Palette.textSecondary,
            )
        }
    }
}
