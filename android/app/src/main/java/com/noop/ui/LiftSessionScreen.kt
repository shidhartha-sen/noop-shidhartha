package com.noop.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Link
import androidx.compose.material.icons.filled.LinkOff
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.RemoveCircleOutline
import androidx.compose.material.icons.filled.Sensors
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.outlined.Timer
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.noop.R
import com.noop.data.LiftMuscle
import com.noop.lift.LiftFormat
import com.noop.lift.LiftSessionController
import com.noop.lift.LiftSessionEngine
import com.noop.lift.LiftSlot
import com.noop.lift.LiftStage
import kotlinx.coroutines.delay

// The running workout: clock, exercise cards with their set rows, and the floating bar at the foot. Every
// number and action goes through `LiftSessionController`, which also hears the strap. Apple twin:
// `LiftSessionView.swift`.

/** The unix second, moving once a second. Read it only in the small pieces that show a clock. */
@Composable
private fun rememberSecond(): Long {
    var second by remember { mutableLongStateOf(System.currentTimeMillis() / 1000) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(1000 - System.currentTimeMillis() % 1000)
            second = System.currentTimeMillis() / 1000
        }
    }
    return second
}

@Composable
private fun Clock(style: TextStyle, color: Color, modifier: Modifier = Modifier, seconds: (Long) -> Int) {
    Text(LiftFormat.clock(seconds(rememberSecond())), style = style, color = color, maxLines = 1, modifier = modifier)
}

/** What the live screen opens or hands on. */
internal class LiftSessionActions(
    val onMinimize: () -> Unit = {},
    val onFinish: () -> Unit = {},
    val onAddExercise: () -> Unit = {},
    val onReorder: () -> Unit = {},
    val onProgression: (String) -> Unit = {},
    val onPrevious: (String) -> Unit = {},
    val onMuscles: (String) -> Unit = {},
    val onSettings: () -> Unit = {},
    val onOpenDevices: () -> Unit = {},
)

@Composable
internal fun LiftSessionScreen(session: LiftSessionController, bpm: Int?, strapName: String?, actions: LiftSessionActions) {
    val engine = session.engine ?: return
    val warm = engine.stage is LiftStage.Working && !engine.isPaused
    LiftSheet(glow = if (warm) FitnessStyle.sheetWarm else FitnessStyle.sheetCool) {
        Column(Modifier.fillMaxSize().imePadding()) {
            LiftLiveHeader(session, engine, strapName, actions)
            Column(
                Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Metrics.space16).padding(top = Metrics.space24, bottom = 128.dp),
            ) {
                engine.plan.indices.forEach { index ->
                    LiveExercise(session, engine, index, actions)
                    if (index < engine.plan.size - 1) {
                        val linked = engine.plan[index].linkedToNext
                        LiftLink(linked) { session.setLinkedToNext(true, index) }
                    }
                }
                LiftPill(
                    uiString(R.string.lift_add_exercise), Modifier.fillMaxWidth().padding(top = Metrics.space24), Icons.Filled.Add,
                    onClick = actions.onAddExercise,
                )
            }
        }
        LiveBar(session, engine, bpm, actions.onFinish, Modifier.align(Alignment.BottomCenter))
    }
}

