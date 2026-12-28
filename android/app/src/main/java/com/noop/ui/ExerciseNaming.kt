package com.noop.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.noop.R
import com.noop.analytics.ExerciseCatalog
import com.noop.analytics.ExerciseLibrary
import com.noop.analytics.ExerciseMatcher
import java.text.DateFormat
import java.util.Date
import java.util.Locale

// Naming detected sets (Experimental workout motion). A finished set on the Tracking workout card, or one
// waiting in Your exercises, opens [ExercisePickerDialog]: a searchable list of the bundled exercise names
// with the matcher's best guesses on top. Picking one asks for a confirmation first, because every named
// set teaches the matcher, and a wrong name teaches it wrong. Twin of Swift `ExerciseNaming.swift`.

/** Pick the exercise a detected set was. [entryId] is its [ExerciseLibraryStore] entry. With [onChoose]
 *  set the pick is handed back instead, for labelling a stretch the detector never made a set of. */
@Composable
fun ExercisePickerDialog(entryId: String?, onDismiss: () -> Unit, onChoose: ((String) -> Unit)? = null) {
    val context = LocalContext.current
    val library = remember { ExerciseLibraryStore.from(context) }
    val entries by library.entries.collectAsState()
    val entry = entries.firstOrNull { it.id == entryId }
    var query by remember { mutableStateOf("") }
    var chosen by remember { mutableStateOf<ExerciseCatalog.Entry?>(null) }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(modifier = Modifier.fillMaxSize(), color = Palette.surfaceBase) {
            Column(modifier = Modifier.fillMaxSize().statusBarsPadding()) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = Metrics.space8),
                ) {
                    TextButton(onClick = onDismiss) {
                        Text(stringResource(R.string.exercise_cancel), style = NoopType.body, color = Palette.accent)
                    }
                    Text(
                        stringResource(R.string.exercise_pick_title),
                        style = NoopType.headline, color = Palette.textPrimary,
                        modifier = Modifier.weight(1f),
                    )
                    if (entryId != null && entry?.exerciseId != null) {
                        TextButton(onClick = { library.name(entryId, null); onDismiss() }) {
                            Text(stringResource(R.string.exercise_clear_name), style = NoopType.body, color = Palette.statusCritical)
                        }
                    }
                }
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    singleLine = true,
                    leadingIcon = { Icon(Icons.Filled.Search, contentDescription = null, tint = Palette.textTertiary) },
                    placeholder = { Text(stringResource(R.string.exercise_search_hint), style = NoopType.body, color = Palette.textTertiary) },
                    modifier = Modifier.fillMaxWidth().padding(horizontal = Metrics.screenPadding, vertical = Metrics.space8),
                )
                LazyColumn(modifier = Modifier.fillMaxSize()) {
                    if (query.isBlank()) {
                        val guesses = entry?.takeIf { it.vector.isNotEmpty() }?.let { e ->
                            val examples = ExerciseLibrary.examples(entries.filter { it.id != entryId })
                            ExerciseMatcher.ranked(e.vector, examples).take(3).mapNotNull { r -> library.catalog.firstOrNull { it.id == r.exerciseId } }
                        } ?: emptyList()
                        val guessIds = guesses.map { it.id }.toSet()
                        val recent = ExerciseLibrary.recentExerciseIds(entries).filter { it !in guessIds }.take(5)
                            .mapNotNull { id -> library.catalog.firstOrNull { it.id == id } }
                        if (guesses.isNotEmpty()) catalogSection(R.string.exercise_section_suggested, guesses, entry?.exerciseId) { chosen = it }
                        if (recent.isNotEmpty()) catalogSection(R.string.exercise_section_recent, recent, entry?.exerciseId) { chosen = it }
                        catalogSection(R.string.exercise_section_all, library.catalog, entry?.exerciseId) { chosen = it }
                    } else {
                        val results = library.search(query, null)
                        if (results.isEmpty()) {
                            item {
                                Text(
                                    stringResource(R.string.exercise_no_match, query),
                                    style = NoopType.subhead, color = Palette.textSecondary,
                                    modifier = Modifier.padding(Metrics.screenPadding),
                                )
                            }
                        }
                        items(results, key = { it.id }) { e ->
                            ExerciseCatalogRow(e, selected = entry?.exerciseId == e.id) { chosen = e }
                        }
                    }
                }
            }
        }
    }

    chosen?.let { pick ->
        AlertDialog(
            onDismissRequest = { chosen = null },
            containerColor = Palette.surfaceOverlay,
            title = { Text(stringResource(R.string.exercise_confirm_title, pick.name), style = NoopType.title2, color = Palette.textPrimary) },
            text = { Text(stringResource(R.string.exercise_confirm_body), style = NoopType.subhead, color = Palette.textSecondary) },
            confirmButton = {
                TextButton(onClick = {
                    if (onChoose != null) onChoose(pick.id) else if (entryId != null) library.name(entryId, pick.id)
                    chosen = null
                    onDismiss()
                }) { Text(stringResource(R.string.exercise_confirm_action), style = NoopType.body, color = Palette.accent) }
            },
            dismissButton = {
                TextButton(onClick = { chosen = null }) {
                    Text(stringResource(R.string.exercise_cancel), style = NoopType.body, color = Palette.textSecondary)
                }
            },
        )
    }
}

