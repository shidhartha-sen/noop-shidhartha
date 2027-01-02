package com.noop.ui

import android.content.Context
import android.text.format.DateFormat
import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.automirrored.filled.DirectionsRun
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.automirrored.filled.EventNote
import androidx.compose.material.icons.automirrored.filled.ListAlt
import androidx.compose.material.icons.automirrored.filled.TrendingUp
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.FitnessCenter
import androidx.compose.material.icons.filled.Layers
import androidx.compose.material.icons.filled.MonitorHeart
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.PushPin
import androidx.compose.material.icons.filled.RemoveCircle
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.TrackChanges
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material.icons.outlined.PushPin
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.noop.R
import com.noop.analytics.FitnessDayStrip
import com.noop.analytics.FitnessOverview
import com.noop.analytics.TrainingLoadEngine
import com.noop.data.DailyMetric
import com.noop.data.LiftMuscle
import com.noop.data.WhoopRepository
import com.noop.data.WorkoutRow
import com.noop.lift.LiftLogModel
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.time.temporal.WeekFields
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * The Fitness tab, the twin of iOS `FitnessView`: the last 30 days on one page. A two-month activity
 * calendar, active time, strain against its target, cardio, strength and the saved workout templates.
 *
 * A view over data other screens already own. Each card opens the screen that holds its detail, and the
 * "+" opens the surfaces that already start or log a workout, so this tab adds no second way to record
 * anything. Every figure comes from [FitnessOverview], byte-identical to the Swift twin, and a card with
 * nothing to show says what it is waiting for.
 */
@Composable
fun FitnessScreen(
    vm: AppViewModel,
    onOpenHistory: () -> Unit,
    onOpenCoupled: () -> Unit,
    onOpenSettings: () -> Unit,
) {
    val rows by vm.workouts.collectAsState()
    val days by vm.recentDays.collectAsStateWithLifecycle()
    var showStart by remember { mutableStateOf(false) }
    var showManual by remember { mutableStateOf(false) }
    var showLoad by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) { vm.loadWorkouts() }

    val today = LocalDate.now().toString()
    val recent = remember(rows, today) {
        rows.filter { (FitnessDayStrip.distance(dayKeyOf(it.startTs), today) ?: -1) in 0 until FitnessOverview.WINDOW_DAYS }
            .sortedBy { it.startTs }
    }
    val cardio by produceState(FitnessCardio(), recent) { value = loadCardio(vm, recent) }
    val log by produceState<WhoopRepository.StrengthLog?>(null, today, rows, vm.lift.revision) {
        val end = System.currentTimeMillis() / 1000
        val from = LocalDate.parse(today).minusDays(FitnessOverview.WINDOW_DAYS - 1L)
            .atStartOfDay(ZoneId.systemDefault()).toEpochSecond()
        value = vm.strengthLog(from, end)
    }

    FitnessPage(
        data = remember(rows, days, cardio, log, today) { FitnessData.build(today, rows, days, cardio, log) },
        onStart = { showStart = true },
        onLift = vm.lift::open,
        onLog = { showManual = true },
        onOpenHistory = onOpenHistory,
        onOpenCoupled = onOpenCoupled,
        onOpenLoad = { showLoad = true },
        onOpenSettings = onOpenSettings,
    )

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
    if (showLoad) FitnessSheet(onDismiss = { showLoad = false }) { TrainingLoadCard(days = days) }
}

// MARK: - Data

/** What has to be read from raw heart rate: minutes per zone, and one-minute recovery per hard workout. */
internal data class FitnessCardio(val zoneMinutes: List<Double> = emptyList(), val recovery: List<Int> = emptyList())

/** Zone minutes come from the row when its source supplied them, else from the strap's own samples. */
private suspend fun loadCardio(vm: AppViewModel, rows: List<WorkoutRow>): FitnessCardio {
    val zones = DoubleArray(5)
    val recovery = ArrayList<Int>()
    for (row in rows) {
        val minutes = (row.durationS ?: (row.endTs - row.startTs).toDouble()) / 60.0
        val split = parseZonePercents(row.zonesJSON)?.map { it / 100.0 * minutes }
            ?: vm.workoutZoneMinutes(row.startTs, row.endTs, row.source, row.deviceId)
        split?.take(5)?.forEachIndexed { i, m -> zones[i] += m }
        vm.workoutHeartRateRecovery(row.startTs, row.endTs, row.source, row.deviceId)?.after1Minute?.let { recovery += it }
    }
    return FitnessCardio(zones.toList(), recovery)
}

internal data class FitnessTemplate(val id: String, val name: String, val summary: FitnessOverview.TemplateSummary)

