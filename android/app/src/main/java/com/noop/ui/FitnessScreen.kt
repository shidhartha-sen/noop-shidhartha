package com.noop.ui

import android.text.format.DateFormat
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.DirectionsRun
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.automirrored.filled.EventNote
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.FitnessCenter
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.noop.R
import com.noop.analytics.FitnessDayStrip
import com.noop.data.WorkoutRow
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * The Fitness tab, the twin of iOS `FitnessView`: one day at a time. A strip of day pills picks the
 * day, the day's sessions (or a rest day) sit under its date, then the routines and the day's metrics.
 *
 * A view over data the Workouts screen already owns ([AppViewModel.workouts], [AppViewModel.recentDays]);
 * each action opens the surface that already does that job (the start-workout picker, the manual
 * workout dialog, the workout detail sheet). The strip and the day summary come from
 * [FitnessDayStrip], byte-identical to the Swift twin.
 *
 * Routines: Android has the lift-log SCHEMA but no program editor or session runner yet (see
 * `LiftEntities.kt`), so there are no strength routines to list and no way to make one here. The
 * section shows its empty state, and "Create cardio" starts a cardio workout as on iOS.
 */
@Composable
fun FitnessScreen(
    vm: AppViewModel,
    onOpenCoach: () -> Unit,
    onOpenHistory: () -> Unit,
    onOpenSettings: () -> Unit,
) {
    val ctx = LocalContext.current
    val rows by vm.workouts.collectAsState()
    val days by vm.recentDays.collectAsStateWithLifecycle()
    val coachEnabled = BottomBarStyleStore.coachEnabled

    val today = LocalDate.now().toString()
    var selectedDay by rememberSaveable { mutableStateOf(today) }
    var planDismissed by remember { mutableStateOf(FitnessPrefs.planCardDismissed(ctx)) }
    var showStart by remember { mutableStateOf(false) }
    var showManual by remember { mutableStateOf(false) }
    var detail by remember { mutableStateOf<WorkoutRow?>(null) }

    LaunchedEffect(Unit) { vm.loadWorkouts() }

    val activities = remember(rows) {
        rows.map {
            FitnessDayStrip.Activity(
                dayKey = dayKeyOf(it.startTs),
                durationS = (it.durationS ?: 0.0).roundToInt(),
                strain = it.strain,
                energyKcal = it.energyKcal,
            )
        }
    }
    val activeDays = remember(activities) { activities.map { it.dayKey }.toSet() }
    val dayRows = rows.filter { dayKeyOf(it.startTs) == selectedDay }.sortedBy { it.startTs }
    val summary = FitnessDayStrip.summarize(activities, selectedDay)
    val dayEffort = days.firstOrNull { it.day == selectedDay }?.strain

    ScreenScaffold(
        title = uiString(R.string.nav_fitness),
        subtitle = uiString(R.string.fitness_subtitle),
        trailing = {
            FitnessHeaderButtons(onOpenHistory = onOpenHistory, onStart = { showStart = true }, onOpenSettings = onOpenSettings)
        },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.sectionGap)) {
            WeekStrip(
                selectedDay = selectedDay,
                today = today,
                activeDays = activeDays,
                onSelect = { selectedDay = it },
            )
            if (coachEnabled && !planDismissed) {
                TrainingPlanBanner(
                    onStart = {
                        CoachHandoff.pendingPrompt = uiString(R.string.fitness_plan_prompt)
                        onOpenCoach()
                    },
                    onDismiss = {
                        planDismissed = true
                        FitnessPrefs.setPlanCardDismissed(ctx, true)
                    },
                )
            }
            DaySection(
                selectedDay = selectedDay,
                today = today,
                rows = dayRows,
                onStart = { showStart = true },
                onLog = { showManual = true },
                onOpen = { detail = it },
            )
            RoutinesSection(onCreateCardio = { showStart = true })
            MetricsSection(summary = summary, dayEffort = dayEffort, days = days)
            if (coachEnabled) AskCoachBar(onOpenCoach)
        }
    }

    if (showStart) StartWorkoutSheet(vm = vm, onDismiss = { showStart = false })
    if (showManual) {
        ManualWorkoutDialog(
            editing = null,
            onDismiss = { showManual = false },
            onSave = { row, replacing ->
                vm.saveManualWorkout(row, replacing)
                showManual = false
            },
        )
    }
    detail?.let { row -> WorkoutDetailSheet(vm = vm, row = row, onDismiss = { detail = null }) }
}