@Composable
private fun LiftLiveHeader(session: LiftSessionController, engine: LiftSessionEngine, strapName: String?, actions: LiftSessionActions) {
    var menu by remember { mutableStateOf(false) }
    var discarding by remember { mutableStateOf(false) }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Metrics.space10),
        modifier = Modifier.fillMaxWidth().padding(start = FitnessStyle.pagePadding, end = Metrics.space16, top = 18.dp),
    ) {
        // The clock also puts the workout away to the small bar, as dragging the sheet down does on iPhone.
        Column(
            Modifier.weight(1f).clickable(remember { MutableInteractionSource() }, null, onClickLabel = uiString(R.string.lift_minimize), role = Role.Button, onClick = actions.onMinimize),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space8)) {
                Clock(NoopType.number(29f), FitnessStyle.textPrimary) { engine.elapsed(it) }
                if (engine.isPaused) Icon(Icons.Filled.Pause, uiString(R.string.lift_paused), tint = FitnessStyle.restDay, modifier = Modifier.size(Metrics.space24))
            }
            Text(
                session.programName.orEmpty(),
                style = liftDetail.copy(brush = Brush.horizontalGradient(0.75f to FitnessStyle.textSecondary, 1f to FitnessStyle.textSecondary.copy(alpha = 0.15f))),
                maxLines = 1, softWrap = false, overflow = TextOverflow.Clip,
            )
        }
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier.height(39.dp).widthIn(min = 80.dp).clip(RoundedCornerShape(20.dp)).background(FitnessStyle.finishFill)
                .clickable(role = Role.Button, onClick = actions.onFinish).padding(horizontal = Metrics.space16),
        ) { Text(uiString(R.string.lift_finish), style = liftDetail, color = FitnessStyle.finishText, maxLines = 1) }
        Box {
            LiftRoundButton(Icons.Filled.MoreHoriz, uiString(R.string.lift_menu), size = 40.dp) { menu = true }
            LiftMenu(menu, { menu = false }) {
                LiftMenuRow(
                    if (engine.isPaused) Icons.Filled.PlayArrow else Icons.Filled.Pause,
                    uiString(if (engine.isPaused) R.string.lift_resume else R.string.lift_pause),
                ) { menu = false; session.togglePause() }
                LiftMenuRow(Icons.Filled.SwapVert, uiString(R.string.lift_reorder), enabled = engine.plan.size > 1) { menu = false; actions.onReorder() }
                LiftMenuRow(Icons.AutoMirrored.Filled.Undo, uiString(R.string.lift_undo), enabled = engine.canUndo) { menu = false; session.undo() }
                HorizontalDivider(color = FitnessStyle.divider, modifier = Modifier.padding(horizontal = Metrics.space12))
                LiftMenuRow(Icons.Filled.Sensors, uiString(R.string.lift_data_source), strapName ?: uiString(R.string.lift_not_connected)) { menu = false; actions.onOpenDevices() }
                HorizontalDivider(color = FitnessStyle.divider, modifier = Modifier.padding(horizontal = Metrics.space12))
                LiftMenuRow(Icons.Filled.Settings, uiString(R.string.lift_settings)) { menu = false; actions.onSettings() }
                LiftMenuRow(Icons.Filled.DeleteOutline, uiString(R.string.lift_discard), tint = FitnessStyle.danger) { menu = false; discarding = true }
            }
        }
    }
    if (discarding) {
        LiftConfirm(uiString(R.string.lift_discard_body), uiString(R.string.lift_discard), { discarding = false }) { session.discard() }
    }
}

@Composable
private fun LiveExercise(session: LiftSessionController, engine: LiftSessionEngine, index: Int, actions: LiftSessionActions) {
    val line = engine.plan[index]
    val group = engine.superset(index)
    val linked = group.first != group.last
    val timed = line.restSec > 0 || line.setPlan.any { (it.restSec ?: 0) > 0 }
    var menu by remember { mutableStateOf(false) }
    LiftCard(
        linked = linked, bottom = Metrics.space12, glass = true,
        footer = {
            LiftFooter(
                linked, line.targetSets < LiftSessionEngine.MAX_SETS_PER_EXERCISE, { actions.onProgression(line.exercise) },
                { session.setLinkedToNext(false, if (line.linkedToNext) index else index - 1) }, { session.addSet(index) },
            )
        },
    ) {
        LiftCardHead(line.exercise, exerciseLine(line.exercise, line.targetSets), linked) {
            LiftCorner(Icons.Outlined.Timer, uiString(if (timed) R.string.lift_timer_off else R.string.lift_timer_on), on = timed) { session.setRestTimer(!timed, index) }
            Box {
                LiftCorner(Icons.Filled.MoreHoriz, uiString(R.string.lift_exercise_menu, line.exercise)) { menu = true }
                LiftMenu(menu, { menu = false }) {
                    LiftMenuRow(Icons.Filled.History, uiString(R.string.lift_previous)) { menu = false; actions.onPrevious(line.exercise) }
                    if (index < engine.plan.size - 1) {
                        LiftMenuRow(
                            if (line.linkedToNext) Icons.Filled.LinkOff else Icons.Filled.Link,
                            uiString(if (line.linkedToNext) R.string.lift_unlink else R.string.lift_superset),
                        ) { menu = false; session.setLinkedToNext(!line.linkedToNext, index) }
                    }
                    LiftMenuRow(Icons.Filled.Sensors, uiString(R.string.lift_muscles), line.primaryMuscle?.let { muscleName(it) }) { menu = false; actions.onMuscles(line.exercise) }
                    LiftMenuRow(Icons.Filled.RemoveCircleOutline, uiString(R.string.lift_remove_last_set), enabled = engine.canRemoveSet(index)) { menu = false; session.removeSet(index) }
                    LiftMenuRow(
                        Icons.Filled.DeleteOutline, uiString(R.string.lift_remove_exercise), tint = FitnessStyle.danger,
                        enabled = engine.canRemoveExercise(index),
                    ) { menu = false; session.removeExercise(index) }
                }
            }
        }
        line.note?.takeIf { it.isNotBlank() }?.let {
            Text(it, style = NoopType.footnote, color = FitnessStyle.textSecondary, modifier = Modifier.padding(top = Metrics.space8))
        }
        Spacer(Modifier.height(26.dp))
        engine.slots(index).forEach { slot ->
            LiveSet(session, engine, slot)
            if (timed) RestBetween(session, engine, slot) else Spacer(Modifier.height(Metrics.space10))
        }
    }
}

