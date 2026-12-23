package com.noop.ui

import com.noop.analytics.WorkoutLabels
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files

/** Labels persist across a reload, ride the export, and go with the workout they belong to. */
class ExerciseLibraryStoreLabelsTest {
    @Test fun labelsPersistExportAndGoWithTheirWorkout() {
        val dir = Files.createTempDirectory("labels").toFile()
        val store = ExerciseLibraryStore(dir, "[]")
        store.label("s1", 1_000, 9_000, "pushups", 10)
        store.label("s1", 20_000, 25_000, null, 4)
        store.label("s2", 1_000, 2_000, "squat", 8)

        val reloaded = ExerciseLibraryStore(dir, "[]")
        val s1 = reloaded.labelsIn("s1")
        assertEquals(listOf("pushups" to 10, null to 0), s1.map { it.exerciseId to it.reps })
        assertEquals(s1, WorkoutLabels.decode(reloaded.labelsExport("s1")))

        reloaded.removeSession("s1")
        assertTrue(ExerciseLibraryStore(dir, "[]").labelsIn("s1").isEmpty())
        assertEquals(1, ExerciseLibraryStore(dir, "[]").labelsIn("s2").size)

        reloaded.removeLabel(reloaded.labelsIn("s2").single().id)
        assertNull(ExerciseLibraryStore(dir, "[]").labelsIn("s2").firstOrNull())
        dir.deleteRecursively()
    }
}
