package com.noop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.DragHandle
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.EditNote
import androidx.compose.material.icons.filled.FormatLineSpacing
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Link
import androidx.compose.material.icons.filled.LinkOff
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.RemoveCircleOutline
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.outlined.Timer
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.zIndex
import com.noop.R
import com.noop.analytics.ExerciseCatalog
import com.noop.analytics.ExerciseLook
import com.noop.lift.LiftDraftLine
import com.noop.lift.LiftFormat
import com.noop.lift.LiftKnownExercise
import com.noop.lift.LiftPast
import com.noop.lift.LiftPlanItem
import com.noop.lift.LiftPlanOrder
import com.noop.lift.LiftSessionEngine
import com.noop.lift.LiftTemplate
import com.noop.lift.LiftTemplateDraft
import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlin.math.roundToInt

// Workout templates: the list, the editor, and the page before a start, with the sheets they open. Apple
// twin: `LiftTemplateViews.swift`.

@Composable
internal fun templateCounts(exercises: Int, sets: Int): String =
    uiPlural(R.plurals.fitness_exercises_count, exercises, exercises) + ", " + uiPlural(R.plurals.fitness_sets_count, sets, sets.toString())

// MARK: - The list

@Composable
internal fun LiftTemplateList(
    templates: List<LiftTemplate>, onClose: () -> Unit, onNew: () -> Unit, onOpen: (LiftTemplate) -> Unit,
    onEdit: (LiftTemplate) -> Unit, onDuplicate: (LiftTemplate) -> Unit, onDelete: (LiftTemplate) -> Unit,
) {
    FitnessSheet(title = uiString(R.string.fitness_templates), onDismiss = onClose, color = FitnessStyle.sheetPlain) {
        Column(
            verticalArrangement = Arrangement.spacedBy(Metrics.space12),
            modifier = Modifier.heightIn(min = (LocalConfiguration.current.screenHeightDp * 0.42f).dp),
        ) {
            val dash = FitnessStyle.restDay
            Row(
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(Metrics.space16))
                    .clickable(role = Role.Button, onClick = onNew)
                    .drawBehind {
                        drawRoundRect(
                            dash, cornerRadius = CornerRadius(16.dp.toPx()),
                            style = Stroke(1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 4.dp.toPx()))),
                        )
                    }
                    .padding(Metrics.space14),
            ) {
                Box(Modifier.size(40.dp).clip(RoundedCornerShape(FitnessStyle.controlRadius)).border(Metrics.divider, FitnessStyle.border, RoundedCornerShape(FitnessStyle.controlRadius)), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.Add, null, tint = FitnessStyle.textPrimary)
                }
                Text(uiString(R.string.lift_add_workout), style = NoopType.subhead.copy(fontWeight = FontWeight.Medium), color = FitnessStyle.textSecondary)
            }
            templates.forEach { template -> TemplateRow(template, { onOpen(template) }, { onEdit(template) }, { onDuplicate(template) }, { onDelete(template) }) }
        }
    }
}

@Composable
private fun TemplateRow(template: LiftTemplate, onOpen: () -> Unit, onEdit: () -> Unit, onDuplicate: () -> Unit, onDelete: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }
    FitnessCard(Modifier.fillMaxWidth().border(Metrics.divider, FitnessStyle.cardEdge, RoundedCornerShape(FitnessStyle.cardRadius)), onClick = onOpen) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(template.program.name, style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(templateCounts(template.items.size, template.setCount), style = NoopType.footnote.copy(fontWeight = FontWeight.Medium), color = FitnessStyle.textTertiary)
            }
            Box {
                FitnessControl(Icons.Filled.MoreHoriz, uiString(R.string.lift_exercise_menu, template.program.name), outlined = false) { menu = true }
                LiftMenu(menu, { menu = false }) {
                    LiftMenuRow(Icons.Filled.Edit, uiString(R.string.lift_edit)) { menu = false; onEdit() }
                    LiftMenuRow(Icons.Filled.ContentCopy, uiString(R.string.lift_duplicate)) { menu = false; onDuplicate() }
                    LiftMenuRow(Icons.Filled.DeleteOutline, uiString(R.string.lift_delete_template), tint = FitnessStyle.danger) { menu = false; deleting = true }
                }
            }
        }
    }
    if (deleting) LiftConfirm(uiString(R.string.lift_delete_template_body), uiString(R.string.lift_delete_template), { deleting = false }, onConfirm = onDelete)
}