/** The plain local calendar date of a workout's start, the key every banked `day` uses. */
private fun dayKeyOf(ts: Long): String =
    LocalDate.ofInstant(Instant.ofEpochSecond(ts), ZoneId.systemDefault()).toString()

// MARK: - Header

/** The title's trailing actions, workout history and the overflow menu, as Journal's header discs. */
@Composable
private fun FitnessHeaderButtons(onOpenHistory: () -> Unit, onStart: () -> Unit, onOpenSettings: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space8), verticalAlignment = Alignment.CenterVertically) {
        HeaderDiscButton(Icons.AutoMirrored.Filled.EventNote, uiString(R.string.fitness_history), onClick = onOpenHistory)
        Box {
            HeaderDiscButton(Icons.Filled.MoreHoriz, uiString(R.string.fitness_more)) { menu = true }
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                MenuRow(Icons.Filled.FitnessCenter, uiString(R.string.fitness_start_workout)) { menu = false; onStart() }
                MenuRow(Icons.Filled.Settings, uiString(R.string.fitness_settings)) { menu = false; onOpenSettings() }
            }
        }
    }
}

@Composable
private fun MenuRow(icon: ImageVector, label: String, trailing: ImageVector? = null, onClick: () -> Unit) {
    DropdownMenuItem(
        text = { Text(label, style = NoopType.body, color = Palette.textPrimary) },
        leadingIcon = { Icon(icon, contentDescription = null, tint = Palette.textPrimary) },
        trailingIcon = trailing?.let { { Icon(it, contentDescription = null, tint = Palette.textSecondary) } },
        onClick = onClick,
    )
}

/**
 * The day header's round "+": a solid flat-card disc, as it was before the header buttons took the disc
 * chrome. It sits in the page, not in the title row, so it keeps the in-page look. Twin of the iOS "+".
 */
@Composable
private fun CircleGlyph(icon: ImageVector, description: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(Metrics.iconButton + Metrics.space8)
            .clip(CircleShape)
            .background(Palette.cardFlat)
            .clickable(onClick = onClick)
            .semantics { contentDescription = description },
    ) {
        Icon(icon, contentDescription = null, tint = Palette.textPrimary, modifier = Modifier.size(Metrics.iconSmall))
    }
}

// MARK: - Week strip

@Composable
private fun WeekStrip(selectedDay: String, today: String, activeDays: Set<String>, onSelect: (String) -> Unit) {
    val pills = FitnessDayStrip.days(selectedDay, today, activeDays) ?: return
    val locale = Locale.getDefault()
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.space8)) {
        Row(Modifier.fillMaxWidth()) {
            pills.forEach { day ->
                Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                    if (day.isSelected) {
                        Icon(Icons.Filled.ArrowDropDown, contentDescription = null, tint = Palette.effortColor, modifier = Modifier.size(Metrics.iconSmall))
                    } else {
                        Box(Modifier.width(1.5.dp).height(Metrics.space8).background(Palette.hairlineStrong))
                    }
                }
            }
        }
        Box(Modifier.fillMaxWidth()) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(Metrics.space8),
                modifier = Modifier.fillMaxWidth().pointerInput(selectedDay) {
                    var total = 0f
                    detectHorizontalDragGestures(
                        onDragStart = { total = 0f },
                        onDragEnd = {
                            if (abs(total) > 48f) {
                                FitnessDayStrip.shift(selectedDay, if (total < 0) 7 else -7)?.let(onSelect)
                            }
                        },
                    ) { _, amount -> total += amount }
                },
            ) {
                pills.forEach { day ->
                    val date = LocalDate.parse(day.key)
                    val letter = date.dayOfWeek.getDisplayName(TextStyle.NARROW, locale)
                    val spoken = date.format(DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(locale, "EEEEMMMMd"), locale))
                    val a11y = if (day.isActive) uiString(R.string.fitness_day_active, spoken) else uiString(R.string.fitness_day_rest, spoken)
                    DayPill(day, letter, Modifier.weight(1f).semantics {
                        contentDescription = a11y
                        selected = day.isSelected
                    }) { onSelect(day.key) }
                }
            }
            if (selectedDay != today) {
                val backLabel = uiString(R.string.fitness_back_to_today)
                Box(
                    contentAlignment = Alignment.Center,
                    modifier = Modifier
                        .align(Alignment.CenterStart)
                        .size(Metrics.iconButton + Metrics.space4)
                        .clip(CircleShape)
                        .background(Palette.surfaceRaised)
                        .clickable { onSelect(today) }
                        .semantics { contentDescription = backLabel },
                ) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = null, tint = Palette.textPrimary, modifier = Modifier.size(Metrics.iconSmall))
                }
            }
        }
    }
}