/** Everything the page draws, worked out once per change of its inputs. */
internal data class FitnessData(
    val today: String,
    val counts: Map<String, Int>,
    val activity: FitnessOverview.ActivitySummary?,
    val strain: FitnessOverview.StrainPerformance?,
    val load: TrainingLoadEngine.Result,
    val focus: List<FitnessOverview.FocusShare>,
    val recovery: List<Int>,
    val regions: List<FitnessOverview.RegionStat>,
    val progression: List<FitnessOverview.Progression>,
    val templates: List<FitnessTemplate>,
) {
    companion object {
        fun build(
            today: String,
            rows: List<WorkoutRow>,
            days: List<DailyMetric>,
            cardio: FitnessCardio,
            log: WhoopRepository.StrengthLog?,
        ): FitnessData {
            val activities = rows.map {
                FitnessDayStrip.Activity(
                    dayKeyOf(it.startTs), (it.durationS ?: (it.endTs - it.startTs).toDouble()).roundToInt(), it.strain, it.energyKcal,
                )
            }
            val strainDays = days.mapNotNull { d ->
                val band = optimalStrainRange(d.recovery) ?: return@mapNotNull null
                val strain = d.strain ?: return@mapNotNull null
                FitnessOverview.StrainDay(
                    d.day, UnitFormatter.effortValue(strain, EffortScale.WHOOP), band.low.toDouble(), band.high.toDouble(),
                )
            }
            val starts = log?.sessions.orEmpty().associate { it.id to it.startTs }
            val sets = log?.sets.orEmpty().mapNotNull { s ->
                FitnessOverview.StrengthSet(
                    sessionId = s.sessionId,
                    sessionTs = starts[s.sessionId] ?: return@mapNotNull null,
                    exercise = s.exercise,
                    isWarmup = s.isWarmup,
                    weightKg = s.weightKg,
                    reps = s.reps,
                    primary = LiftMuscle.decodeList(s.primaryMuscle).firstOrNull(),
                    secondary = LiftMuscle.decodeList(s.secondaryMuscles),
                )
            }
            val items = log?.items.orEmpty().groupBy { it.programId }
            return FitnessData(
                today = today,
                counts = activities.groupingBy { it.dayKey }.eachCount(),
                activity = FitnessOverview.activitySummary(activities, today),
                strain = FitnessOverview.strainPerformance(strainDays, today),
                load = TrainingLoadEngine.evaluate(days.map { TrainingLoadEngine.DailyLoad(it.day, it.strain) }),
                focus = FitnessOverview.cardioFocus(cardio.zoneMinutes),
                recovery = cardio.recovery,
                regions = FitnessOverview.regionStats(sets),
                progression = FitnessOverview.progression(sets),
                templates = log?.programs.orEmpty().map { p ->
                    FitnessTemplate(
                        p.id, p.name,
                        FitnessOverview.templateSummary(
                            items[p.id].orEmpty().map { FitnessOverview.TemplateItem(it.targetSets, it.targetRepsLow, it.targetWeightKg) },
                        ),
                    )
                },
            )
        }
    }
}

/** The plain local calendar date of a workout's start, the key every banked `day` uses. */
private fun dayKeyOf(ts: Long): String =
    LocalDate.ofInstant(Instant.ofEpochSecond(ts), ZoneId.systemDefault()).toString()

// MARK: - Page

/** The parts of the page "Edit Fitness" can hide. [key] is the stored token, shared with iOS. */
internal enum class FitnessSection(val key: String, @StringRes val title: Int) {
    CARDIO("cardio", R.string.fitness_cardio),
    STRENGTH("strength", R.string.fitness_strength),
    TEMPLATES("templates", R.string.fitness_templates),
}