/** A page's small middle title with its close button. */
@Composable
private fun SheetTitle(title: String, onClose: () -> Unit) {
    Box(Modifier.fillMaxWidth().padding(Metrics.space16), contentAlignment = Alignment.Center) {
        LiftRoundButton(Icons.Filled.Close, uiString(R.string.lift_close), Modifier.align(Alignment.CenterStart), onClick = onClose)
        Text(title, style = NoopType.subhead.copy(fontWeight = FontWeight.Medium), color = FitnessStyle.textSecondary, modifier = Modifier.semantics { heading() })
    }
}

@Composable
private fun SheetHead(name: String, counts: String, modifier: Modifier = Modifier) {
    Column(modifier.padding(bottom = Metrics.space8)) {
        Text(name, style = NoopType.title2, color = FitnessStyle.textPrimary, modifier = Modifier.semantics { heading() })
        Text(counts, style = liftDetail, color = FitnessStyle.textTertiary)
    }
}

// MARK: - Ready to start

/** The template as it will run, with [values] for each set as the workout will show it. */
@Composable
internal fun LiftReadyScreen(
    template: LiftTemplate, preview: LiftSessionEngine?, rows: List<List<LiftTableRow>>, strapName: String?, running: Boolean,
    onClose: () -> Unit, onEdit: () -> Unit, onStart: () -> Unit, onOpenDevices: () -> Unit,
) {
    LiftSheet(FitnessStyle.sheetPlain, FitnessStyle.sheetPlain) {
        Column(
            verticalArrangement = Arrangement.spacedBy(Metrics.space16),
            modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = FitnessStyle.pagePadding).padding(top = 76.dp, bottom = 210.dp),
        ) {
            SheetHead(template.program.name, templateCounts(template.items.size, template.setCount))
            template.items.forEachIndexed { i, item ->
                val linked = preview?.superset(i)?.let { it.first != it.last } ?: false
                LiftCard(linked = linked) {
                    LiftCardHead(item.exercise, exerciseLine(item.exercise, maxOf(1, item.targetSets ?: 1)), linked, large = false)
                    Spacer(Modifier.height(Metrics.space12))
                    LiftTable(rows.getOrNull(i).orEmpty(), rest = rows.getOrNull(i).orEmpty().any { it.rest != null })
                }
            }
        }
        LiftRoundButton(Icons.Filled.Close, uiString(R.string.lift_close), Modifier.padding(Metrics.space16), onClick = onClose)
        Column(
            verticalArrangement = Arrangement.spacedBy(Metrics.space12),
            modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth().navigationBarsPadding().padding(horizontal = FitnessStyle.pagePadding, vertical = Metrics.space16),
        ) {
            val shape = RoundedCornerShape(20.dp)
            Column(Modifier.fillMaxWidth().lift(shape).clip(shape).background(FitnessStyle.card).border(Metrics.divider, FitnessStyle.cardEdge, shape).padding(vertical = Metrics.space4)) {
                SourceRow(uiString(R.string.lift_device), uiString(R.string.lift_this_phone), null)
                HorizontalDivider(color = FitnessStyle.divider, modifier = Modifier.padding(horizontal = Metrics.space16))
                SourceRow(uiString(R.string.lift_data_source), strapName ?: uiString(R.string.lift_not_connected), onOpenDevices)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space12)) {
                LiftPill(uiString(R.string.lift_edit), Modifier.weight(1f), Icons.Filled.Edit, onClick = onEdit)
                LiftPill(
                    uiString(if (running) R.string.lift_open_workout else R.string.lift_start), Modifier.weight(1f), Icons.Filled.PlayArrow,
                    solid = true, enabled = template.items.isNotEmpty(), onClick = onStart,
                )
            }
        }
    }
}

@Composable
private fun SourceRow(label: String, value: String, onClick: (() -> Unit)?) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.fillMaxWidth().then(if (onClick == null) Modifier else Modifier.clickable(role = Role.Button, onClick = onClick))
            .heightIn(min = 42.dp).padding(horizontal = Metrics.space16),
    ) {
        Text(label, style = liftDetail, color = FitnessStyle.textSecondary, modifier = Modifier.weight(1f))
        Text(value, style = liftDetail.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (onClick != null) Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = FitnessStyle.textTertiary, modifier = Modifier.size(20.dp))
    }
}

// MARK: - The editor