@Composable
private fun DayPill(day: FitnessDayStrip.Day, letter: String, modifier: Modifier, onClick: () -> Unit) {
    val shape = RoundedCornerShape(Metrics.cornerPill)
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Metrics.space4),
        modifier = modifier
            .clip(shape)
            .background(if (day.isSelected) Palette.surfaceRaised else Palette.cardFlat)
            .border(BorderStroke(1.dp, if (day.isSelected) Palette.hairlineStrong else Palette.cardFlat), shape)
            .clickable(onClick = onClick)
            .padding(vertical = Metrics.space8),
    ) {
        Text(letter, style = NoopType.caption, color = Palette.textTertiary)
        Text(
            day.dayOfMonth.toString(),
            style = NoopType.bodyNumber,
            color = if (day.isFuture) Palette.textTertiary else Palette.textPrimary,
        )
        val dashed = Palette.hairlineStrong
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(28.dp)
                .then(
                    if (day.isActive) Modifier.clip(CircleShape).background(Palette.effortColor.copy(alpha = 0.18f))
                    else Modifier.drawBehind {
                        drawCircle(
                            color = dashed,
                            radius = size.minDimension / 2 - 1f,
                            style = Stroke(width = 1.5f, pathEffect = PathEffect.dashPathEffect(floatArrayOf(5f, 5f))),
                        )
                    },
                ),
        ) {
            Icon(
                if (day.isActive) Icons.AutoMirrored.Filled.DirectionsRun else Icons.Filled.Bedtime,
                contentDescription = null,
                tint = if (day.isActive) Palette.effortColor else Palette.textTertiary,
                modifier = Modifier.size(Metrics.iconTiny + Metrics.space2),
            )
        }
    }
}

// MARK: - Training plan (Coach)

/**
 * An inline tip, the twin of the iOS banner: a leading accent icon, a headline title over a subhead
 * message, an accent action under a hairline, and a dismiss cross that the caller persists.
 */
@Composable
private fun TrainingPlanBanner(onStart: () -> Unit, onDismiss: () -> Unit) {
    NoopCard {
        Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(Metrics.space12)) {
            Icon(Icons.Filled.AutoAwesome, contentDescription = null, tint = Palette.accent, modifier = Modifier.size(Metrics.iconSmall + Metrics.space4))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Metrics.space4)) {
                Text(uiString(R.string.fitness_plan_title), style = NoopType.headline, color = Palette.textPrimary)
                Text(uiString(R.string.fitness_plan_body), style = NoopType.subhead, color = Palette.textSecondary)
                HorizontalDivider(color = Palette.hairline, modifier = Modifier.padding(vertical = Metrics.space8))
                Text(
                    uiString(R.string.fitness_plan_cta),
                    style = NoopType.body,
                    color = Palette.accent,
                    modifier = Modifier.clickable(role = Role.Button, onClick = onStart),
                )
            }
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier
                    .size(Metrics.iconButton)
                    .clip(CircleShape)
                    .clickable(onClick = onDismiss)
                    .semantics { contentDescription = uiString(R.string.fitness_dismiss) },
            ) {
                Icon(Icons.Filled.Close, contentDescription = null, tint = Palette.textTertiary, modifier = Modifier.size(Metrics.iconSmall))
            }
        }
    }
}

// MARK: - The selected day

