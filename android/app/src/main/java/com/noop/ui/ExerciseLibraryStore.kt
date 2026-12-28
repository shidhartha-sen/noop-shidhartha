package com.noop.ui

import android.content.Context
import com.noop.analytics.ExerciseCatalog
import com.noop.analytics.ExerciseLibrary
import com.noop.analytics.ExerciseMatcher
import com.noop.analytics.WorkoutLabels
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.File

/**
 * The on-device file behind [ExerciseLibrary]: every set the workout-motion detector finished, with its
 * fingerprint, named or waiting to be named, plus the bundled exercise catalog the names come from, and
 * the user's [WorkoutLabels] on recorded workouts. Experimental, behind the workout-motion toggle. Twin of Swift `ExerciseLibraryStore`.
 */
class ExerciseLibraryStore internal constructor(directory: File, catalogJson: String) {
    private val file = File(directory, "exercise-library.json")
    private val _entries = MutableStateFlow(if (file.isFile) ExerciseLibrary.decode(file.readText()) else emptyList())
    val entries: StateFlow<List<ExerciseLibrary.Entry>> = _entries.asStateFlow()
    private val labelsFile = File(directory, "workout-labels.json")
    private val _labels = MutableStateFlow(if (labelsFile.isFile) WorkoutLabels.decode(labelsFile.readText()) else emptyList())
    /** What the user said happened in recorded workouts: missed sets and stretches that were not exercise. */
    val labels: StateFlow<List<WorkoutLabels.Label>> = _labels.asStateFlow()
    val catalog: List<ExerciseCatalog.Entry> = ExerciseCatalog.parse(catalogJson)
    private val catalogById = catalog.associateBy { it.id }

    /** The display name for a catalog id; the id itself if the catalog no longer has it. */
    fun nameOf(exerciseId: String): String = catalogById[exerciseId]?.name ?: exerciseId

    fun entry(id: String): ExerciseLibrary.Entry? = _entries.value.firstOrNull { it.id == id }

    /** Whether the user has named any set, so there is something to recognise a new set by. */
    val hasNamedExercises: Boolean get() = _entries.value.any { it.isUserNamed }

    /** Unnamed sets still worth naming here. One past the fingerprint limit is named from its workout. */
    fun pending(): List<ExerciseLibrary.Entry> = _entries.value.filter { it.exerciseId == null && it.vector.isNotEmpty() }

    /** Best guess for a fingerprint from the sets named so far. */
    fun match(vector: DoubleArray): ExerciseMatcher.Match? =
        ExerciseMatcher.match(vector, ExerciseLibrary.examples(_entries.value))

    /** The picker's list: best guesses first when there is a set to guess for and nothing typed, then what
     *  was named most recently, then everything by name. */
    fun search(query: String, guessFor: DoubleArray?): List<ExerciseCatalog.Entry> {
        var recent = ExerciseLibrary.recentExerciseIds(_entries.value)
        if (guessFor != null && query.isBlank()) {
            val guesses = ExerciseMatcher.ranked(guessFor, ExerciseLibrary.examples(_entries.value)).take(3).map { it.exerciseId }
            recent = guesses + recent.filter { it !in guesses }
        }
        return ExerciseCatalog.search(query, catalog, recent)
    }

    fun add(entry: ExerciseLibrary.Entry) = commit(ExerciseLibrary.adding(entry, _entries.value))

    fun name(id: String, exerciseId: String?) =
        commit(ExerciseLibrary.naming(id, exerciseId, System.currentTimeMillis() / 1000, _entries.value))

    fun remove(id: String) = commit(ExerciseLibrary.removing(id, _entries.value))

    /** Drop every set and label from one raw-data session, when the workout it belonged to is deleted. */
    fun removeSession(sessionId: String) {
        commit(_entries.value.filter { it.sessionId != sessionId })
        commitLabels(WorkoutLabels.removingSession(sessionId, _labels.value))
    }

    /** One workout's labels, earliest first. */
    fun labelsIn(sessionId: String): List<WorkoutLabels.Label> = WorkoutLabels.inSession(sessionId, _labels.value)

    /** Label a stretch of a workout: an exercise with its reps, or [exerciseId] null for not an exercise.
     *  Replaces whatever label it overlaps. A set the detector found that the new label covers takes its
     *  answer: named for an exercise, or dropped when it was not an exercise. A set the user
     *  already named keeps its name. */
    fun label(sessionId: String, startMs: Long, endMs: Long, exerciseId: String?, reps: Int) {
        val added = WorkoutLabels.Label(java.util.UUID.randomUUID().toString().uppercase(), sessionId, startMs, endMs,
            exerciseId, reps, System.currentTimeMillis() / 1000)
        commitLabels(WorkoutLabels.adding(added, _labels.value))
        for (found in _entries.value.filter { it.sessionId == sessionId }) {
            if (WorkoutLabels.covering(sessionId, found.startMs, found.endMs, _labels.value)?.id != added.id) continue
            if (exerciseId != null) name(found.id, exerciseId) else if (!found.isUserNamed) remove(found.id)
        }
    }

    fun removeLabel(id: String) = commitLabels(WorkoutLabels.removing(id, _labels.value))

    /** The `labels.json` a workout's raw-data export carries. */
    fun labelsExport(sessionId: String): String = WorkoutLabels.encode(labelsIn(sessionId))

    fun accuracy(): ExerciseMatcher.Accuracy = ExerciseMatcher.leaveOneOut(ExerciseLibrary.examples(_entries.value))

    @Synchronized
    private fun commitLabels(next: List<WorkoutLabels.Label>) {
        _labels.value = next
        val staged = File(labelsFile.parentFile, ".${labelsFile.name}.tmp")
        runCatching {
            staged.writeText(WorkoutLabels.encode(next))
            if (!staged.renameTo(labelsFile)) { labelsFile.delete(); staged.renameTo(labelsFile) }
        }
    }

    @Synchronized
    private fun commit(next: List<ExerciseLibrary.Entry>) {
        _entries.value = next
        val staged = File(file.parentFile, ".${file.name}.tmp")
        runCatching {
            staged.writeText(ExerciseLibrary.encode(next))
            if (!staged.renameTo(file)) { file.delete(); staged.renameTo(file) }
        }
    }

    companion object {
        @Volatile private var instance: ExerciseLibraryStore? = null

        fun from(context: Context): ExerciseLibraryStore = instance ?: synchronized(this) {
            instance ?: run {
                val app = context.applicationContext
                val dir = File(app.filesDir, "workout-motion").apply { mkdirs() }
                val json = runCatching { app.assets.open("exercise_catalog.json").bufferedReader().use { it.readText() } }
                    .getOrDefault("[]")
                ExerciseLibraryStore(dir, json).also { instance = it }
            }
        }
    }
}