@Composable
internal fun FitnessPage(
    data: FitnessData,
    onStart: () -> Unit,
    onLift: (LiftLogModel.Screen) -> Unit,
    onLog: () -> Unit,
    onOpenHistory: () -> Unit,
    onOpenCoupled: () -> Unit,
    onOpenLoad: () -> Unit,
    onOpenSettings: () -> Unit,
) {
    val ctx = LocalContext.current
    var hidden by remember { mutableStateOf(FitnessPrefs.list(ctx, FitnessPrefs.HIDDEN_SECTIONS)) }
    var pins by remember { mutableStateOf(FitnessPrefs.list(ctx, FitnessPrefs.TEMPLATE_PINS)) }
    var editing by remember { mutableStateOf(false) }
    var editingPins by remember { mutableStateOf(false) }

    ScreenScaffold(
        title = uiString(R.string.nav_fitness),
        subtitle = uiString(R.string.fitness_last_30_days),
        horizontalPadding = FitnessStyle.pagePadding,
        topBackground = { PageBackground() },
        fullBleedBackground = true,
        trailing = { AddButton(onStart, onLift, onLog, onOpenHistory, onOpenSettings) },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(FitnessStyle.cardGap)) {
            CalendarCard(data, onOpenHistory)
            ActivityCard(data.activity, onOpenHistory)
            StrainCard(data.strain, onOpenCoupled)
            if (FitnessSection.CARDIO.key !in hidden) {
                SectionTitle(uiString(R.string.fitness_cardio))
                CardioLoadCard(data.load, onOpenLoad)
                Row(
                    horizontalArrangement = Arrangement.spacedBy(FitnessStyle.cardGap),
                    modifier = Modifier.height(IntrinsicSize.Max),
                ) {
                    FocusCard(data.focus, onOpenHistory, Modifier.weight(1f).fillMaxHeight())
                    RecoveryCard(data.recovery, onOpenHistory, Modifier.weight(1f).fillMaxHeight())
                }
            }
            if (FitnessSection.STRENGTH.key !in hidden) {
                SectionTitle(uiString(R.string.fitness_strength))
                WheelCard(data.regions)
                ProgressionCard(data.progression)
            }
            if (FitnessSection.TEMPLATES.key !in hidden) {
                SectionTitle(uiString(R.string.fitness_templates)) {
                    FitnessControl(Icons.Filled.MoreHoriz, uiString(R.string.fitness_edit_pins), outlined = false) { editingPins = true }
                    FitnessControl(Icons.Filled.Add, uiString(R.string.lift_add_workout), outlined = false) { onLift(LiftLogModel.Screen.Edit(null)) }
                }
                TemplateGrid(data.templates, pins, onLift) { onLift(LiftLogModel.Screen.Templates) }
            }
            HorizontalDivider(color = FitnessStyle.divider, modifier = Modifier.padding(vertical = Metrics.space24))
            EditButton(uiString(R.string.fitness_edit)) { editing = true }
        }
    }

    if (editing) {
        FitnessSheet(title = uiString(R.string.fitness_edit), onDismiss = { editing = false }) {
            Text(uiString(R.string.fitness_edit_hint), style = NoopType.subhead, color = FitnessStyle.textSecondary)
            FitnessSection.entries.forEach { section ->
                val name = uiString(section.title)
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.heightIn(min = Metrics.rowMinHeight)) {
                    Text(name, style = NoopType.headline, color = FitnessStyle.textPrimary, modifier = Modifier.weight(1f))
                    HapticSwitch(
                        checked = section.key !in hidden,
                        onCheckedChange = { on ->
                            hidden = if (on) hidden - section.key else hidden + section.key
                            FitnessPrefs.setList(ctx, FitnessPrefs.HIDDEN_SECTIONS, hidden)
                        },
                        modifier = Modifier.semantics { contentDescription = name },
                    )
                }
            }
        }
    }
    if (editingPins) {
        PinsSheet(data.templates, pins, onDismiss = { editingPins = false }) {
            pins = it
            FitnessPrefs.setList(ctx, FitnessPrefs.TEMPLATE_PINS, it)
            editingPins = false
        }
    }
}

/** The page colour, drawn up behind the status bar too: the scaffold's own canvas is a shade darker. */
@Composable
private fun PageBackground() {
    val color = FitnessStyle.page
    val bar = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    Box(
        Modifier.fillMaxSize().drawBehind {
            val up = bar.toPx()
            drawRect(color, topLeft = Offset(0f, -up), size = Size(size.width, size.height + up))
        },
    )
}

@Composable
private fun AddButton(onStart: () -> Unit, onLift: (LiftLogModel.Screen) -> Unit, onLog: () -> Unit, onOpenHistory: () -> Unit, onOpenSettings: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Box(Modifier.padding(top = Metrics.space14)) {
        FitnessControl(Icons.Filled.Add, uiString(R.string.fitness_add), outlined = true) { menu = true }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            MenuRow(Icons.Filled.FitnessCenter, uiString(R.string.fitness_start_workout)) { menu = false; onStart() }
            MenuRow(Icons.AutoMirrored.Filled.ListAlt, uiString(R.string.fitness_templates)) { menu = false; onLift(LiftLogModel.Screen.Templates) }
            MenuRow(Icons.AutoMirrored.Filled.DirectionsWalk, uiString(R.string.fitness_log_activity)) { menu = false; onLog() }
            HorizontalDivider(color = FitnessStyle.divider)
            MenuRow(Icons.AutoMirrored.Filled.EventNote, uiString(R.string.fitness_history)) { menu = false; onOpenHistory() }
            MenuRow(Icons.Filled.Settings, uiString(R.string.fitness_settings)) { menu = false; onOpenSettings() }
        }
    }
}

@Composable
private fun MenuRow(icon: ImageVector, label: String, onClick: () -> Unit) {
    DropdownMenuItem(
        text = { Text(label, style = NoopType.body, color = FitnessStyle.textPrimary) },
        leadingIcon = { Icon(icon, contentDescription = null, tint = FitnessStyle.textPrimary) },
        onClick = onClick,
    )
}

@Composable
private fun SectionTitle(title: String, trailing: @Composable () -> Unit = {}) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space8),
        modifier = Modifier.fillMaxWidth().padding(top = FitnessStyle.sectionGap - FitnessStyle.cardGap, bottom = Metrics.space4),
    ) {
        Text(title, style = NoopType.headline, color = FitnessStyle.textPrimary, modifier = Modifier.weight(1f).semantics { heading() })
        trailing()
    }
}