@Composable
private fun LiveSet(session: LiftSessionController, engine: LiftSessionEngine, slot: LiftSlot) {
    val units = UnitPrefs.system(LocalContext.current)
    val working = (engine.stage as? LiftStage.Working)?.slot == slot
    val done = engine.isCompleted(slot)
    val next = working || (engine.stage !is LiftStage.Working && engine.upcomingSlot == slot)
    val look = if (done) SetLook.DONE else if (next) SetLook.NEXT else SetLook.WAITING
    val warmup = session.isWarmup(slot)
    val number = (1..slot.setIndex).count { !session.isWarmup(LiftSlot(slot.exerciseIndex, it)) }
    val shown = session.shown(slot)
    val entered = session.enteredValues(slot)
    Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space8), verticalAlignment = Alignment.CenterVertically) {
        LiftSetNumber(number, warmup, look) { session.setWarmup(slot, !warmup) }
        LiftNumberBox(
            weightText(shown.weightKg, units), UnitFormatter.massUnit(units), uiString(R.string.lift_weight_label, slot.setIndex),
            Modifier.weight(1f).setBox(look), look, decimal = true,
        ) { session.updateSet(slot, typedKilograms(it, units), entered.reps, entered.rpe, warmup) }
        LiftNumberBox(
            shown.reps?.toString() ?: "—", uiString(R.string.lift_reps), uiString(R.string.lift_reps_label, slot.setIndex),
            Modifier.weight(1f).setBox(look), look,
        ) { session.updateSet(slot, entered.weightKg, LiftFormat.number(it)?.toInt(), entered.rpe, warmup) }
        SetButton(engine, look, working) {
            when {
                working -> session.advance()
                else -> session.start(slot)
            }
        }
    }
}

/** Starts a set, finishes the one in hand, or opens a done one again. */
@Composable
private fun SetButton(engine: LiftSessionEngine, look: SetLook, working: Boolean, onClick: () -> Unit) {
    val done = look == SetLook.DONE
    val label = uiString(if (done) R.string.lift_redo_set else if (working) R.string.lift_finish_set else R.string.lift_start_set)
    val on = !engine.isPaused
    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(LiftMeasure.rowHeight)
            .clip(CircleShape)
            .background(if (done) FitnessStyle.doneText else Color.Transparent)
            .then(
                if (done) Modifier else Modifier.border(
                    if (look == SetLook.NEXT) Metrics.divider * 1.15f else Metrics.divider,
                    if (look == SetLook.NEXT) FitnessStyle.textPrimary else FitnessStyle.border, CircleShape,
                ),
            )
            .clickable(enabled = on, role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
    ) {
        Icon(
            if (done || working) Icons.Filled.Check else Icons.Filled.PlayArrow, null,
            tint = if (done) Color.White else FitnessStyle.textPrimary.copy(alpha = if (on) 1f else 0.3f),
            modifier = Modifier.size(Metrics.space24),
        )
    }
}

/** The rest after a set: planned, running down in black, or the rest that was taken in green. */
@Composable
private fun RestBetween(session: LiftSessionController, engine: LiftSessionEngine, slot: LiftSlot) {
    val planned = engine.restSec(slot)
    val resting = (engine.stage as? LiftStage.Resting)?.slot == slot && !engine.allCompleted
    val taken = engine.recordedSet(slot)?.restSec
    val shape = RoundedCornerShape(7.dp)
    Box(Modifier.fillMaxWidth().height(41.dp), contentAlignment = Alignment.Center) {
        Box(
            Modifier.fillMaxWidth(0.86f).height(Metrics.divider)
                .background(Brush.horizontalGradient(listOf(Color.Transparent, FitnessStyle.divider, FitnessStyle.divider, Color.Transparent))),
        )
        val chip = Modifier.height(25.dp).widthIn(min = 53.dp).clip(shape)
        when {
            resting -> Box(chip.background(FitnessStyle.solid).padding(horizontal = Metrics.space8), contentAlignment = Alignment.Center) {
                Clock(NoopType.number(14f, FontWeight.Medium), FitnessStyle.onSolid) { engine.restRemaining(it) ?: 0 }
            }
            taken != null -> Box(chip.background(FitnessStyle.card).border(Metrics.divider, FitnessStyle.border, shape).padding(horizontal = Metrics.space8), contentAlignment = Alignment.Center) {
                Text(LiftFormat.clock(taken), style = NoopType.number(14f, FontWeight.Medium), color = FitnessStyle.doneText)
            }
            else -> LiftNumberBox(
                LiftFormat.rest(planned), null, uiString(R.string.lift_rest_label, slot.setIndex),
                chip.background(FitnessStyle.card).border(Metrics.divider, FitnessStyle.border, shape).padding(horizontal = Metrics.space8),
                style = NoopType.number(14f, FontWeight.Medium),
            ) { text -> LiftFormat.restSeconds(text)?.let { session.setRest(it, slot) } }
        }
    }
}

