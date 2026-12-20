package com.noop.ui

import android.content.Context
import com.noop.analytics.ExerciseCatalog
import com.noop.analytics.ExerciseLibrary
import com.noop.analytics.ExerciseMatcher
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.File

/**
 * The on-device file behind [ExerciseLibrary]: every set the workout-motion detector finished, with its
 * fingerprint, named or waiting to be named, plus the bundled exercise catalog the names come from.
 * Experimental, behind the workout-motion toggle. Twin of Swift `ExerciseLibraryStore`.
 */
class ExerciseLibraryStore private constructor(directory: File, catalogJson: String) {
    private val file = File(directory, "exercise-library.json")
    private val _entries = MutableStateFlow(if (file.isFile) ExerciseLibrary.decode(file.readText()) else emptyList())
    val entries: StateFlow<List<ExerciseLibrary.Entry>> = _entries.asStateFlow()
    val catalog: List<ExerciseCatalog.Entry> = ExerciseCatalog.parse(catalogJson)
    private val catalogById = catalog.associateBy { it.id }

    /** The display name for a catalog id; the id itself if the catalog no longer has it. */
    fun nameOf(exerciseId: String): String = catalogById[exerciseId]?.name ?: exerciseId

    fun entry(id: String): ExerciseLibrary.Entry? = _entries.value.firstOrNull { it.id == id }

    /** Whether any set has been named, so there is something to recognise a new set by. */
    val hasNamedExercises: Boolean get() = _entries.value.any { it.exerciseId != null }

    fun pending(): List<ExerciseLibrary.Entry> = _entries.value.filter { it.exerciseId == null }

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

    /** Drop every set from one raw-data session, when the workout it belonged to is deleted. */
    fun removeSession(sessionId: String) = commit(_entries.value.filter { it.sessionId != sessionId })

    fun accuracy(): ExerciseMatcher.Accuracy = ExerciseMatcher.leaveOneOut(ExerciseLibrary.examples(_entries.value))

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
