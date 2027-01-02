package com.noop.ui

import android.app.Activity
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.noop.R
import com.noop.analytics.Calories
import com.noop.data.WorkoutRow
import com.noop.lift.LiftKnownExercise
import com.noop.lift.LiftLogModel
import com.noop.lift.LiftPast
import com.noop.lift.LiftSessionEngine
import com.noop.lift.LiftSummary
import com.noop.lift.LiftTemplate
import kotlinx.coroutines.launch

/**
 * Every lifting screen, drawn over the whole app: [LiftLogModel] says which are open. Held by the app's shell
 * rather than by a tab, so a running workout stays at hand wherever the user goes, as a small bar when it is
 * put away.
 */
@Composable
fun LiftHost(vm: AppViewModel, barHeight: Dp, onOpenDevices: () -> Unit, onOpenHistory: () -> Unit) {
    val model = vm.lift
    val context = LocalContext.current
    val catalog = remember { ExerciseLibraryStore.from(context).catalog }
    val bpm by vm.bpm.collectAsStateWithLifecycle()
    val live by vm.live.collectAsStateWithLifecycle()
    val name by vm.activeDeviceName.collectAsStateWithLifecycle()
    val strapName = name?.takeIf { live.connected }
    val session = model.session
    val running = session.isActive
    val leaveFor = { go: () -> Unit -> session.isPresented = false; model.closeAll(); go() }

    LaunchedEffect(Unit) { model.loadLastValues() }
    // The strap only streams heart rate while something asks for it.
    DisposableEffect(running) {
        if (running) vm.requestRealtimeHr()
        onDispose { if (running) vm.releaseRealtimeHr() }
    }

    CompositionLocalProvider(LocalExerciseCatalog provides catalog) {
        Box(Modifier.fillMaxSize()) {
            if (running && !session.isPresented && model.screens.isEmpty()) {
                LiftMinimizedBar(session, bpm, Modifier.align(Alignment.BottomCenter).padding(bottom = barHeight + Metrics.space8))
            }
            model.screens.forEachIndexed { depth, screen ->
                // The list is a system sheet, in a window above these. It waits while a page it opened is up.
                if (screen == LiftLogModel.Screen.Templates) {
                    if (depth == model.screens.lastIndex) TemplatesRoute(model)
                    return@forEachIndexed
                }
                key(depth, screen) {
                    Overlay {
                        BackHandler { model.back() }
                        when (screen) {
                            LiftLogModel.Screen.Templates -> {}
                            is LiftLogModel.Screen.Ready -> ReadyRoute(model, screen.templateId, strapName) { leaveFor(onOpenDevices) }
                            is LiftLogModel.Screen.Edit -> EditRoute(model, screen.templateId)
                            is LiftLogModel.Screen.Done -> SummaryRoute(vm, screen.summary) { leaveFor(onOpenHistory) }
                        }
                    }
                }
            }
            if (running && session.isPresented) {
                Overlay { SessionRoute(model, bpm, strapName) { leaveFor(onOpenDevices) } }
            }
        }
    }
}

/** A sheet coming up over the app, which shows dimmed above it. */
@OptIn(androidx.compose.animation.ExperimentalAnimationApi::class)
@Composable
private fun Overlay(content: @Composable () -> Unit) {
    val shown = remember { MutableTransitionState(false).apply { targetState = true } }
    AnimatedVisibility(shown, enter = fadeIn(), exit = fadeOut()) {
        Box(Modifier.fillMaxSize().background(Color(0x66000000)).statusBarsPadding().padding(top = Metrics.space8)) {
            Box(Modifier.animateEnterExit(slideInVertically { it / 3 }, slideOutVertically { it / 3 })) { content() }
        }
    }
}

// MARK: - Templates

@Composable
private fun TemplatesRoute(model: LiftLogModel) {
    val scope = rememberCoroutineScope()
    val templates by produceState(emptyList<LiftTemplate>(), model.revision) { value = model.templates() }
    val copyOf = uiString(R.string.lift_copy_of)
    LiftTemplateList(
        templates, model::back, { model.open(LiftLogModel.Screen.Edit(null)) },
        { model.open(LiftLogModel.Screen.Ready(it.program.id)) }, { model.open(LiftLogModel.Screen.Edit(it.program.id)) },
        { scope.launch { model.duplicate(it, copyOf.format(it.program.name)) } }, { scope.launch { model.delete(it) } },
    )
}