// MARK: - The floating bar

/** The set in hand, its clock, the heart rate, and the one button that moves the workout on. */
@Composable
private fun LiveBar(session: LiftSessionController, engine: LiftSessionEngine, bpm: Int?, onFinish: () -> Unit, modifier: Modifier) {
    val working = engine.stage is LiftStage.Working
    Row(
        horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
        modifier = modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = FitnessStyle.pagePadding, vertical = Metrics.space12),
    ) {
        LiveBarPill(engine, bpm, Modifier.weight(1f))
        LiftRoundButton(
            if (working || engine.allCompleted) Icons.Filled.Check else Icons.Filled.PlayArrow,
            uiString(if (engine.allCompleted) R.string.lift_finish else if (working) R.string.lift_finish_set else R.string.lift_start_set),
            size = 60.dp, enabled = !engine.isPaused,
        ) { if (engine.allCompleted) onFinish() else session.advance() }
    }
}

@Composable
internal fun LiveBarPill(engine: LiftSessionEngine, bpm: Int?, modifier: Modifier = Modifier) {
    val working = engine.stage is LiftStage.Working
    val slot = if (working) engine.currentSlot else engine.upcomingSlot ?: engine.currentSlot
    val shape = RoundedCornerShape(30.dp)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier.height(60.dp).lift(shape, 10.dp).clip(shape).background(FitnessStyle.card).border(Metrics.divider, FitnessStyle.cardEdge, shape).padding(horizontal = FitnessStyle.pagePadding)
            .semantics(mergeDescendants = true) {},
    ) {
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space8)) {
                StageMark(working)
                Text(
                    slot?.let { engine.planItem(it)?.exercise }.orEmpty(), style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold),
                    color = FitnessStyle.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
            }
            Clock(NoopType.number(14f, FontWeight.Medium), FitnessStyle.textSecondary) {
                when (engine.stage) {
                    is LiftStage.Working -> engine.stageElapsed(it)
                    is LiftStage.Resting -> if (engine.allCompleted) 0 else engine.restRemaining(it) ?: 0
                    else -> 0
                }
            }
        }
        Text(bpm?.toString() ?: "—", style = NoopType.number(15f, FontWeight.Medium), color = FitnessStyle.textSecondary)
        Icon(
            Icons.Filled.Favorite, uiString(R.string.lift_heart_rate), tint = if (bpm == null) FitnessStyle.textTertiary else FitnessStyle.danger,
            modifier = Modifier.padding(start = Metrics.space8).size(18.dp),
        )
    }
}

/** Blue dashes between sets, orange bars inside one. */
@Composable
private fun StageMark(working: Boolean) {
    Canvas(Modifier.size(14.dp, 9.dp)) {
        val w = size.width / 4
        for (i in 0..3) {
            val h = if (working) listOf(0.35f, 0.35f, 1f, 0.35f)[i] * size.height else 2.5.dp.toPx()
            drawRoundRect(
                if (working) FitnessStyle.warmup else FitnessStyle.superset, Offset(i * w, size.height - h), Size(w * 0.68f, h), CornerRadius(1.dp.toPx()),
            )
        }
    }
}

// MARK: - Pop-ups and small sheets