@Composable
internal fun LiftEditScreen(
    stored: LiftTemplate?, known: List<LiftKnownExercise>, onClose: () -> Unit, onDelete: (() -> Unit)?,
    onRemember: (LiftKnownExercise) -> Unit, onForget: (LiftKnownExercise) -> Unit, onPrevious: (String) -> Unit, onProgression: (String) -> Unit, onSave: (String, List<LiftDraftLine>) -> Unit,
    creating: Boolean = stored == null,
) {
    val before = remember(stored) { LiftTemplateDraft.lines(stored?.items.orEmpty()) }
    val newName = uiString(R.string.lift_new_workout)
    var name by remember(stored) { mutableStateOf(stored?.program?.name.orEmpty()) }
    var lines by remember(stored) { mutableStateOf(before) }
    var sheet by remember { mutableStateOf<String?>(null) }
    var menu by remember { mutableStateOf(false) }
    val focus = LocalFocusManager.current
    val naming = remember { FocusRequester() }
    val changed = lines != before || name != stored?.program?.name.orEmpty()
    val close = { if (changed) sheet = "leave" else onClose() }
    androidx.activity.compose.BackHandler { close() }

    // A new workout starts on its own plainer page, and is a template like any other from its first save.
    LiftSheet(FitnessStyle.sheetPlain, FitnessStyle.sheetPlain) {
        Column(
            Modifier.fillMaxSize().imePadding().verticalScroll(rememberScrollState()).padding(horizontal = FitnessStyle.pagePadding)
                .padding(top = 84.dp, bottom = 120.dp),
        ) {
            Row(Modifier.padding(horizontal = if (creating) 0.dp else Metrics.space10).padding(bottom = if (creating) Metrics.space16 else 22.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Box {
                        if (name.isEmpty()) Text(newName, style = NoopType.title2, color = FitnessStyle.restDay)
                        BasicTextField(
                            name, { name = it.take(80) }, singleLine = true, textStyle = NoopType.title2.copy(color = FitnessStyle.textPrimary),
                            cursorBrush = SolidColor(FitnessStyle.superset),
                            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Done),
                            keyboardActions = KeyboardActions(onDone = { focus.clearFocus() }),
                            modifier = Modifier.fillMaxWidth().focusRequester(naming).semantics { contentDescription = newName },
                        )
                    }
                    Text(templateCounts(lines.size, lines.sumOf { it.sets.size }), style = liftDetail, color = FitnessStyle.textTertiary)
                }
                if (creating) FitnessControl(Icons.Filled.Edit, uiString(R.string.lift_rename), outlined = false) { naming.requestFocus() }
            }
            if (creating) {
                HorizontalDivider(color = FitnessStyle.divider)
                Row(
                    Modifier.padding(vertical = Metrics.space16), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Metrics.space8),
                ) {
                    Text(uiString(R.string.lift_exercises), style = NoopType.headline, color = FitnessStyle.textPrimary, modifier = Modifier.weight(1f).semantics { heading() })
                    FitnessControl(Icons.Filled.FormatLineSpacing, uiString(R.string.lift_reorder), outlined = false) { if (lines.size > 1) sheet = "order" }
                    FitnessControl(Icons.Filled.Add, uiString(R.string.lift_add_exercise), outlined = false) { sheet = "add" }
                }
            }
            lines.forEachIndexed { i, line ->
                fun change(next: LiftDraftLine) { lines = lines.mapIndexed { at, old -> if (at == i) next else old } }
                val group = LiftPlanOrder.group(i, lines.map { it.linkedToNext })
                EditExercise(
                    line, creating, group.first != group.last, hasNext = i < lines.size - 1, onChange = ::change,
                    onUnlink = { val at = if (line.linkedToNext) i else i - 1; lines = lines.mapIndexed { k, old -> if (k == at) old.copy(linkedToNext = false) else old } },
                    onRemove = { lines = LiftTemplateDraft.removing(lines, i) },
                    onPrevious = { onPrevious(line.exercise) }, onProgression = { onProgression(line.exercise) },
                )
                if (i < lines.size - 1) LiftLink(line.linkedToNext) { change(line.copy(linkedToNext = true)) }
            }
            if (lines.isEmpty()) {
                Text(uiString(R.string.lift_empty_template), style = NoopType.subhead, color = FitnessStyle.textSecondary, modifier = Modifier.padding(vertical = Metrics.space4))
            }
        }
        if (creating) {
            SheetTitle(uiString(R.string.lift_create), close)
        } else {
            Row(Modifier.fillMaxWidth().padding(Metrics.space16), horizontalArrangement = Arrangement.SpaceBetween) {
                LiftRoundButton(Icons.Filled.Close, uiString(R.string.lift_close), onClick = close)
                Box {
                    LiftRoundButton(Icons.Filled.MoreHoriz, uiString(R.string.lift_menu)) { menu = true }
                    LiftMenu(menu, { menu = false }) {
                        LiftMenuRow(Icons.Filled.SwapVert, uiString(R.string.lift_reorder), enabled = lines.size > 1) { menu = false; sheet = "order" }
                        LiftMenuRow(Icons.Filled.DeleteOutline, uiString(R.string.lift_delete_template), tint = FitnessStyle.danger) { menu = false; sheet = "delete" }
                    }
                }
            }
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
            modifier = Modifier.align(Alignment.BottomCenter).fillMaxWidth().navigationBarsPadding().padding(horizontal = FitnessStyle.pagePadding, vertical = Metrics.space16),
        ) {
            if (!creating) LiftPill(uiString(R.string.lift_add_exercise), Modifier.weight(1f)) { sheet = "add" }
            LiftPill(uiString(R.string.fitness_save), Modifier.weight(1f), solid = true, enabled = lines.isNotEmpty()) { onSave(name.trim().ifEmpty { newName }, lines) }
        }
    }

    when (sheet) {
        "add" -> LiftExercisePicker(known, { sheet = null }, onForget) { picked ->
            onRemember(picked)
            lines = lines + LiftDraftLine(UUID.randomUUID().toString(), picked.name)
            sheet = null
        }
        "order" -> LiftReorderSheet(lines.map { it.exercise }, { sheet = null }) { from, to -> lines = LiftTemplateDraft.moving(lines, from, to) }
        "delete" -> LiftConfirm(uiString(R.string.lift_delete_template_body), uiString(R.string.lift_delete_template), { sheet = null }) { onDelete?.invoke() }
        "leave" -> LiftConfirm(uiString(R.string.lift_leave_body), uiString(R.string.lift_leave), { sheet = null }, onConfirm = onClose)
    }
}

