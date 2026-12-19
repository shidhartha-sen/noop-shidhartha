package com.noop.ui

import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.IosShare
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import com.noop.R
import com.noop.analytics.WeeklyDigestEngine
import com.noop.data.DailyMetric
import kotlinx.coroutines.launch

// MARK: - Week in review on Today
//
// The week-in-review digest (#208) with prev/next week browsing (#710) and the share-recap image. It used
// to sit at the top of the Trends screen; Trends is retired, so it is a card at the foot of Today. Twin of
// the Swift `WeekInReviewCard`.

/**
 * The most-negative weekOffset allowed: the number of whole Mon–Sun weeks between the earliest day we
 * hold and this week. Beyond it there's no data to digest, so the back chevron disables. 0 when history
 * is empty or unparseable (so we stay on this week). `days` is oldest → newest. Mirrors the Swift
 * `WeekInReviewCard.minWeekOffset`.
 */
internal fun weekInReviewMinOffset(days: List<DailyMetric>, today: String): Int {
    val earliest = days.firstOrNull()?.day ?: return 0
    val earliestMon = WeeklyDigestEngine.mondayOfWeek(earliest) ?: return 0
    val thisMon = WeeklyDigestEngine.mondayOfWeek(today) ?: return 0
    var off = 0
    var mon = thisMon
    // Walk weeks back until we pass the earliest week. Hard cap ~10 years so a bad date can't spin.
    while (mon > earliestMon && off > -520) {
        mon = WeeklyDigestEngine.addDays(mon, -7)
        off -= 1
    }
    return off
}

/**
 * The Week-in-review card: a header row (title + share button), the week stepper, then the digest for
 * the selected week. Hidden only when the WHOLE history is empty; an empty PAST week still shows the
 * chevrons so the wearer can step on.
 *
 * [recentDays] is Today's bounded window, used until the full merged history loads (the stepper needs
 * every week we hold) and as the signal to reload it when a new day lands.
 */
@Composable
fun WeekInReviewCard(vm: AppViewModel, recentDays: List<DailyMetric>, modifier: Modifier = Modifier) {
    var fullHistory by remember { mutableStateOf<List<DailyMetric>?>(null) }
    LaunchedEffect(recentDays.lastOrNull()?.day) {
        // Merged: imported WHOOP days win, on-device computed days gap-fill. Reads the ACTIVE strap id so
        // daysMerged resolves the active-id ∪ canonical "my-whoop" union (SPINE / #814).
        fullHistory = runCatching { vm.repo.daysMerged(vm.activeStrapId) }.getOrNull()
    }
    val days = fullHistory ?: recentDays
    if (days.isEmpty()) return

    // 0 = the week containing today; each step back is one Mon–Sun week earlier, clamped so it never runs
    // past the earliest day we hold. Re-clamped when the history changes (an import can add weeks).
    var weekOffset by remember { mutableStateOf(0) }
    val minWeekOffset = remember(days) { weekInReviewMinOffset(days, logicalDayKeyNow()) }
    LaunchedEffect(minWeekOffset) { weekOffset = weekOffset.coerceIn(minWeekOffset, 0) }

    // Anchor day for this offset = today shifted back by weekOffset whole weeks; the engine snaps it to
    // that week's Monday.
    val anchorDay = remember(weekOffset) { WeeklyDigestEngine.addDays(logicalDayKeyNow(), weekOffset * 7) }
    // #268/#463: past weeks quote Effort on the user's display scale too.
    val context = LocalContext.current
    val factor = effortDisplayFactor(UnitPrefs.effortScale(context))
    val digest = remember(days, anchorDay, factor) {
        buildWeeklyDigest(days, anchorDay, effortDisplayFactor = factor)
    }
    // "Share recap" capture: track the digest's on-screen bounds, then draw the Compose host view and crop
    // (RecapShare.captureCropped); the Compose-1.7 GraphicsLayer capture API isn't in this 1.6.8 build.
    val scope = rememberCoroutineScope()
    val hostView = LocalView.current
    var digestBounds by remember { mutableStateOf<Rect?>(null) }

    NoopCard(modifier = modifier) {
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.space12)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Overline(
                    stringResource(R.string.trends_week_in_review),
                    modifier = Modifier.weight(1f).semantics { heading() },
                )
                if (!digest.isEmpty) {
                    IconButton(onClick = {
                        val bmp = digestBounds?.let { RecapShare.captureCropped(hostView, it) }
                        if (bmp != null) scope.launch { RecapShare.share(context, bmp, anchorDay) }
                    }) {
                        Icon(
                            Icons.Filled.IosShare,
                            contentDescription = stringResource(R.string.trends_share_recap),
                            tint = Palette.accent,
                        )
                    }
                }
            }
            WeekNavBar(
                weekOffset = weekOffset,
                minWeekOffset = minWeekOffset,
                onStep = { delta -> weekOffset = (weekOffset + delta).coerceIn(minWeekOffset, 0) },
            )
            if (digest.isEmpty) {
                DataPendingNote(
                    title = stringResource(R.string.trends_no_readings_this_week),
                    body = stringResource(R.string.trends_no_readings_body),
                )
            } else {
                Box(modifier = Modifier.onGloballyPositioned { digestBounds = it.boundsInRoot() }) {
                    WeeklyDigestContent(digest = digest, compact = true)
                }
            }
        }
    }
}

/**
 * Prev/next week stepper. Back is clamped at the earliest week we hold; forward at this week (no future
 * weeks). Flat accent chevrons, mirroring the iOS FullDayChart day stepper (#597).
 */
@Composable
private fun WeekNavBar(weekOffset: Int, minWeekOffset: Int, onStep: (Int) -> Unit) {
    val atOldest = weekOffset <= minWeekOffset
    val atNewest = weekOffset >= 0
    val label = when {
        weekOffset == 0 -> stringResource(R.string.trends_this_week)
        weekOffset == -1 -> stringResource(R.string.trends_last_week)
        else -> pluralStringResource(R.plurals.trends_weeks_ago, -weekOffset, -weekOffset)
    }
    // liquidPress on the two week-step chevrons: each settles inward on press, wired to the SAME
    // interactionSource the IconButton uses for its own ripple.
    val prevInteraction = remember { MutableInteractionSource() }
    val nextInteraction = remember { MutableInteractionSource() }
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton(
            onClick = { onStep(-1) },
            enabled = !atOldest,
            interactionSource = prevInteraction,
            modifier = Modifier.liquidPress(prevInteraction),
        ) {
            Icon(
                Icons.Filled.ChevronLeft,
                contentDescription = stringResource(R.string.trends_previous_week),
                tint = if (atOldest) Palette.textTertiary else Palette.accent,
            )
        }
        Spacer(Modifier.weight(1f))
        Text(label, style = NoopType.headline, color = Palette.textPrimary)
        Spacer(Modifier.weight(1f))
        IconButton(
            onClick = { onStep(1) },
            enabled = !atNewest,
            interactionSource = nextInteraction,
            modifier = Modifier.liquidPress(nextInteraction),
        ) {
            Icon(
                Icons.Filled.ChevronRight,
                contentDescription = stringResource(R.string.trends_next_week),
                tint = if (atNewest) Palette.textTertiary else Palette.accent,
            )
        }
    }
}