@Composable
private fun Big(text: String, color: Color = FitnessStyle.textPrimary) {
    Text(text, style = NoopType.number(24f), color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
}

@Composable
private fun Status(text: String, color: Color) {
    Text(text, style = NoopType.subhead.copy(fontWeight = FontWeight.Medium), color = color, maxLines = 2)
}

/** What a card says in place of its figure: what it still needs. */
@Composable
private fun Waiting(text: String, modifier: Modifier = Modifier) {
    Text(text, style = NoopType.footnote, color = FitnessStyle.textTertiary, modifier = modifier)
}

// MARK: - Calendar

@Composable
private fun CalendarCard(data: FitnessData, onClick: () -> Unit) {
    val locale = Locale.getDefault()
    val first = WeekFields.of(locale).firstDayOfWeek
    val weekdays = (0L..6L).map { first.plus(it).getDisplayName(TextStyle.NARROW, locale) }
    val months = remember(data.today, data.counts, first) {
        FitnessOverview.months(data.today, data.counts, firstWeekday = if (first == DayOfWeek.SUNDAY) 0 else first.value)
    }
    val titles = months.map { formatDay(LocalDate.of(it.year, it.month, 1), "MMMyyyy") }
    val spoken = months.zip(titles).joinToString(". ") { (m, title) ->
        val active = m.cells.count { (data.counts[it.key] ?: 0) > 0 }
        "$title: " + uiPlural(R.plurals.fitness_active_days, active, active)
    }
    FitnessCard(onClick = onClick, modifier = Modifier.semantics(mergeDescendants = true) { contentDescription = spoken }) {
        Column(Modifier.clearAndSetSemantics {}) {
            Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space14)) {
                months.zip(titles).forEach { (month, title) -> FitnessMonth(month, title, weekdays, Modifier.weight(1f)) }
            }
            Spacer(Modifier.height(Metrics.space10))
            Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space12)) {
                FitnessLegend(FitnessStyle.one, uiString(R.string.fitness_legend_one))
                FitnessLegend(FitnessStyle.two, uiString(R.string.fitness_legend_two))
                FitnessLegend(FitnessStyle.many, uiString(R.string.fitness_legend_many))
            }
        }
    }
}

// MARK: - Activity

@Composable
private fun ActivityCard(summary: FitnessOverview.ActivitySummary?, onClick: () -> Unit) {
    FitnessCard(onClick = onClick) {
        FitnessCardTitle(Icons.Filled.BarChart, uiString(R.string.fitness_activity_summary), Icons.AutoMirrored.Filled.ArrowForward)
        if (summary == null) return@FitnessCard
        val start = LocalDate.parse(summary.startKey)
        val end = LocalDate.parse(summary.endKey)
        val range = formatDay(start, if (start.year == end.year) "dMMM" else "dMMMyyyy") + " – " + formatDay(end, "dMMMyyyy")
        Spacer(Modifier.height(Metrics.space8))
        Big(durationLabel(summary.totalS))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                range,
                style = NoopType.subhead,
                color = FitnessStyle.textSecondary,
                maxLines = 1,
                modifier = Modifier.weight(1f),
            )
            summary.changeS?.let { ChangeChip(it) }
        }
        Spacer(Modifier.height(Metrics.space12))
        val peak = maxOf(summary.totalS, summary.previousCumulativeS.lastOrNull() ?: 0)
        val hours = ((peak + 3599) / 3600).coerceAtLeast(1)
        Column(Modifier.clearAndSetSemantics {}) {
            Row {
                ActivityTotalChart(summary, hours * 3600, Modifier.weight(1f).height(104.dp))
                Column(
                    horizontalAlignment = Alignment.End,
                    verticalArrangement = Arrangement.SpaceBetween,
                    modifier = Modifier.width(Metrics.space24).height(104.dp),
                ) {
                    AxisLabel(hours.toString())
                    AxisLabel("0")
                }
            }
            val last = FitnessOverview.WINDOW_DAYS - 1
            Column(Modifier.padding(end = Metrics.space24)) {
                DayTicks(FitnessOverview.WINDOW_DAYS, setOf(0, last / 2, last), Modifier.fillMaxWidth().padding(top = Metrics.space12))
                Row(Modifier.fillMaxWidth().padding(top = Metrics.space4), horizontalArrangement = Arrangement.SpaceBetween) {
                    listOf(start, start.plusDays(last / 2L), end).forEach { AxisLabel(formatDay(it, "dMMM")) }
                }
            }
        }
    }
}

@Composable
private fun AxisLabel(text: String) {
    Text(text, style = NoopType.captionNumber, color = FitnessStyle.textTertiary, maxLines = 1)
}