@Composable
private fun DaySection(
    selectedDay: String,
    today: String,
    rows: List<WorkoutRow>,
    onStart: () -> Unit,
    onLog: () -> Unit,
    onOpen: (WorkoutRow) -> Unit,
) {
    val locale = Locale.getDefault()
    val title = LocalDate.parse(selectedDay)
        .format(DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(locale, "EEEMMMMd"), locale))
    var menu by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.gap)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, style = NoopType.headline, color = Palette.textPrimary, modifier = Modifier.weight(1f).semantics { heading() })
            Box {
                CircleGlyph(Icons.Filled.Add, uiString(R.string.fitness_add), onClick = { menu = true })
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    MenuRow(Icons.Filled.FitnessCenter, uiString(R.string.fitness_start_workout)) { menu = false; onStart() }
                    MenuRow(Icons.AutoMirrored.Filled.DirectionsWalk, uiString(R.string.fitness_log_activity)) { menu = false; onLog() }
                    HorizontalDivider(color = Palette.hairline)
                    Text(
                        uiString(R.string.fitness_create_routine),
                        style = NoopType.footnote,
                        color = Palette.textTertiary,
                        modifier = Modifier.padding(horizontal = Metrics.space16, vertical = Metrics.space8),
                    )
                    MenuRow(Icons.AutoMirrored.Filled.DirectionsRun, uiString(R.string.fitness_cardio_routine)) { menu = false; onStart() }
                }
            }
        }
        if (rows.isEmpty()) {
            RestDayCard(future = (FitnessDayStrip.distance(today, selectedDay) ?: 0) > 0)
        } else {
            rows.forEach { row -> WorkoutDayRow(row) { onOpen(row) } }
        }
    }
}

@Composable
private fun RestDayCard(future: Boolean) {
    val stroke = Palette.hairlineStrong
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
        modifier = Modifier
            .fillMaxWidth()
            .drawBehind {
                drawRoundRect(
                    color = stroke,
                    cornerRadius = CornerRadius(Metrics.cardRadius.toPx()),
                    style = Stroke(width = 1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(14f, 10f))),
                )
            }
            .padding(Metrics.cardPadding),
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier.size(44.dp).clip(CircleShape).background(Palette.cardFlat),
        ) {
            Icon(Icons.Filled.Bedtime, contentDescription = null, tint = Palette.textSecondary, modifier = Modifier.size(Metrics.iconSmall))
        }
        Text(
            uiString(if (future) R.string.fitness_nothing_yet else R.string.fitness_rest_day),
            style = NoopType.headline,
            color = Palette.textSecondary,
        )
    }
}

@Composable
private fun WorkoutDayRow(row: WorkoutRow, onClick: () -> Unit) {
    val locale = Locale.getDefault()
    val time = Instant.ofEpochSecond(row.startTs).atZone(ZoneId.systemDefault())
        .format(DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(locale, "jmm"), locale))
    val subtitle = durationLabel(row.durationS)?.let { "$time · $it" } ?: time
    NoopCard(modifier = Modifier.clickable(onClick = onClick)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space12)) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier.size(44.dp).clip(CircleShape).background(Palette.effortColor.copy(alpha = 0.14f)),
            ) {
                Icon(sportIcon(row.sport), contentDescription = null, tint = Palette.effortColor, modifier = Modifier.size(Metrics.iconSmall))
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Metrics.space4)) {
                Text(WorkoutEditing.displaySport(row.sport), style = NoopType.headline, color = Palette.textPrimary)
                Text(subtitle, style = NoopType.subhead, color = Palette.textSecondary)
            }
            row.strain?.let {
                Text(String.format(Locale.US, "%.1f", it), style = NoopType.number(22f), color = Palette.textPrimary)
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = Palette.textTertiary)
        }
    }
}

// MARK: - Routines

@Composable
private fun RoutinesSection(onCreateCardio: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.gap)) {
        Text(uiString(R.string.fitness_routines), style = NoopType.headline, color = Palette.textPrimary, modifier = Modifier.semantics { heading() })
        NoopCard {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(Metrics.space4),
                modifier = Modifier.fillMaxWidth().padding(vertical = Metrics.space12),
            ) {
                Text(uiString(R.string.fitness_no_routines), style = NoopType.headline, color = Palette.textPrimary)
                Text(
                    uiString(R.string.fitness_no_routines_body),
                    style = NoopType.subhead,
                    color = Palette.textSecondary,
                    textAlign = TextAlign.Center,
                )
                Spacer(Modifier.height(Metrics.space8))
                Box {
                    // Material 3's tonal button on the raised surface, the Android twin of the iOS glass capsule.
                    FilledTonalButton(
                        onClick = { menu = true },
                        shape = RoundedCornerShape(Metrics.cornerPill),
                        colors = ButtonDefaults.filledTonalButtonColors(
                            containerColor = Palette.surfaceRaised,
                            contentColor = Palette.textPrimary,
                        ),
                    ) {
                        Text(uiString(R.string.fitness_add_routine), style = NoopType.headline)
                        Spacer(Modifier.width(Metrics.space8))
                        Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(Metrics.iconSmall))
                    }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        MenuRow(Icons.AutoMirrored.Filled.DirectionsRun, uiString(R.string.fitness_create_cardio)) { menu = false; onCreateCardio() }
                    }
                }
            }
        }
    }
}