@Composable
private fun ReadyRoute(model: LiftLogModel, id: String, strapName: String?, onOpenDevices: () -> Unit) {
    val scope = rememberCoroutineScope()
    val loaded by produceState<Triple<LiftTemplate, LiftSessionEngine, List<List<LiftTableRow>>>?>(null, id, model.revision) {
        val template = model.template(id) ?: return@produceState model.back()
        val preview = LiftSessionEngine(model.plan(template), 0)
        value = Triple(template, preview, readyRows(preview, model.lastValues(preview.plan, Long.MAX_VALUE)))
    }
    val (template, preview, rows) = loaded ?: return LiftSheet(FitnessStyle.sheetPlain, FitnessStyle.sheetPlain) { }
    LiftReadyScreen(
        template, preview, rows, strapName, model.session.isActive, model::back, { model.open(LiftLogModel.Screen.Edit(id)) },
        { scope.launch { model.start(template) } }, onOpenDevices,
    )
}

@Composable
private fun EditRoute(model: LiftLogModel, id: String?) {
    val scope = rememberCoroutineScope()
    var known by remember { mutableStateOf<List<LiftKnownExercise>>(emptyList()) }
    val loaded by produceState<Pair<LiftTemplate?, Boolean>>(null to (id == null), id) {
        known = model.knownExercises()
        if (id != null) value = model.template(id) to true
    }
    val (stored, ready) = loaded
    if (!ready) return LiftSheet(FitnessStyle.sheetPlain, FitnessStyle.sheetPlain) { }
    val look = rememberExerciseSheets(model)
    LiftEditScreen(
        stored, known, model::back,
        onDelete = stored?.let { { scope.launch { model.delete(it); model.closeAll() } } },
        onRemember = { scope.launch { model.remember(it); known = model.knownExercises() } },
        onForget = { scope.launch { model.forget(it); known = model.knownExercises() } },
        onPrevious = look.previous, onProgression = look.progression,
        onSave = { name, lines ->
            scope.launch {
                val saved = model.save(stored, name, lines)
                model.back()
                // A new template goes straight to its start page, which an edited one came from.
                if (id == null) model.open(LiftLogModel.Screen.Ready(saved))
            }
        },
    )
}

/** Opens the two sheets that look back at one exercise. */
private class ExerciseSheets(val previous: (String) -> Unit, val progression: (String) -> Unit)

@Composable
private fun rememberExerciseSheets(model: LiftLogModel): ExerciseSheets {
    var previous by remember { mutableStateOf<String?>(null) }
    var progression by remember { mutableStateOf<String?>(null) }
    previous?.let { name ->
        val past by produceState<Pair<LiftPast?, Boolean>>(null to false, name) { value = model.lastTime(name) to true }
        LiftPreviousSheet(past.second, past.first) { previous = null }
    }
    progression?.let { name ->
        val history by produceState<List<LiftPast>?>(null, name) { value = model.history(name) }
        LiftProgressionSheet(name, history) { progression = null }
    }
    return remember { ExerciseSheets({ previous = it }, { progression = it }) }
}

// MARK: - The running workout

private enum class SessionSheet { ADD, ORDER, SETTINGS, END }

@Composable
private fun SessionRoute(model: LiftLogModel, bpm: Int?, strapName: String?, onOpenDevices: () -> Unit) {
    val session = model.session
    val scope = rememberCoroutineScope()
    var sheet by remember { mutableStateOf<SessionSheet?>(null) }
    var muscles by remember { mutableStateOf<String?>(null) }
    var counting by remember { mutableStateOf(false) }
    // Set while the effort page is up: whether ending paused the clock, and so whether going back resumes it.
    var rating by remember { mutableStateOf<Boolean?>(null) }
    var saving by remember { mutableStateOf(false) }
    val look = rememberExerciseSheets(model)
    var forgotten by remember { mutableStateOf(0) }
    val known by produceState(emptyList<LiftKnownExercise>(), sheet, forgotten) { value = model.knownExercises() }

    KeepScreenOn()
    val resume = { if (rating == true) session.togglePause(); rating = null }
    BackHandler { if (rating != null) resume() else session.isPresented = false }

    if (rating != null) {
        LiftEffortScreen(saving, resume) { effort ->
            saving = true
            scope.launch {
                val summary = model.finish(effort.toDouble(), counting)
                if (summary != null) model.open(LiftLogModel.Screen.Done(summary))
            }
        }
    } else {
        LiftSessionScreen(
            session, bpm, strapName,
            LiftSessionActions(
                onMinimize = { session.isPresented = false },
                onFinish = { sheet = SessionSheet.END },
                onAddExercise = { sheet = SessionSheet.ADD },
                onReorder = { sheet = SessionSheet.ORDER },
                onProgression = look.progression,
                onPrevious = look.previous,
                onMuscles = { muscles = it },
                onSettings = { sheet = SessionSheet.SETTINGS },
                onOpenDevices = onOpenDevices,
            ),
        )
    }

    when (sheet) {
        SessionSheet.ADD -> LiftExercisePicker(known, { sheet = null }, { scope.launch { model.forget(it); forgotten++ } }) { picked ->
            session.addExercise(picked.name, picked.primary, picked.secondary)
            scope.launch { model.remember(picked); model.loadLastValues() }
            sheet = null
        }
        SessionSheet.ORDER -> LiftReorderSheet(session.engine?.plan.orEmpty().map { it.exercise }, { sheet = null }, session::moveExercise)
        SessionSheet.SETTINGS -> LiftSettingsSheet { sheet = null }
        SessionSheet.END -> LiftEndPopup(session, counting, { counting = it }, { sheet = null }) {
            if (com.noop.lift.LiftSessionController.anyPerformed(session.setsToSave(counting))) {
                // The workout is over once this is pressed, however long the rating takes.
                val stopped = session.engine?.isPaused == false
                if (stopped) session.togglePause()
                rating = stopped
            } else {
                session.discard()
            }
        }
        null -> {}
    }
    muscles?.let { name ->
        val line = session.engine?.plan?.firstOrNull { it.exercise == name }
        LiftMuscleSheet(name, line?.primaryMuscle, line?.secondaryMuscles.orEmpty(), { muscles = null }) { primary, secondary ->
            session.setMuscles(name, primary, secondary)
            scope.launch { model.remember(LiftKnownExercise(name, primary, secondary)) }
        }
    }
}