/** The change from the 30 days before, as a round arrow and a length of time. */
@Composable
private fun ChangeChip(changeS: Int) {
    val spoken = uiString(if (changeS < 0) R.string.fitness_change_less else R.string.fitness_change_more, durationLabel(abs(changeS)))
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space4),
        modifier = Modifier.clearAndSetSemantics { contentDescription = spoken },
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier.size(Metrics.space14).clip(RoundedCornerShape(Metrics.cornerPill)).background(FitnessStyle.textTertiary),
        ) {
            Icon(
                if (changeS < 0) Icons.Filled.ArrowDownward else Icons.Filled.ArrowUpward,
                contentDescription = null, tint = FitnessStyle.card, modifier = Modifier.size(Metrics.space10),
            )
        }
        Text(durationLabel(abs(changeS)), style = NoopType.metricInline, color = FitnessStyle.textPrimary, maxLines = 1)
    }
}

// MARK: - Strain

/** A short card with its figure at the lower left and its chart on the right. */
@Composable
private fun FigureAndChart(
    icon: ImageVector,
    title: String,
    onClick: () -> Unit,
    figure: @Composable ColumnScope.() -> Unit,
    chart: @Composable (Modifier) -> Unit,
) {
    FitnessCard(onClick = onClick) {
        FitnessCardTitle(icon, title, Icons.AutoMirrored.Filled.ArrowForward)
        Row(Modifier.fillMaxWidth().padding(top = Metrics.space6), verticalAlignment = Alignment.Bottom) {
            Column(Modifier.weight(0.46f), content = figure)
            chart(Modifier.weight(0.54f).height(82.dp).clearAndSetSemantics {})
        }
    }
}

@Composable
private fun StrainCard(strain: FitnessOverview.StrainPerformance?, onClick: () -> Unit) {
    val icon = Icons.Filled.TrackChanges
    val title = uiString(R.string.fitness_strain_performance)
    if (strain == null) {
        FitnessCard(onClick = onClick) {
            FitnessCardTitle(icon, title, Icons.AutoMirrored.Filled.ArrowForward)
            Waiting(uiString(R.string.fitness_strain_empty), Modifier.padding(top = Metrics.space12))
        }
        return
    }
    FigureAndChart(icon, title, onClick, figure = {
        val color = againstColor(strain.latest)
        if (strain.latest == FitnessOverview.Against.WITHIN) {
            Big(uiString(R.string.fitness_on_target), color)
        } else {
            Big("${strain.percent}%")
            Status(
                uiString(if (strain.latest == FitnessOverview.Against.ABOVE) R.string.fitness_above_target else R.string.fitness_below_target),
                color,
            )
        }
    }) { StrainBandChart(strain, it) }
}

// MARK: - Cardio

@Composable
private fun CardioLoadCard(load: TrainingLoadEngine.Result, onClick: () -> Unit) {
    val icon = Icons.AutoMirrored.Filled.DirectionsRun
    val title = uiString(R.string.fitness_cardio_load)
    val points = load.points.takeLast(FitnessOverview.WINDOW_DAYS)
    val latest = points.lastOrNull()
    if (!load.isAvailable || latest == null) {
        FitnessCard(onClick = onClick) {
            FitnessCardTitle(icon, title, Icons.AutoMirrored.Filled.ArrowForward)
            Waiting(
                uiString(R.string.fitness_load_empty, TrainingLoadEngine.standard.minimumDays, load.contiguousDays),
                Modifier.padding(top = Metrics.space12),
            )
        }
        return
    }
    FigureAndChart(icon, title, onClick, figure = {
        Big(String.format(Locale.getDefault(), "%.1f", latest.acuteLoad))
        when (FitnessOverview.loadAgainstUsual(latest.acuteLoad, latest.chronicLoad)) {
            FitnessOverview.Against.ABOVE -> Status(uiString(R.string.fitness_load_above), FitnessStyle.pink)
            FitnessOverview.Against.WITHIN -> Status(uiString(R.string.fitness_load_within), FitnessStyle.within)
            FitnessOverview.Against.BELOW -> Status(uiString(R.string.fitness_load_below), FitnessStyle.below)
            null -> {}
        }
    }) {
        TrendLine(
            values = points.map { p -> p.acuteLoad }, usual = points.map { p -> p.chronicLoad },
            start = FitnessStyle.purple, end = FitnessStyle.purple, dot = FitnessStyle.pink, fade = false, modifier = it,
        )
    }
}

@Composable
private fun FocusCard(focus: List<FitnessOverview.FocusShare>, onClick: () -> Unit, modifier: Modifier) {
    FitnessCard(modifier = modifier, onClick = onClick) {
        FitnessCardTitle(Icons.Filled.Layers, uiString(R.string.fitness_cardio_focus), Icons.AutoMirrored.Filled.ArrowForward)
        val top = focus.firstOrNull()
        if (top == null) {
            Waiting(uiString(R.string.fitness_focus_empty), Modifier.padding(top = Metrics.space8))
        } else {
            Spacer(Modifier.height(Metrics.space4))
            Big(
                uiString(
                    when (top.focus) {
                        FitnessOverview.Focus.LOW_AEROBIC -> R.string.fitness_focus_low
                        FitnessOverview.Focus.HIGH_AEROBIC -> R.string.fitness_focus_high
                        FitnessOverview.Focus.ANAEROBIC -> R.string.fitness_focus_anaerobic
                    },
                ),
            )
            Status("${top.percent}%", FitnessStyle.teal)
        }
        Spacer(Modifier.weight(1f).heightIn(min = Metrics.space16))
        Box(Modifier.clearAndSetSemantics {}) { FocusBars(if (focus.isEmpty()) listOf(0.0, 0.0, 0.0) else focus.map { it.share }) }
    }
}