/** One exercise of a template. [creating] is the tighter card of a new workout, with a minus beside every set. */
@Composable
private fun EditExercise(
    line: LiftDraftLine, creating: Boolean, linked: Boolean, hasNext: Boolean, onChange: (LiftDraftLine) -> Unit, onUnlink: () -> Unit, onRemove: () -> Unit,
    onPrevious: () -> Unit, onProgression: () -> Unit,
) {
    val units = UnitPrefs.system(LocalContext.current)
    val box = if (creating) 42.dp else LiftMeasure.rowHeight
    var menu by remember { mutableStateOf(false) }
    var noting by remember { mutableStateOf(false) }
    if (noting) LiftNoteSheet(line.exercise, line.note.orEmpty(), { noting = false }) { onChange(line.copy(note = it)); noting = false }
    LiftCard(
        linked = linked, radius = if (creating) Metrics.space12 else LiftMeasure.cardRadius, bottom = if (creating) Metrics.space8 else Metrics.space16,
        footer = {
            LiftFooter(linked, line.sets.size < LiftSessionEngine.MAX_SETS_PER_EXERCISE, onProgression, onUnlink) { onChange(line.addingSet()) }
        },
    ) {
        LiftCardHead(line.exercise, equipmentLabel(line.exercise) ?: uiPlural(R.plurals.fitness_sets_count, line.sets.size, line.sets.size.toString()), linked, large = false) {
            val timer = uiString(if (line.restTimer) R.string.lift_timer_off else R.string.lift_timer_on)
            if (!creating) LiftCorner(Icons.Outlined.Timer, timer, on = line.restTimer) { onChange(line.copy(restTimer = !line.restTimer)) }
            Box {
                val options = uiString(R.string.lift_exercise_menu, line.exercise)
                if (creating) FitnessControl(Icons.Filled.MoreHoriz, options, outlined = false) { menu = true } else LiftCorner(Icons.Filled.MoreHoriz, options) { menu = true }
                LiftMenu(menu, { menu = false }) {
                    if (creating) LiftMenuRow(Icons.Outlined.Timer, timer) { menu = false; onChange(line.copy(restTimer = !line.restTimer)) }
                    LiftMenuRow(Icons.Filled.History, uiString(R.string.lift_previous)) { menu = false; onPrevious() }
                    LiftMenuRow(Icons.Filled.EditNote, uiString(R.string.lift_note), line.note) { menu = false; noting = true }
                    if (hasNext) {
                        LiftMenuRow(if (line.linkedToNext) Icons.Filled.LinkOff else Icons.Filled.Link, uiString(if (line.linkedToNext) R.string.lift_unlink else R.string.lift_superset)) {
                            menu = false; onChange(line.copy(linkedToNext = !line.linkedToNext))
                        }
                    }
                    if (!creating) {
                        LiftMenuRow(Icons.Filled.RemoveCircleOutline, uiString(R.string.lift_remove_last_set), enabled = line.sets.size > 1) { menu = false; onChange(line.removingSet(line.sets.size - 1)) }
                    }
                    LiftMenuRow(Icons.Filled.DeleteOutline, uiString(R.string.lift_remove_exercise), tint = FitnessStyle.danger) { menu = false; onRemove() }
                }
            }
        }
        line.note?.takeIf { it.isNotBlank() }?.let {
            Text(it, style = NoopType.footnote, color = FitnessStyle.textSecondary, modifier = Modifier.padding(top = Metrics.space8))
        }
        if (!creating) {
            Spacer(Modifier.height(Metrics.space10))
            LiftHeadings(line.restTimer, Metrics.space8, box)
        }
        line.sets.forEachIndexed { s, set ->
            // Three boxes and a minus leave no room for the words in a new workout's narrower row.
            val words = !(creating && line.restTimer)
            Row(
                horizontalArrangement = Arrangement.spacedBy(Metrics.space8), verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.padding(top = if (creating) Metrics.space8 else if (s == 0) Metrics.space10 else Metrics.space14),
            ) {
                LiftSetNumber(line.sets.take(s + 1).count { !it.isWarmup }, set.isWarmup, SetLook.WAITING, if (creating) 28.dp else box, onToggle = { onChange(line.updating(s) { it.copy(isWarmup = !it.isWarmup) }) })
                LiftNumberBox(
                    weightText(set.weightKg, units), UnitFormatter.massUnit(units).takeIf { words }, uiString(R.string.lift_weight_label, s + 1),
                    Modifier.weight(1f).setBox(SetLook.WAITING, box), decimal = true, spread = creating && words,
                ) { text -> onChange(line.updating(s) { it.copy(weightKg = typedKilograms(text, units)) }) }
                LiftNumberBox(
                    set.reps?.toString() ?: "—", uiString(R.string.lift_reps).takeIf { words }, uiString(R.string.lift_reps_label, s + 1),
                    Modifier.weight(1f).setBox(SetLook.WAITING, box), spread = creating && words,
                ) { text -> onChange(line.updating(s) { it.copy(reps = LiftFormat.number(text)?.toInt()) }) }
                if (line.restTimer) {
                    LiftNumberBox(LiftFormat.rest(line.rest(s)), null, uiString(R.string.lift_rest_label, s + 1), Modifier.weight(1f).setBox(SetLook.WAITING, box)) { text ->
                        LiftFormat.restSeconds(text)?.let { rest -> onChange(line.updating(s) { it.copy(restSec = rest) }) }
                    }
                }
                if (creating) {
                    val can = line.sets.size > 1
                    Icon(
                        Icons.Filled.RemoveCircleOutline, uiString(R.string.lift_remove_set, s + 1), tint = FitnessStyle.finishText.copy(alpha = if (can) 1f else 0.3f),
                        modifier = Modifier.size(24.dp).clip(CircleShape).clickable(enabled = can, role = Role.Button) { onChange(line.removingSet(s)) },
                    )
                }
            }
        }
    }
}

