package com.noop.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.noop.R
import com.noop.analytics.ExerciseLibrary
import com.noop.analytics.WorkoutLabels
import com.noop.analytics.WorkoutTimeline
import com.noop.testcentre.GroundTruthCollector
import com.noop.testcentre.ImuSessionFileStore
import java.text.DateFormat
import java.util.Date

// Labelling a recorded workout (Experimental workout motion). Your exercises lists the workouts recorded
// with motion; opening one shows its motion second by second, with the sets the detector found shaded.
// Tapping the strip selects the burst of movement under the finger and dragging selects any stretch.
// The selection is then labelled as an exercise with its reps, which is how a set the detector missed,
// such as push-ups, gets recorded, or as not an exercise, which is how a set found in walking about is
// struck off. Labels are what a personal model will later learn from. Twin of Swift `WorkoutLabeling.swift`.

/** The workouts recorded with motion, newest first, each opening its labelling screen. */
internal fun LazyListScope.recordedWorkoutsSection(
    recorded: List<GroundTruthCollector.SessionSummary>,
    onOpen: (GroundTruthCollector.SessionSummary) -> Unit,
) {
    item(key = "recorded-header") {
        Overline(stringResource(R.string.label_recorded_workouts), color = Palette.textSecondary,
            modifier = Modifier.padding(start = Metrics.screenPadding, top = Metrics.sectionGap, bottom = Metrics.space4))
    }
    if (recorded.isEmpty()) {
        item(key = "recorded-empty") {
            Text(stringResource(R.string.label_recorded_empty), style = NoopType.subhead,
                color = Palette.textSecondary, modifier = Modifier.padding(horizontal = Metrics.screenPadding))
        }
    }
    items(recorded, key = { "recorded-${it.id}" }) { session ->
        val whenText = remember(session.startedAtMs) {
            DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(session.startedAtMs))
        }
        Column(modifier = Modifier.fillMaxWidth().clickable { onOpen(session) }) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(horizontal = Metrics.screenPadding, vertical = Metrics.space8),
                verticalArrangement = Arrangement.spacedBy(Metrics.space4),
            ) {
                Text(whenText, style = NoopType.body, color = Palette.textPrimary)
                Text(session.comment.removePrefix(WorkoutMotionRecorder.COMMENT_PREFIX), style = NoopType.footnote,
                    color = Palette.textSecondary)
            }
            HorizontalDivider(color = Palette.hairline, modifier = Modifier.padding(start = Metrics.screenPadding))
        }
    }
}