@Composable
private fun RecoveryCard(beats: List<Int>, onClick: () -> Unit, modifier: Modifier) {
    FitnessCard(modifier = modifier, onClick = onClick, padding = 0.dp) {
        Column(Modifier.padding(start = FitnessStyle.cardPadding, end = FitnessStyle.cardPadding, top = FitnessStyle.cardPadding)) {
            FitnessCardTitle(Icons.Filled.MonitorHeart, uiString(R.string.fitness_hrr), Icons.AutoMirrored.Filled.ArrowForward)
            val latest = beats.lastOrNull()
            if (latest == null) {
                Waiting(uiString(R.string.fitness_hrr_empty), Modifier.padding(top = Metrics.space8, bottom = Metrics.space14))
            } else {
                Spacer(Modifier.height(Metrics.space4))
                Big("$latest bpm")
                val standing = when (FitnessOverview.recoveryAgainstUsual(beats)) {
                    FitnessOverview.Against.ABOVE -> R.string.fitness_hrr_above
                    FitnessOverview.Against.WITHIN -> R.string.fitness_hrr_within
                    FitnessOverview.Against.BELOW -> R.string.fitness_hrr_below
                    null -> R.string.fitness_hrr_first
                }
                Status(uiString(standing), FitnessStyle.purple)
            }
        }
        if (beats.isNotEmpty()) {
            TrendLine(
                values = beats.map { it.toDouble() }, start = FitnessStyle.purple, end = FitnessStyle.purple, bleed = true,
                modifier = Modifier.fillMaxWidth().height(62.dp).padding(end = Metrics.space14).clearAndSetSemantics {},
            )
        }
    }
}

// MARK: - Strength

private enum class WheelMetric(val icon: ImageVector, @StringRes val title: Int) {
    VOLUME(Icons.Filled.FitnessCenter, R.string.fitness_total_volume),
    FREQUENCY(Icons.AutoMirrored.Filled.EventNote, R.string.fitness_workout_frequency),
    LOAD(Icons.Filled.BarChart, R.string.fitness_muscular_load),
}

@StringRes
private fun regionName(region: FitnessOverview.BodyRegion): Int = when (region) {
    FitnessOverview.BodyRegion.CHEST -> R.string.fitness_region_chest
    FitnessOverview.BodyRegion.BACK -> R.string.fitness_region_back
    FitnessOverview.BodyRegion.LEGS -> R.string.fitness_region_legs
    FitnessOverview.BodyRegion.SHOULDERS -> R.string.fitness_region_shoulders
    FitnessOverview.BodyRegion.CORE -> R.string.fitness_region_core
    FitnessOverview.BodyRegion.ARMS -> R.string.fitness_region_arms
}

@Composable
private fun WheelCard(regions: List<FitnessOverview.RegionStat>) {
    var metric by rememberSaveable { mutableStateOf(WheelMetric.VOLUME) }
    var menu by remember { mutableStateOf(false) }
    val units = UnitPrefs.system(LocalContext.current)
    val values = regions.map {
        when (metric) {
            WheelMetric.VOLUME -> it.volumeKg
            WheelMetric.FREQUENCY -> it.sessions.toDouble()
            WheelMetric.LOAD -> it.sets
        }
    }
    val labels = regions.map {
        val value = when (metric) {
            WheelMetric.VOLUME -> volumeLabel(it.volumeKg, units)
            WheelMetric.FREQUENCY -> uiPlural(R.plurals.fitness_sessions_count, it.sessions, it.sessions)
            WheelMetric.LOAD -> uiPlural(R.plurals.fitness_sets_count, it.sets.roundToInt(), trimmed(it.sets))
        }
        WheelLabel(value, uiString(regionName(it.region)))
    }
    FitnessCard {
        Box {
            Box(Modifier.clickable(role = Role.Button, onClickLabel = uiString(R.string.fitness_choose_metric)) { menu = true }) {
                FitnessCardTitle(metric.icon, uiString(metric.title), Icons.Filled.UnfoldMore)
            }
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                WheelMetric.entries.forEach { option ->
                    DropdownMenuItem(
                        text = { Text(uiString(option.title), style = NoopType.body, color = FitnessStyle.textPrimary) },
                        leadingIcon = { Icon(option.icon, contentDescription = null, tint = FitnessStyle.textPrimary) },
                        trailingIcon = if (option == metric) {
                            { Icon(Icons.Filled.Check, contentDescription = null, tint = FitnessStyle.textPrimary) }
                        } else {
                            null
                        },
                        onClick = { metric = option; menu = false },
                    )
                }
            }
        }
        RegionWheel(FitnessOverview.ringLevels(values), labels)
        if (regions.all { it.sets == 0.0 }) {
            Waiting(uiString(R.string.fitness_strength_empty))
        }
    }
}