/** "Are you sure?": what is about to happen, a way back, and the red button. */
@Composable
internal fun LiftConfirm(body: String, action: String, onDismiss: () -> Unit, extra: (@Composable () -> Unit)? = null, onConfirm: () -> Unit) {
    androidx.compose.ui.window.Dialog(onDismissRequest = onDismiss) {
        val shape = RoundedCornerShape(32.dp)
        Column(
            verticalArrangement = Arrangement.spacedBy(Metrics.space8),
            modifier = Modifier.widthIn(max = 320.dp).clip(shape).background(FitnessStyle.card).padding(Metrics.space16),
        ) {
            Column(Modifier.padding(horizontal = Metrics.space12).padding(top = Metrics.space8)) {
                Text(uiString(R.string.lift_sure), style = NoopType.headline, color = FitnessStyle.textPrimary)
                Text(body, style = NoopType.subhead, color = FitnessStyle.textSecondary, modifier = Modifier.padding(top = Metrics.space8))
                extra?.invoke()
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space10), modifier = Modifier.padding(top = Metrics.space12)) {
                PopupButton(uiString(R.string.lift_cancel), FitnessStyle.textPrimary, Modifier.weight(1f), onDismiss)
                PopupButton(action, FitnessStyle.danger, Modifier.weight(1f)) { onDismiss(); onConfirm() }
            }
        }
    }
}

@Composable
private fun PopupButton(label: String, color: Color, modifier: Modifier, onClick: () -> Unit) {
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier.height(48.dp).clip(RoundedCornerShape(24.dp)).background(FitnessStyle.controlFill).clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = Metrics.space8),
    ) { Text(label, style = NoopType.subhead.copy(fontWeight = FontWeight.Medium), color = color, textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis) }
}

/** What ending the workout will do, with the one thing to decide: sets never started. */
@Composable
internal fun LiftEndPopup(session: LiftSessionController, counting: Boolean, onCounting: (Boolean) -> Unit, onDismiss: () -> Unit, onEnd: () -> Unit) {
    val open = session.engine?.unperformedSlots?.size ?: 0
    val saves = LiftSessionController.anyPerformed(session.setsToSave(counting))
    LiftConfirm(
        uiString(if (saves) R.string.lift_end_body else R.string.lift_end_body_empty), uiString(R.string.lift_end), onDismiss,
        extra = if (open == 0) null else {
            {
                Row(
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
                    modifier = Modifier.padding(top = Metrics.space12),
                ) {
                    val label = uiPlural(R.plurals.lift_count_unfinished, open, open)
                    Text(label, style = NoopType.subhead, color = FitnessStyle.textPrimary, modifier = Modifier.weight(1f))
                    HapticSwitch(checked = counting, onCheckedChange = onCounting, modifier = Modifier.semantics { contentDescription = label })
                }
            }
        },
        onConfirm = onEnd,
    )
}

/** The muscles an exercise counts towards: one main, and any it also works, which count half. */
@Composable
internal fun LiftMuscleSheet(name: String, primary: LiftMuscle?, secondary: List<LiftMuscle>, onDismiss: () -> Unit, onSave: (LiftMuscle?, List<LiftMuscle>) -> Unit) {
    var main by remember { mutableStateOf(primary) }
    var also by remember { mutableStateOf(secondary.toSet()) }
    FitnessSheet(title = name, onDismiss = onDismiss) {
        Text(uiString(R.string.lift_muscles_hint), style = NoopType.subhead, color = FitnessStyle.textSecondary)
        LiftMuscle.entries.forEach { muscle ->
            val state = if (main == muscle) 2 else if (muscle in also) 1 else 0
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth().height(Metrics.rowMinHeight).clickable(role = Role.Button) {
                    // Nothing, then main (or also, once there is a main), then nothing again.
                    when (state) {
                        2 -> main = null
                        1 -> also = also - muscle
                        else -> if (main == null) main = muscle else also = also + muscle
                    }
                },
            ) {
                Text(muscleName(muscle), style = NoopType.body, color = FitnessStyle.textPrimary, modifier = Modifier.weight(1f))
                if (state > 0) {
                    Text(
                        uiString(if (state == 2) R.string.lift_muscle_main else R.string.lift_muscle_also), style = NoopType.subhead,
                        color = if (state == 2) FitnessStyle.superset else FitnessStyle.textSecondary,
                    )
                }
            }
        }
        LiftPill(uiString(R.string.lift_done), Modifier.fillMaxWidth().padding(top = Metrics.space12), solid = true) { onSave(main, also.minus(setOfNotNull(main)).toList()); onDismiss() }
    }
}

/** Bar shown over the app's own tabs while the workout is put away. Tapping it brings the workout back. */
@Composable
internal fun LiftMinimizedBar(session: LiftSessionController, bpm: Int?, modifier: Modifier = Modifier) {
    val engine = session.engine ?: return
    Box(
        modifier.fillMaxWidth().padding(horizontal = FitnessStyle.pagePadding)
            .clickable(remember { MutableInteractionSource() }, null, onClickLabel = uiString(R.string.lift_open_workout), role = Role.Button) { session.isPresented = true },
    ) { LiveBarPill(engine, bpm, Modifier.width(560.dp).align(Alignment.Center)) }
}