/** One recorded workout: its motion strip, the sets found in it, and the user's labels on it. */
@Composable
fun WorkoutLabelDialog(session: GroundTruthCollector.SessionSummary, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val library = remember { ExerciseLibraryStore.from(context) }
    val entries by library.entries.collectAsState()
    val allLabels by library.labels.collectAsState()
    val startMs = session.startedAtMs
    val endMs = maxOf(session.endedAtMs ?: startMs, startMs + 1_000)
    val strip = remember(session.id) { ImuSessionFileStore(context).motionStrip(session.id, startMs / 1_000, endMs / 1_000) }
    val found = entries.filter { it.sessionId == session.id }.sortedBy { it.startMs }
    val labels = WorkoutLabels.inSession(session.id, allLabels)
    var selection by remember { mutableStateOf<Pair<Long, Long>?>(null) }
    var labelling by remember { mutableStateOf(false) }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(modifier = Modifier.fillMaxSize(), color = Palette.surfaceBase) {
            Column(modifier = Modifier.fillMaxSize().statusBarsPadding()) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = Metrics.space8),
                ) {
                    Text(stringResource(R.string.label_title), style = NoopType.headline, color = Palette.textPrimary,
                        modifier = Modifier.weight(1f).padding(start = Metrics.space8))
                    TextButton(onClick = onDismiss) {
                        Text(stringResource(R.string.exercise_done), style = NoopType.body, color = Palette.accent)
                    }
                }
                LazyColumn(modifier = Modifier.fillMaxSize()) {
                    item(key = "strip") {
                        Column(
                            modifier = Modifier.padding(horizontal = Metrics.screenPadding, vertical = Metrics.space8),
                            verticalArrangement = Arrangement.spacedBy(Metrics.space8),
                        ) {
                            MotionStrip(strip.first, strip.second, found, labels, startMs, endMs, selection) { selection = it }
                            Text(stringResource(R.string.label_strip_hint), style = NoopType.footnote, color = Palette.textTertiary)
                            SelectionControls(
                                selection = selection,
                                onClear = { selection = null },
                                onExercise = { labelling = true },
                                onNotExercise = {
                                    selection?.let { (a, b) -> library.label(session.id, a, b, null, 0) }
                                    selection = null
                                },
                            )
                        }
                    }
                    item(key = "found-header") { SectionHeader(R.string.label_found_header) }
                    if (found.isEmpty()) item(key = "found-empty") { EmptyLine(R.string.label_found_empty) }
                    items(found, key = { "found-${it.id}" }) { set ->
                        FoundSetRow(set, library, WorkoutLabels.covering(session.id, set.startMs, set.endMs, labels)) {
                            selection = set.startMs to set.endMs
                        }
                    }
                    item(key = "mine-header") { SectionHeader(R.string.label_mine_header) }
                    if (labels.isEmpty()) item(key = "mine-empty") { EmptyLine(R.string.label_mine_empty) }
                    items(labels, key = { "label-${it.id}" }) { label -> LabelRow(label, library) { library.removeLabel(label.id) } }
                }
            }
        }
    }

    val picked = selection
    if (labelling && picked != null) {
        val covered = found.firstOrNull { minOf(it.endMs, picked.second) - maxOf(it.startMs, picked.first) > 0 }
        LabelSetDialog(
            library = library,
            defaultReps = covered?.reps ?: 10,
            onDismiss = { labelling = false },
            onSave = { exerciseId, reps ->
                library.label(session.id, picked.first, picked.second, exerciseId, reps)
                labelling = false
                selection = null
            },
        )
    }
}

@Composable
private fun SectionHeader(title: Int) {
    Overline(stringResource(title), color = Palette.textSecondary,
        modifier = Modifier.padding(start = Metrics.screenPadding, top = Metrics.sectionGap, bottom = Metrics.space4))
}

@Composable
private fun EmptyLine(text: Int) {
    Text(stringResource(text), style = NoopType.subhead, color = Palette.textSecondary,
        modifier = Modifier.padding(horizontal = Metrics.screenPadding))
}

/** Swings above this fill the strip. */
private const val FULL_SCALE_G = 1.5

/**
 * The workout's motion, one bar a second, with found sets shaded behind it, labels as a band along the
 * bottom, and the selection on top. A tap selects the burst under the finger; a drag selects any stretch.
 */