@Composable
private fun ProgressionCard(rows: List<FitnessOverview.Progression>) {
    FitnessCard {
        FitnessCardTitle(Icons.AutoMirrored.Filled.TrendingUp, uiString(R.string.fitness_strength_progression), null)
        if (rows.isEmpty()) {
            Waiting(uiString(R.string.fitness_progression_empty), Modifier.padding(top = Metrics.space12))
        }
        rows.forEachIndexed { i, row ->
            if (i > 0) HorizontalDivider(color = FitnessStyle.divider)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth().heightIn(min = Metrics.rowMinHeight).semantics(mergeDescendants = true) {},
            ) {
                Column(Modifier.weight(1f)) {
                    Text(row.exercise, style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(
                        uiPlural(R.plurals.fitness_sessions_count, row.sessions, row.sessions),
                        style = NoopType.footnote, color = FitnessStyle.textSecondary,
                    )
                }
                TrendLine(row.values, FitnessStyle.stepStart, FitnessStyle.stepStart, Modifier.width(100.dp).height(46.dp), dot = FitnessStyle.stepEnd)
            }
        }
    }
}

// MARK: - Templates

@Composable
private fun TemplateGrid(templates: List<FitnessTemplate>, pins: List<String>, onLift: (LiftLogModel.Screen) -> Unit, onSeeAll: () -> Unit) {
    if (templates.isEmpty()) {
        FitnessCard(Modifier.fillMaxWidth(), onClick = { onLift(LiftLogModel.Screen.Edit(null)) }) {
            Text(uiString(R.string.fitness_no_templates), style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary)
            Waiting(uiString(R.string.fitness_no_templates_body), Modifier.padding(top = Metrics.space4))
        }
        return
    }
    val byId = templates.associateBy { it.id }
    val shown = FitnessOverview.visibleTemplates(templates.map { it.id }, pins).mapNotNull { byId[it] }
    val more = templates.size - shown.size
    // A null slot is the "see more" tile, which closes the grid when some templates are left out.
    val slots: List<FitnessTemplate?> = if (more > 0) shown + null else shown
    slots.chunked(2).forEach { pair ->
        Row(horizontalArrangement = Arrangement.spacedBy(FitnessStyle.cardGap), modifier = Modifier.height(IntrinsicSize.Max)) {
            pair.forEach { template ->
                val tile = Modifier.weight(1f).fillMaxHeight()
                if (template != null) TemplateTile(template, tile) { onLift(LiftLogModel.Screen.Ready(template.id)) } else MoreTile(more, tile, onSeeAll)
            }
            if (pair.size == 1) Spacer(Modifier.weight(1f))
        }
    }
}

@Composable
private fun templateLine(summary: FitnessOverview.TemplateSummary): String =
    uiPlural(R.plurals.fitness_exercises_count, summary.exercises, summary.exercises) + ", " +
        uiPlural(R.plurals.fitness_sets_count, summary.sets, summary.sets.toString())

@Composable
private fun TemplateTile(template: FitnessTemplate, modifier: Modifier, onClick: () -> Unit) {
    val units = UnitPrefs.system(LocalContext.current)
    FitnessCard(modifier.heightIn(min = 119.dp).semantics(mergeDescendants = true) {}, onClick = onClick) {
        Text(template.name, style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(templateLine(template.summary), style = NoopType.footnote, color = FitnessStyle.textTertiary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.weight(1f).heightIn(min = Metrics.space12))
        val volume = template.summary.volumeKg
        if (volume == null) {
            Waiting(uiString(R.string.fitness_no_weights))
        } else {
            FlapNumber(displayMass(volume, units).roundToInt().toString(), UnitFormatter.massUnit(units))
        }
    }
}

@Composable
private fun MoreTile(count: Int, modifier: Modifier, onClick: () -> Unit) {
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .heightIn(min = 119.dp)
            .clip(RoundedCornerShape(FitnessStyle.cardRadius))
            .background(FitnessStyle.controlFill)
            .clickable(role = Role.Button, onClick = onClick),
    ) {
        Text(uiString(R.string.fitness_see_more, count), style = NoopType.subhead.copy(fontWeight = FontWeight.Medium), color = FitnessStyle.textSecondary)
    }
}

/** The white bordered button that closes the page. */
@Composable
private fun EditButton(label: String, onClick: () -> Unit) {
    val shape = RoundedCornerShape(Metrics.space10)
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 47.dp)
            .clip(shape)
            .background(FitnessStyle.card)
            .border(Metrics.divider, FitnessStyle.border, shape)
            .clickable(role = Role.Button, onClick = onClick),
    ) {
        Text(label, style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary)
    }
}