private fun LazyListScope.catalogSection(
    title: Int,
    rows: List<ExerciseCatalog.Entry>,
    selectedId: String?,
    onPick: (ExerciseCatalog.Entry) -> Unit,
) {
    item(key = "header-$title") {
        Overline(
            stringResource(title), color = Palette.textSecondary,
            modifier = Modifier.padding(start = Metrics.screenPadding, top = Metrics.sectionGap, bottom = Metrics.space4),
        )
    }
    items(rows, key = { "$title-${it.id}" }) { e -> ExerciseCatalogRow(e, selected = selectedId == e.id) { onPick(e) } }
}

/** One catalog exercise: its name, and the muscle and equipment it is filed under. */
@Composable
private fun ExerciseCatalogRow(entry: ExerciseCatalog.Entry, selected: Boolean, onClick: () -> Unit) {
    Column(modifier = Modifier.fillMaxWidth().clickable(onClick = onClick)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.fillMaxWidth().padding(horizontal = Metrics.screenPadding, vertical = Metrics.space8),
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Metrics.space4)) {
                Text(entry.name, style = NoopType.body, color = Palette.textPrimary)
                val tags = listOf(entry.muscle, entry.equipment).filter { it.isNotEmpty() }
                    .joinToString(" · ") { tag -> tag.split(" ").joinToString(" ") { w -> w.replaceFirstChar { it.titlecase(Locale.ROOT) } } }
                Text(tags, style = NoopType.footnote, color = Palette.textSecondary)
            }
            if (selected) {
                Icon(Icons.Filled.Check, contentDescription = stringResource(R.string.exercise_current_name), tint = Palette.accent)
            }
        }
        HorizontalDivider(color = Palette.hairline, modifier = Modifier.padding(start = Metrics.screenPadding))
    }
}

/**
 * Every set the app has kept: those waiting for a name, and the exercises named so far with how many sets
 * each has, plus how well the named sets name each other. Twin of Swift `ExerciseLibraryView`.
 */
