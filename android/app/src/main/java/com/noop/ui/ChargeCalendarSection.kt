package com.noop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import com.noop.R
import java.time.LocalDate

// MARK: - Charge calendar on the Charge detail page
//
// The recovery history strip that used to close the Trends screen. Trends is retired, so it is a section
// of the Charge (recovery) metric detail page, under the chart and the averages, drawn like the page's
// other sections: a hairline, an overline, then the content, with no card of its own. Apple draws a
// 53-week YearHeatStrip here; that bespoke grid has no Android equivalent, so this plots the same per-day
// recovery series as a bar strip and says so in its footnote. Twin of the Swift `ChargeYearCalendarSection`.

/**
 * The readings the strip plots: the trailing year (365 calendar days ending [today]), or the whole
 * history when [allHistory] is set (the page's range control is on ALL), oldest → newest.
 */
internal fun chargeCalendarWindow(readings: List<VitalReading>, allHistory: Boolean, today: LocalDate): List<VitalReading> {
    if (allHistory) return readings
    val cutoff = today.minusDays(364).toString()
    return readings.filter { it.day >= cutoff }
}

@Composable
internal fun ChargeCalendarSection(readings: List<VitalReading>, allHistory: Boolean) {
    val window = remember(readings, allHistory) {
        chargeCalendarWindow(readings, allHistory, LocalDate.now())
    }
    // Name the span the strip covers. All history only reads as such when it reaches past a year.
    val spansAll = allHistory && readings.firstOrNull()?.day?.let { it < LocalDate.now().minusDays(364).toString() } == true
    val span = if (spansAll) stringResource(R.string.trends_all_history) else stringResource(R.string.trends_trailing_days, 365)
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.space24)) {
        Box(Modifier.fillMaxWidth().height(Metrics.divider).background(Palette.hairline))
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.space16)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Overline(
                    stringResource(R.string.trends_calendar),
                    modifier = Modifier.weight(1f).semantics { heading() },
                )
                Text(
                    pluralStringResource(R.plurals.trends_n_days, window.size, window.size),
                    style = NoopType.footnote,
                    color = Palette.textTertiary,
                )
            }
            Text(span, style = NoopType.headline, color = Palette.textPrimary)
            if (window.size >= 2) {
                BarChart(
                    values = window.map { it.value },
                    modifier = Modifier.fillMaxWidth().height(Metrics.trendStripHeight),
                    color = Palette.chargeColor,
                )
            } else {
                Text(
                    stringResource(R.string.trends_not_enough_data),
                    style = NoopType.subhead,
                    color = Palette.textTertiary,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            Text(
                stringResource(R.string.trends_calendar_footnote),
                style = NoopType.footnote,
                color = Palette.textTertiary,
            )
        }
    }
}