// MARK: - Sheets

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun FitnessSheet(title: String? = null, onDismiss: () -> Unit, color: Color = FitnessStyle.page, content: @Composable ColumnScope.() -> Unit) {
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = color,
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(Metrics.space8),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = FitnessStyle.pagePadding)
                .padding(bottom = Metrics.sectionGap),
        ) {
            title?.let {
                Text(
                    it, style = NoopType.headline, color = FitnessStyle.textPrimary, textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(bottom = Metrics.space8).semantics { heading() },
                )
            }
            content()
        }
    }
}

/** Which templates the page shows. Nothing changes until Save. */
@Composable
private fun PinsSheet(templates: List<FitnessTemplate>, pins: List<String>, onDismiss: () -> Unit, onSave: (List<String>) -> Unit) {
    val known = templates.associateBy { it.id }
    var draft by remember { mutableStateOf(pins.filter { it in known }) }
    FitnessSheet(title = uiString(R.string.fitness_edit_pins), onDismiss = onDismiss) {
        if (draft.isEmpty()) {
            Column(Modifier.fillMaxWidth().padding(vertical = Metrics.space24), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(uiString(R.string.fitness_no_pins), style = NoopType.headline, color = FitnessStyle.textPrimary)
                Text(uiString(R.string.fitness_no_pins_body), style = NoopType.subhead, color = FitnessStyle.textSecondary, textAlign = TextAlign.Center)
            }
        } else {
            draft.mapNotNull { known[it] }.forEach { t ->
                PinRow(t, Icons.Filled.RemoveCircle, uiString(R.string.fitness_unpin, t.name)) { draft = draft - t.id }
            }
        }
        val rest = templates.filter { it.id !in draft }
        if (rest.isNotEmpty()) {
            HorizontalDivider(color = FitnessStyle.divider, modifier = Modifier.padding(vertical = Metrics.space8))
            rest.forEach { t ->
                PinRow(t, Icons.Outlined.PushPin, uiString(R.string.fitness_pin, t.name)) { draft = draft + t.id }
            }
        }
        Spacer(Modifier.height(Metrics.space8))
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 50.dp)
                .clip(RoundedCornerShape(Metrics.cornerPill))
                .background(FitnessStyle.textPrimary)
                .clickable(role = Role.Button) { onSave(draft) },
        ) {
            Text(uiString(R.string.fitness_save), style = NoopType.headline, color = FitnessStyle.card)
        }
    }
}

@Composable
private fun PinRow(template: FitnessTemplate, icon: ImageVector, label: String, onClick: () -> Unit) {
    FitnessCard(onClick = onClick, modifier = Modifier.semantics(mergeDescendants = true) { contentDescription = label }) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.clearAndSetSemantics {}) {
            Column(Modifier.weight(1f)) {
                Text(template.name, style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(templateLine(template.summary), style = NoopType.footnote, color = FitnessStyle.textTertiary)
            }
            Icon(icon, contentDescription = null, tint = FitnessStyle.textSecondary, modifier = Modifier.size(Metrics.space24))
        }
    }
}

// MARK: - Helpers

internal fun formatDay(date: LocalDate, skeleton: String): String {
    val locale = Locale.getDefault()
    return date.format(DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(locale, skeleton), locale))
}

@Composable
private fun durationLabel(seconds: Int): String {
    val minutes = (seconds / 60.0).roundToInt()
    return if (minutes >= 60) {
        uiString(R.string.fitness_duration_hm, minutes / 60, minutes % 60)
    } else {
        uiString(R.string.fitness_duration_m, minutes)
    }
}

private fun displayMass(kg: Double, system: UnitSystem): Double =
    if (system == UnitSystem.IMPERIAL) UnitFormatter.kgToPounds(kg) else kg

/** "690 kg", "2.01K kg": whole units up to a thousand, then thousands to two decimals. */
private fun volumeLabel(kg: Double, system: UnitSystem): String {
    val v = displayMass(kg, system)
    val unit = UnitFormatter.massUnit(system)
    return if (v >= 1000) "${String.format(Locale.getDefault(), "%.2f", v / 1000)}K $unit" else "${v.roundToInt()} $unit"
}

/** 4.0 as "4", 2.5 as "2.5". */
private fun trimmed(v: Double): String =
    if (v == Math.rint(v)) v.toInt().toString() else String.format(Locale.getDefault(), "%.1f", v)

/** The tab's own choices, per device, beside the other `noop.` keys. Comma-joined tokens, as on iOS. */
internal object FitnessPrefs {
    const val HIDDEN_SECTIONS = "noop.fitness.hiddenSections"
    const val TEMPLATE_PINS = "noop.fitness.templatePins"

    fun list(ctx: Context, key: String): List<String> =
        NoopPrefs.of(ctx).getString(key, "").orEmpty().split(",").filter { it.isNotEmpty() }

    fun setList(ctx: Context, key: String, value: List<String>) {
        NoopPrefs.of(ctx).edit().putString(key, value.joinToString(",")).apply()
    }
}