@Composable
private fun MotionStrip(
    seconds: LongArray,
    swings: DoubleArray,
    found: List<ExerciseLibrary.Entry>,
    labels: List<WorkoutLabels.Label>,
    startMs: Long,
    endMs: Long,
    selection: Pair<Long, Long>?,
    onSelect: (Pair<Long, Long>) -> Unit,
) {
    val select by rememberUpdatedState(onSelect)
    val description = stringResource(R.string.label_strip_description)
    val foundColor = Palette.accent.copy(alpha = 0.16f)
    val barColor = Palette.textSecondary
    val exerciseColor = Palette.statusPositive
    val otherColor = Palette.textTertiary
    val selectionFill = Palette.accent.copy(alpha = 0.28f)
    val selectionEdge = Palette.accent
    val span = (endMs - startMs).coerceAtLeast(1)
    fun msAt(x: Float, width: Float): Long = startMs + ((x.coerceIn(0f, width) / width.coerceAtLeast(1f)) * span).toLong()

    Canvas(
        modifier = Modifier.fillMaxWidth().height(120.dp)
            .semantics { contentDescription = description }
            .pointerInput(seconds, swings, startMs, endMs) {
                detectTapGestures { offset ->
                    val ts = msAt(offset.x, size.width.toFloat()) / 1_000
                    select(WorkoutTimeline.span(ts, seconds, swings))
                }
            }
            .pointerInput(startMs, endMs) {
                var from = 0L
                detectHorizontalDragGestures(
                    onDragStart = { offset -> from = msAt(offset.x, size.width.toFloat()) },
                ) { change, _ ->
                    val to = msAt(change.position.x, size.width.toFloat())
                    select(minOf(from, to) to maxOf(from, to))
                }
            },
    ) {
        val band = 6.dp.toPx()
        val barsHeight = size.height - band - 2.dp.toPx()
        fun x(atMs: Long): Float = (atMs - startMs).toFloat() / span * size.width
        fun box(a: Long, b: Long, top: Float, height: Float): Pair<Offset, Size> {
            val left = x(a)
            return Offset(left, top) to Size(maxOf(x(b) - left, 1f), height)
        }
        for (set in found) {
            val (o, s) = box(set.startMs, set.endMs, 0f, barsHeight)
            drawRect(foundColor, o, s)
        }
        val barWidth = maxOf(1f, size.width / ((endMs - startMs) / 1_000).coerceAtLeast(1))
        for (i in seconds.indices) {
            val h = (minOf(swings[i], FULL_SCALE_G) / FULL_SCALE_G).toFloat() * barsHeight
            drawRect(barColor, Offset(x(seconds[i] * 1_000), barsHeight - h), Size(barWidth, h))
        }
        for (label in labels) {
            val (o, s) = box(label.startMs, label.endMs, size.height - band, band)
            drawRect(if (label.isExercise) exerciseColor else otherColor, o, s)
        }
        selection?.let { (a, b) ->
            val (o, s) = box(a, b, 0f, size.height)
            drawRect(selectionFill, o, s)
            drawRect(selectionEdge, o, s, style = Stroke(width = 1.dp.toPx()))
        }
    }
}

@Composable
private fun SelectionControls(
    selection: Pair<Long, Long>?,
    onClear: () -> Unit,
    onExercise: () -> Unit,
    onNotExercise: () -> Unit,
) {
    if (selection == null) {
        Text(stringResource(R.string.label_nothing_selected), style = NoopType.subhead, color = Palette.textTertiary)
        return
    }
    val format = remember { DateFormat.getTimeInstance(DateFormat.MEDIUM) }
    Column(verticalArrangement = Arrangement.spacedBy(Metrics.space8)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Row(modifier = Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(Metrics.space4)) {
                Text(format.format(Date(selection.first)), style = NoopType.subhead, color = Palette.textPrimary)
                Text("–", style = NoopType.subhead, color = Palette.textPrimary)
                Text(format.format(Date(selection.second)), style = NoopType.subhead, color = Palette.textPrimary)
            }
            TextButton(onClick = onClear) {
                Text(stringResource(R.string.label_clear), style = NoopType.body, color = Palette.textSecondary)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(Metrics.space8)) {
            Button(onClick = onExercise, colors = ButtonDefaults.buttonColors(containerColor = Palette.accent)) {
                Text(stringResource(R.string.label_as_exercise), style = NoopType.body)
            }
            OutlinedButton(onClick = onNotExercise) {
                Text(stringResource(R.string.label_not_exercise), style = NoopType.body, color = Palette.textSecondary)
            }
        }
    }
}

/** A set the detector found: when, how many reps, and what it is now known as. */
@Composable
private fun FoundSetRow(set: ExerciseLibrary.Entry, library: ExerciseLibraryStore, label: WorkoutLabels.Label?, onClick: () -> Unit) {
    val time = remember(set.startMs) { DateFormat.getTimeInstance(DateFormat.MEDIUM).format(Date(set.startMs)) }
    val status = when {
        label != null && !label.isExercise -> stringResource(R.string.label_not_exercise)
        (label?.exerciseId ?: set.exerciseId) != null -> library.nameOf((label?.exerciseId ?: set.exerciseId)!!)
        else -> stringResource(R.string.label_no_name)
    }
    Column(modifier = Modifier.fillMaxWidth().clickable(onClick = onClick)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.fillMaxWidth().padding(horizontal = Metrics.screenPadding, vertical = Metrics.space8),
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Metrics.space4)) {
                Text(time, style = NoopType.body, color = Palette.textPrimary)
                Text(status, style = NoopType.footnote, color = Palette.textSecondary)
            }
            Text(pluralStringResource(R.plurals.exercise_reps_count, set.reps, set.reps),
                style = NoopType.subhead, color = Palette.textSecondary)
        }
        HorizontalDivider(color = Palette.hairline, modifier = Modifier.padding(start = Metrics.screenPadding))
    }
}