/** A reminder for one exercise, shown above its sets while training. */
@Composable
private fun LiftNoteSheet(exercise: String, stored: String, onDismiss: () -> Unit, onSave: (String) -> Unit) {
    var text by remember { mutableStateOf(stored) }
    val label = uiString(R.string.lift_note)
    FitnessSheet(title = exercise, onDismiss = onDismiss, color = FitnessStyle.sheetPlain) {
        Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(Metrics.space12)).background(FitnessStyle.inputFill).padding(Metrics.space14)) {
            if (text.isEmpty()) Text(label, style = NoopType.body, color = FitnessStyle.textTertiary)
            BasicTextField(
                text, { text = it.take(MAX_NOTE) }, textStyle = NoopType.body.copy(color = FitnessStyle.textPrimary), cursorBrush = SolidColor(FitnessStyle.superset),
                modifier = Modifier.fillMaxWidth().heightIn(min = 72.dp).semantics { contentDescription = label },
            )
        }
        LiftPill(uiString(R.string.lift_done), Modifier.fillMaxWidth().padding(top = Metrics.space12), solid = true) { onSave(text) }
    }
}

/** The iPhone's limit for the same note. */
private const val MAX_NOTE = 200

// MARK: - Order

/** Drag a row by its handle to move an exercise. */
@Composable
internal fun LiftReorderSheet(names: List<String>, onDismiss: () -> Unit, onMove: (Int, Int) -> Unit) {
    val move by rememberUpdatedState(onMove)
    val count by rememberUpdatedState(names.size)
    val row = 64.dp
    val height = with(LocalDensity.current) { row.toPx() }
    var held by remember { mutableIntStateOf(-1) }
    var pulled by remember { mutableFloatStateOf(0f) }
    val up = uiString(R.string.lift_move_up)
    val down = uiString(R.string.lift_move_down)
    FitnessSheet(title = uiString(R.string.lift_reorder), onDismiss = onDismiss, color = FitnessStyle.sheetPlain) {
        Column {
            names.forEachIndexed { i, name ->
                val index by rememberUpdatedState(i)
                Row(
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
                    modifier = Modifier
                        .zIndex(if (held == i) 1f else 0f)
                        .offset { IntOffset(0, if (held == i) pulled.roundToInt() else 0) }
                        .fillMaxWidth().height(row).padding(vertical = Metrics.space4)
                        .lift(RoundedCornerShape(Metrics.space16), if (held == i) 8.dp else 2.dp)
                        .clip(RoundedCornerShape(Metrics.space16)).background(FitnessStyle.card).padding(horizontal = Metrics.space12)
                        .semantics(mergeDescendants = true) {
                            customActions = listOfNotNull(
                                CustomAccessibilityAction(up) { move(i, i - 1); true }.takeIf { i > 0 },
                                CustomAccessibilityAction(down) { move(i, i + 1); true }.takeIf { i < names.size - 1 },
                            )
                        },
                ) {
                    LiftPicture(name)
                    Text(name, style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                    Icon(
                        Icons.Filled.DragHandle, null, tint = FitnessStyle.textTertiary,
                        modifier = Modifier.size(FitnessStyle.controlSize).pointerInput(Unit) {
                            detectDragGestures(
                                onDragStart = { held = index; pulled = 0f }, onDragEnd = { held = -1 }, onDragCancel = { held = -1 },
                            ) { change, by ->
                                change.consume()
                                pulled += by.y
                                // Past half a neighbour, the two change places and the finger keeps its row. The handle of
                                // the row that started the drag goes on reporting, whichever exercise it shows by now.
                                val step = if (pulled > height / 2) 1 else if (pulled < -height / 2) -1 else 0
                                if (step != 0 && held + step in 0 until count) {
                                    move(held, held + step)
                                    held += step
                                    pulled -= step * height
                                }
                            }
                        },
                    )
                }
            }
        }
        LiftPill(uiString(R.string.lift_done), Modifier.fillMaxWidth().padding(top = Metrics.space12), solid = true, onClick = onDismiss)
    }
}

// MARK: - Choosing an exercise

/**
 * The exercises used before, then the bundled list. A name in neither can be added as typed. An exercise
 * whose main muscle is not clear from the list asks for it once.
 */
@Composable
internal fun LiftExercisePicker(
    known: List<LiftKnownExercise>, onDismiss: () -> Unit, onForget: (LiftKnownExercise) -> Unit, onPick: (LiftKnownExercise) -> Unit,
) {
    val catalog = LocalExerciseCatalog.current
    var query by remember { mutableStateOf("") }
    var asking by remember { mutableStateOf<String?>(null) }
    var forgetting by remember { mutableStateOf<LiftKnownExercise?>(null) }
    val names = remember(known) { known.associateBy { ExerciseCatalog.compactForm(it.name) } }
    val mine = remember(query, known) {
        val typed = ExerciseCatalog.compactForm(query)
        known.filter { typed.isEmpty() || ExerciseCatalog.compactForm(it.name).contains(typed) }.take(if (typed.isEmpty()) 12 else 40)
    }
    val listed = remember(query, catalog, names) { ExerciseCatalog.search(query, catalog).filter { ExerciseCatalog.compactForm(it.name) !in names } }
    val typed = query.trim().take(80)
    val isNew = typed.isNotEmpty() && ExerciseCatalog.compactForm(typed).let { new -> new !in names && catalog.none { ExerciseCatalog.compactForm(it.name) == new } }

    fun choose(name: String) {
        val before = names[ExerciseCatalog.compactForm(name)]
        val muscle = before?.primary ?: ExerciseLook.entry(name, catalog)?.let(ExerciseLook::muscle)
        if (muscle == null) asking = name else onPick(LiftKnownExercise(before?.name ?: name, muscle, before?.secondary.orEmpty()))
    }

    Dialog(onDismiss, DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.fillMaxSize().background(FitnessStyle.sheet).statusBarsPadding().imePadding()) {
            Row(Modifier.fillMaxWidth().padding(Metrics.space16), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space12)) {
                LiftRoundButton(Icons.Filled.Close, uiString(R.string.lift_close), onClick = onDismiss)
                Row(
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space8),
                    modifier = Modifier.weight(1f).height(LiftMeasure.round).clip(RoundedCornerShape(22.dp)).background(FitnessStyle.controlFill).padding(horizontal = Metrics.space14),
                ) {
                    Icon(Icons.Filled.Search, null, tint = FitnessStyle.textTertiary, modifier = Modifier.size(20.dp))
                    Box(Modifier.weight(1f)) {
                        val hint = uiString(R.string.lift_search)
                        if (query.isEmpty()) Text(hint, style = NoopType.body, color = FitnessStyle.textTertiary)
                        BasicTextField(
                            query, { query = it }, singleLine = true, textStyle = NoopType.body.copy(color = FitnessStyle.textPrimary),
                            cursorBrush = SolidColor(FitnessStyle.superset), modifier = Modifier.fillMaxWidth().semantics { contentDescription = hint },
                        )
                    }
                }
            }
            LazyColumn(Modifier.fillMaxSize(), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = FitnessStyle.controlSize)) {
                if (isNew) item { PickRow(uiString(R.string.lift_add_named, typed), null) { choose(typed) } }
                items(mine, key = { "k" + it.name }) { PickRow(it.name, it.primary, { forgetting = it }) { choose(it.name) } }
                items(listed, key = { it.id }) { PickRow(it.name, ExerciseLook.muscle(it)) { choose(it.name) } }
            }
        }
    }
    forgetting?.let { exercise ->
        LiftConfirm(uiString(R.string.lift_forget_body), uiString(R.string.lift_forget_action), { forgetting = null }) { onForget(exercise) }
    }
    asking?.let { name ->
        LiftMuscleSheet(name, null, names[ExerciseCatalog.compactForm(name)]?.secondary.orEmpty(), { asking = null }) { primary, secondary ->
            onPick(LiftKnownExercise(name, primary, secondary))
        }
    }
}