@Composable
fun ExerciseLibraryDialog(onDismiss: () -> Unit) {
    val context = LocalContext.current
    val library = remember { ExerciseLibraryStore.from(context) }
    val entries by library.entries.collectAsState()
    var naming by remember { mutableStateOf<String?>(null) }
    var openExercise by remember { mutableStateOf<String?>(null) }
    var openWorkout by remember { mutableStateOf<com.noop.testcentre.GroundTruthCollector.SessionSummary?>(null) }
    val recorded = remember {
        com.noop.testcentre.GroundTruthCollector.from(context).sessions()
            .filter { !it.active && it.endedAtMs != null && it.comment.startsWith(WorkoutMotionRecorder.COMMENT_PREFIX) }
            .sortedByDescending { it.startedAtMs }
    }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(modifier = Modifier.fillMaxSize(), color = Palette.surfaceBase) {
            Column(modifier = Modifier.fillMaxSize().statusBarsPadding()) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = Metrics.space8),
                ) {
                    Text(
                        if (openExercise == null) stringResource(R.string.exercise_library_title) else library.nameOf(openExercise!!),
                        style = NoopType.headline, color = Palette.textPrimary,
                        modifier = Modifier.weight(1f).padding(start = Metrics.space8),
                    )
                    TextButton(onClick = { if (openExercise != null) openExercise = null else onDismiss() }) {
                        Text(stringResource(R.string.exercise_done), style = NoopType.body, color = Palette.accent)
                    }
                }
                val exercise = openExercise
                LazyColumn(modifier = Modifier.fillMaxSize()) {
                    if (exercise != null) {
                        val sets = entries.filter { it.exerciseId == exercise }.sortedByDescending { it.createdAt }
                        items(sets, key = { it.id }) { e ->
                            ExerciseSetRow(e, onClick = { naming = e.id }, onDelete = { library.remove(e.id) })
                        }
                    } else {
                        val accuracy = ExerciseMatcher.leaveOneOut(ExerciseLibrary.examples(entries))
                        item(key = "accuracy") {
                            Column(
                                modifier = Modifier.padding(horizontal = Metrics.screenPadding, vertical = Metrics.space8),
                                verticalArrangement = Arrangement.spacedBy(Metrics.space4),
                            ) {
                                Overline(stringResource(R.string.exercise_library_accuracy_header), color = Palette.textSecondary)
                                if (accuracy.total == 0) {
                                    Text(stringResource(R.string.exercise_library_accuracy_empty), style = NoopType.subhead, color = Palette.textSecondary)
                                } else {
                                    Text(stringResource(R.string.exercise_library_accuracy, accuracy.correct, accuracy.total),
                                        style = NoopType.subhead, color = Palette.textPrimary)
                                    Text(stringResource(R.string.exercise_library_sure, accuracy.confidentCorrect, accuracy.confident),
                                        style = NoopType.footnote, color = Palette.textSecondary)
                                    Text(stringResource(R.string.exercise_library_checked), style = NoopType.footnote, color = Palette.textTertiary)
                                }
                            }
                        }
                        val pending = entries.filter { it.exerciseId == null && it.vector.isNotEmpty() }.sortedByDescending { it.createdAt }
                        item(key = "pending-header") {
                            Overline(stringResource(R.string.exercise_library_pending), color = Palette.textSecondary,
                                modifier = Modifier.padding(start = Metrics.screenPadding, top = Metrics.sectionGap, bottom = Metrics.space4))
                        }
                        if (pending.isEmpty()) {
                            item(key = "pending-empty") {
                                Text(stringResource(R.string.exercise_library_pending_empty), style = NoopType.subhead,
                                    color = Palette.textSecondary, modifier = Modifier.padding(horizontal = Metrics.screenPadding))
                            }
                        }
                        items(pending, key = { it.id }) { e ->
                            ExerciseSetRow(e, onClick = { naming = e.id }, onDelete = { library.remove(e.id) })
                        }
                        item(key = "named-header") {
                            Overline(stringResource(R.string.exercise_library_named), color = Palette.textSecondary,
                                modifier = Modifier.padding(start = Metrics.screenPadding, top = Metrics.sectionGap, bottom = Metrics.space4))
                        }
                        val groups = entries.mapNotNull { it.exerciseId }.groupingBy { it }.eachCount().toList()
                            .sortedBy { library.nameOf(it.first).lowercase() }
                        items(groups, key = { "group-${it.first}" }) { (id, count) ->
                            Column(modifier = Modifier.fillMaxWidth().clickable { openExercise = id }) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    modifier = Modifier.fillMaxWidth().padding(horizontal = Metrics.screenPadding, vertical = Metrics.space8),
                                ) {
                                    Text(library.nameOf(id), style = NoopType.body, color = Palette.textPrimary, modifier = Modifier.weight(1f))
                                    Text(pluralStringResource(R.plurals.exercise_sets_count, count, count),
                                        style = NoopType.subhead, color = Palette.textSecondary)
                                }
                                HorizontalDivider(color = Palette.hairline, modifier = Modifier.padding(start = Metrics.screenPadding))
                            }
                        }
                        recordedWorkoutsSection(recorded) { openWorkout = it }
                    }
                }
            }
        }
    }

    naming?.let { id -> ExercisePickerDialog(entryId = id, onDismiss = { naming = null }) }
    openWorkout?.let { session -> WorkoutLabelDialog(session = session, onDismiss = { openWorkout = null }) }
}

/** One kept set: when it was and how many reps, with a delete button. */
@Composable
private fun ExerciseSetRow(entry: ExerciseLibrary.Entry, onClick: () -> Unit, onDelete: () -> Unit) {
    val whenText = remember(entry.createdAt) {
        DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(entry.createdAt * 1000))
    }
    Column(modifier = Modifier.fillMaxWidth().clickable(onClick = onClick)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.fillMaxWidth().padding(start = Metrics.screenPadding, end = Metrics.space4)
                .semantics(mergeDescendants = true) { },
        ) {
            Text(whenText, style = NoopType.body, color = Palette.textPrimary, modifier = Modifier.weight(1f))
            Text(pluralStringResource(R.plurals.exercise_reps_count, entry.reps, entry.reps),
                style = NoopType.subhead, color = Palette.textSecondary)
            Spacer(Modifier.width(Metrics.space4))
            IconButton(onClick = onDelete) {
                Icon(Icons.Filled.Delete, contentDescription = stringResource(R.string.exercise_delete_set), tint = Palette.textTertiary)
            }
        }
        HorizontalDivider(color = Palette.hairline, modifier = Modifier.padding(start = Metrics.screenPadding))
    }
}