/** A label: what the user said the stretch was, when, and its reps, with a delete button. */
@Composable
private fun LabelRow(label: WorkoutLabels.Label, library: ExerciseLibraryStore, onDelete: () -> Unit) {
    val time = remember(label.startMs) { DateFormat.getTimeInstance(DateFormat.MEDIUM).format(Date(label.startMs)) }
    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.fillMaxWidth().padding(start = Metrics.screenPadding, end = Metrics.space4),
        ) {
            Column(modifier = Modifier.weight(1f).padding(vertical = Metrics.space8),
                verticalArrangement = Arrangement.spacedBy(Metrics.space4)) {
                Text(label.exerciseId?.let { library.nameOf(it) } ?: stringResource(R.string.label_not_exercise),
                    style = NoopType.body, color = Palette.textPrimary)
                Text(time, style = NoopType.footnote, color = Palette.textSecondary)
            }
            if (label.isExercise) {
                Text(pluralStringResource(R.plurals.exercise_reps_count, label.reps, label.reps),
                    style = NoopType.subhead, color = Palette.textSecondary)
            }
            Spacer(Modifier.width(Metrics.space4))
            IconButton(onClick = onDelete) {
                Icon(Icons.Filled.Delete, contentDescription = stringResource(R.string.label_delete), tint = Palette.textTertiary)
            }
        }
        HorizontalDivider(color = Palette.hairline, modifier = Modifier.padding(start = Metrics.screenPadding))
    }
}

/** Label the selected stretch as an exercise: which one, and how many reps. */
@Composable
private fun LabelSetDialog(
    library: ExerciseLibraryStore,
    defaultReps: Int,
    onDismiss: () -> Unit,
    onSave: (String, Int) -> Unit,
) {
    var exerciseId by remember { mutableStateOf<String?>(null) }
    var reps by remember { mutableIntStateOf(defaultReps.coerceIn(1, WorkoutLabels.MAXIMUM_REPS)) }
    var picking by remember { mutableStateOf(false) }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = Palette.surfaceOverlay,
        title = { Text(stringResource(R.string.label_as_exercise), style = NoopType.title2, color = Palette.textPrimary) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(Metrics.space12)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth().clickable { picking = true }.padding(vertical = Metrics.space8),
                ) {
                    Text(stringResource(R.string.label_exercise), style = NoopType.body, color = Palette.textPrimary,
                        modifier = Modifier.weight(1f))
                    Text(exerciseId?.let { library.nameOf(it) } ?: stringResource(R.string.label_choose),
                        style = NoopType.body, color = if (exerciseId == null) Palette.accent else Palette.textSecondary)
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(pluralStringResource(R.plurals.exercise_reps_count, reps, reps), style = NoopType.body,
                        color = Palette.textPrimary, modifier = Modifier.weight(1f))
                    IconButton(onClick = { reps = (reps - 1).coerceAtLeast(1) }) {
                        Icon(Icons.Filled.Remove, contentDescription = stringResource(R.string.label_fewer_reps), tint = Palette.accent)
                    }
                    IconButton(onClick = { reps = (reps + 1).coerceAtMost(WorkoutLabels.MAXIMUM_REPS) }) {
                        Icon(Icons.Filled.Add, contentDescription = stringResource(R.string.label_more_reps), tint = Palette.accent)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(enabled = exerciseId != null, onClick = { exerciseId?.let { onSave(it, reps) } }) {
                Text(stringResource(R.string.label_save), style = NoopType.body,
                    color = if (exerciseId != null) Palette.accent else Palette.textTertiary)
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(stringResource(R.string.exercise_cancel), style = NoopType.body, color = Palette.textSecondary)
            }
        },
    )

    if (picking) {
        ExercisePickerDialog(entryId = null, onDismiss = { picking = false }, onChoose = { exerciseId = it })
    }
}