/** [onForget] is for an exercise used before: holding its row offers to take it off the list. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun PickRow(name: String, muscle: com.noop.data.LiftMuscle?, onForget: (() -> Unit)? = null, onClick: () -> Unit) {
    Row(
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Metrics.space12),
        modifier = Modifier.fillMaxWidth()
            .combinedClickable(role = Role.Button, onLongClickLabel = onForget?.let { uiString(R.string.lift_forget) }, onLongClick = onForget, onClick = onClick)
            .heightIn(min = 60.dp).padding(horizontal = FitnessStyle.pagePadding, vertical = Metrics.space8),
    ) {
        LiftPicture(name)
        Column(Modifier.weight(1f)) {
            Text(name, style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
            val detail = listOfNotNull(equipmentLabel(name), muscle?.let { muscleName(it) }).joinToString(" • ")
            if (detail.isNotEmpty()) Text(detail, style = NoopType.footnote, color = FitnessStyle.textTertiary, maxLines = 1)
        }
        Icon(Icons.Filled.Add, null, tint = FitnessStyle.textTertiary, modifier = Modifier.size(20.dp))
    }
}

// MARK: - Earlier workouts

private const val MONTH_DAY = "MMMMd"
private const val WEEKDAY = "EEEMMMd"

private fun dayOf(ts: Long) = Instant.ofEpochSecond(ts).atZone(ZoneId.systemDefault()).toLocalDate()

/** "Last workout on September 14" with what was lifted then. [past] is null while it is read. */
@Composable
internal fun LiftPreviousSheet(loaded: Boolean, past: LiftPast?, onDismiss: () -> Unit) {
    FitnessSheet(
        title = if (!loaded) "" else if (past == null) uiString(R.string.lift_previous_none) else uiString(R.string.lift_previous_title, formatDay(dayOf(past.startTs), MONTH_DAY)),
        onDismiss = onDismiss, color = FitnessStyle.sheetPlain,
    ) {
        if (past != null) {
            LiftTable(past.sets.map { LiftTableRow(it.isWarmup, it.weightKg, it.reps) }, rest = false)
        } else {
            BlankTable()
        }
        LiftPill(uiString(R.string.lift_done), Modifier.fillMaxWidth().padding(top = Metrics.space24), solid = true, onClick = onDismiss)
    }
}