// MARK: - Day metrics

@Composable
private fun MetricsSection(summary: FitnessDayStrip.Summary, dayEffort: Double?, days: List<com.noop.data.DailyMetric>) {
    if (summary.isEmpty) {
        NoopCard {
            Text(
                uiString(R.string.fitness_metrics_empty),
                style = NoopType.subhead,
                color = Palette.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().padding(vertical = Metrics.space24),
            )
        }
        return
    }
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.gap)) {
        Row(horizontalArrangement = Arrangement.spacedBy(Metrics.gap)) {
            MetricTile(uiString(R.string.fitness_effort), (dayEffort ?: summary.peakStrain)?.let { String.format(Locale.US, "%.1f", it) } ?: "–", null, Modifier.weight(1f))
            MetricTile(uiString(R.string.fitness_active_time), durationLabel(summary.totalDurationS.toDouble()) ?: "–", null, Modifier.weight(1f))
        }
        summary.totalEnergyKcal?.let { kcal ->
            Row(horizontalArrangement = Arrangement.spacedBy(Metrics.gap)) {
                MetricTile(uiString(R.string.fitness_sessions), summary.count.toString(), null, Modifier.weight(1f))
                MetricTile(uiString(R.string.fitness_energy), kcal.roundToInt().toString(), uiString(R.string.fitness_kcal), Modifier.weight(1f))
            }
        }
        TrainingLoadCard(days = days)
    }
}

@Composable
private fun MetricTile(title: String, value: String, unit: String?, modifier: Modifier) {
    NoopCard(modifier = modifier) {
        Column(verticalArrangement = Arrangement.spacedBy(Metrics.space8)) {
            Text(title, style = NoopType.subhead, color = Palette.textSecondary)
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(Metrics.space4)) {
                Text(value, style = NoopType.number(34f), color = Palette.textPrimary, maxLines = 1)
                unit?.let { Text(it, style = NoopType.subhead, color = Palette.textSecondary) }
            }
        }
    }
}

// MARK: - Coach

@Composable
private fun AskCoachBar(onOpenCoach: () -> Unit) {
    val label = uiString(R.string.fitness_ask_coach)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(Metrics.cornerPill))
            .background(Palette.cardFlat)
            .clickable(onClick = onOpenCoach)
            .padding(horizontal = Metrics.space16, vertical = Metrics.space16)
            .semantics { contentDescription = label },
    ) {
        Icon(Icons.Filled.AutoAwesome, contentDescription = null, tint = Palette.textPrimary)
        Text(label, style = NoopType.body, color = Palette.textSecondary)
    }
}

// MARK: - Helpers

@Composable
private fun durationLabel(seconds: Double?): String? {
    val s = seconds ?: return null
    if (s <= 0) return null
    val total = s.roundToInt()
    val h = total / 3600
    val m = (total % 3600) / 60
    return if (h > 0) uiString(R.string.fitness_duration_hm, h, m) else uiString(R.string.fitness_duration_m, m)
}

/** The training-plan card's dismissal, per device, beside the other `noop.` keys. */
internal object FitnessPrefs {
    private const val KEY_PLAN_DISMISSED = "noop.fitness.planCardDismissed"

    fun planCardDismissed(ctx: android.content.Context): Boolean =
        NoopPrefs.of(ctx).getBoolean(KEY_PLAN_DISMISSED, false)

    fun setPlanCardDismissed(ctx: android.content.Context, value: Boolean) {
        NoopPrefs.of(ctx).edit().putBoolean(KEY_PLAN_DISMISSED, value).apply()
    }
}