/** A workout is read between sets with busy hands, so the screen does not turn itself off. */
@Composable
private fun KeepScreenOn() {
    val window = (LocalContext.current as? Activity)?.window ?: return
    DisposableEffect(window) {
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        onDispose { window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
    }
}

@Composable
private fun LiftSettingsSheet(onDismiss: () -> Unit) {
    val context = LocalContext.current
    var buzz by remember { mutableStateOf(HapticPrefs.enabled(context, HapticPrefs.LIFT_REST)) }
    FitnessSheet(title = uiString(R.string.lift_settings), onDismiss = onDismiss) {
        val label = uiString(R.string.lift_buzz)
        FitnessCard(Modifier.fillMaxWidth()) {
            Row(Modifier.heightIn(min = FitnessStyle.controlSize), verticalAlignment = Alignment.CenterVertically) {
                Text(label, style = NoopType.headline, color = FitnessStyle.textPrimary, modifier = Modifier.weight(1f))
                HapticSwitch(buzz, { buzz = it; HapticPrefs.setEnabled(context, HapticPrefs.LIFT_REST, it) }, Modifier.semantics { contentDescription = label })
            }
            Text(uiString(R.string.lift_buzz_body), style = NoopType.subhead, color = FitnessStyle.textSecondary, modifier = Modifier.padding(top = Metrics.space4))
        }
        FitnessCard(Modifier.fillMaxWidth()) {
            Text(uiString(R.string.lift_tap_title), style = NoopType.headline, color = FitnessStyle.textPrimary)
            Text(uiString(R.string.lift_tap_body), style = NoopType.subhead, color = FitnessStyle.textSecondary, modifier = Modifier.padding(top = Metrics.space4))
        }
        LiftPill(uiString(R.string.lift_done), Modifier.fillMaxWidth().padding(top = Metrics.space12), solid = true, onClick = onDismiss)
    }
}

// MARK: - After it

@Composable
private fun SummaryRoute(vm: AppViewModel, summary: LiftSummary, onView: () -> Unit) {
    val model = vm.lift
    val scope = rememberCoroutineScope()
    val workouts by vm.workouts.collectAsStateWithLifecycle()
    val stored = workouts.firstOrNull { it.startTs == summary.session.startTs && it.sport == summary.session.sport }
    val canUpdate by produceState(false, summary, model.revision) { value = model.canUpdateTemplate(summary) }
    LiftSummaryScreen(
        summary, measuredFrom(stored, vm.liftRestingKcalPerSecond()), canUpdate, celebrate = true, onDone = model::closeAll,
        onDelete = { scope.launch { model.delete(summary); model.closeAll() } },
        onUpdate = { scope.launch { model.updateTemplate(summary) } }, onView = onView,
    )
}

/** Strain and energy as the app worked them out from heart rate. Active energy is the total less what resting would have used. */
internal fun measuredFrom(row: WorkoutRow?, restingKcalPerSecond: Double): LiftMeasured {
    val total = row?.energyKcal
    val resting = restingKcalPerSecond * (row?.durationS ?: 0.0)
    return LiftMeasured(row?.strain, total?.let { maxOf(0.0, it - resting) }, total)
}