/** A small empty table, where there is nothing to show yet. */
@Composable
private fun BlankTable() {
    Box(Modifier.fillMaxWidth().padding(vertical = Metrics.space16), contentAlignment = Alignment.Center) {
        val shape = RoundedCornerShape(Metrics.space10)
        Column(
            verticalArrangement = Arrangement.spacedBy(Metrics.space10),
            modifier = Modifier.lift(shape).clip(shape).background(FitnessStyle.card).padding(Metrics.space16),
        ) {
            repeat(4) { i ->
                Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space12), verticalAlignment = Alignment.CenterVertically) {
                    Text((i + 1).toString(), style = NoopType.number(10f), color = FitnessStyle.restDay)
                    repeat(2) { Box(Modifier.size(42.dp, 8.dp).clip(RoundedCornerShape(4.dp)).background(FitnessStyle.controlFill)) }
                }
            }
        }
    }
}

/** An exercise's heaviest set of each session as a line, and those sessions under it. */
@Composable
internal fun LiftProgressionSheet(name: String, history: List<LiftPast>?, onDismiss: () -> Unit) {
    val units = UnitPrefs.system(LocalContext.current)
    FitnessSheet(title = name, onDismiss = onDismiss) {
        val tops = history.orEmpty().mapNotNull { past ->
            past.sets.filter { !it.isWarmup && it.weightKg != null }.maxByOrNull { it.weightKg ?: 0.0 }?.let { past to it }
        }
        when {
            history == null -> Spacer(Modifier.height(120.dp))
            history.isEmpty() -> {
                Text(uiString(R.string.lift_previous_none), style = NoopType.subhead, color = FitnessStyle.textSecondary, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
                BlankTable()
            }
            else -> {
                if (tops.size > 1) {
                    FitnessCard(Modifier.fillMaxWidth()) {
                        Text(uiString(R.string.lift_heaviest), style = NoopType.subhead, color = FitnessStyle.textSecondary)
                        TrendLine(
                            tops.reversed().map { it.second.weightKg ?: 0.0 }, FitnessStyle.stepStart, FitnessStyle.stepEnd,
                            Modifier.fillMaxWidth().height(110.dp).padding(top = Metrics.space8),
                        )
                    }
                }
                history.take(20).forEach { past ->
                    FitnessCard(Modifier.fillMaxWidth()) {
                        Text(formatDay(dayOf(past.startTs), WEEKDAY), style = NoopType.subhead.copy(fontWeight = FontWeight.SemiBold), color = FitnessStyle.textPrimary)
                        val unit = UnitFormatter.massUnit(units)
                        Text(
                            past.sets.filter { !it.isWarmup }.joinToString("   ") { "${weightText(it.weightKg, units)} $unit × ${it.reps ?: "—"}" },
                            style = NoopType.number(15f, FontWeight.Medium), color = FitnessStyle.textSecondary, modifier = Modifier.padding(top = Metrics.space4),
                        )
                    }
                }
            }
        }
        LiftPill(uiString(R.string.lift_done), Modifier.fillMaxWidth().padding(top = Metrics.space12), solid = true, onClick = onDismiss)
    }
}

/** What each set of a template will show, from the same rules the running workout uses. */
internal fun readyRows(preview: LiftSessionEngine, last: Map<String, Map<Int, com.noop.lift.LiftSetCarry>>): List<List<LiftTableRow>> =
    preview.plan.mapIndexed { i, line: LiftPlanItem ->
        val timed = line.restSec > 0 || line.setPlan.any { (it.restSec ?: 0) > 0 }
        preview.slots(i).map { slot ->
            val values = preview.values(slot, last[line.exercise].orEmpty())
            LiftTableRow(line.planned(slot.setIndex)?.isWarmup ?: false, values.weightKg, values.reps, if (timed) LiftFormat.rest(line.plannedRest(slot.setIndex)) else null)
        }
    }
