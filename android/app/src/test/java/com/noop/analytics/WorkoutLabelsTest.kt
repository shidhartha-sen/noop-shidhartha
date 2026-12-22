package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Pins [WorkoutLabels] to the Swift twin: the same edit trace, and each side reads the other's file. */
class WorkoutLabelsTest {
    private fun label(id: String, session: String, start: Long, end: Long, exercise: String?, reps: Int) =
        WorkoutLabels.Label(id, session, start, end, exercise, reps, 100)

    private fun line(labels: List<WorkoutLabels.Label>) =
        labels.joinToString(" ") { "${it.id}:${it.sessionId}:${it.startMs}-${it.endMs}:${it.exerciseId ?: "-"}:${it.reps}" }

    private fun covering(start: Long, end: Long, labels: List<WorkoutLabels.Label>) =
        WorkoutLabels.covering("s1", start, end, labels)?.id ?: "none"

    @Test fun editsMatchSwiftOracle() {
        val lines = ArrayList<String>()
        var labels = emptyList<WorkoutLabels.Label>()
        labels = WorkoutLabels.adding(label("b", "s1", 20_000, 30_000, "pushups", 10), labels)
        labels = WorkoutLabels.adding(label("a", "s1", 0, 10_000, null, 7), labels)
        labels = WorkoutLabels.adding(label("c", "s2", 5_000, 25_000, "squat", 8), labels)
        lines += "three " + line(labels)
        labels = WorkoutLabels.adding(label("d", "s1", 8_000, 22_000, "barbell-curl", 12), labels)
        lines += "overlap " + line(labels)
        labels = WorkoutLabels.adding(label("e", "s1", 30_000, 40_000, "pushups", 9), labels)
        lines += "touching " + line(labels)
        labels = WorkoutLabels.adding(label("f", "s1", 50_000, 50_000, "pushups", 9), labels)
        labels = WorkoutLabels.adding(label("g", "s1", 50_000, 60_000, "pushups", 1_000), labels)
        lines += "refused " + line(labels)
        labels = WorkoutLabels.adding(label("e", "s1", 31_000, 39_000, "pushups", 10), labels)
        lines += "replaced " + line(labels)
        lines += "session " + line(WorkoutLabels.inSession("s1", labels))
        lines += "cover " + listOf(covering(8_000, 22_000, labels), covering(20_000, 34_000, labels),
            covering(28_000, 40_000, labels), covering(0, 5_000, labels), covering(36_000, 50_000, labels)).joinToString(",")
        labels = WorkoutLabels.removing("d", labels)
        lines += "removed " + line(labels)
        labels = WorkoutLabels.removingSession("s1", labels)
        lines += "dropped " + line(labels)
        assertEquals(EXPECTED, lines.joinToString("\n"))
    }

    @Test fun notAnExerciseCarriesNoReps() {
        assertEquals(listOf(0), WorkoutLabels.adding(label("x", "s", 0, 1, null, 12), emptyList()).map { it.reps })
        assertEquals(listOf(0), WorkoutLabels.adding(label("x", "s", 0, 1, "pushups", -3), emptyList()).map { it.reps })
        assertFalse(label("x", "s", 0, 1, null, 0).isExercise)
    }

    @Test fun readsWhatSwiftWritesAndWritesTheSameBytes() {
        val read = WorkoutLabels.decode(SWIFT_FILE)
        assertEquals(listOf(label("a", "s", 1_000, 2_000, null, 0), label("b", "s", 3_000, 9_000, "pushups", 10)), read)
        assertEquals(SWIFT_FILE, WorkoutLabels.encode(read))
        assertEquals(read, WorkoutLabels.decode(ANDROID_FILE))
    }

    @Test fun damagedFileIsEmpty() {
        assertTrue(WorkoutLabels.decode("not json").isEmpty())
    }

    private companion object {
        const val ANDROID_FILE = """{"version":1,"labels":[{"id":"b","sessionId":"s","startMs":3000,"endMs":9000,"exerciseId":"pushups","reps":10,"createdAt":100},{"id":"a","sessionId":"s","startMs":1000,"endMs":2000,"reps":0,"createdAt":100},{"id":"z","sessionId":"s","startMs":5,"endMs":5,"reps":0,"createdAt":100}]}"""
        const val SWIFT_FILE = """{"labels":[{"createdAt":100,"endMs":2000,"id":"a","reps":0,"sessionId":"s","startMs":1000},{"createdAt":100,"endMs":9000,"exerciseId":"pushups","id":"b","reps":10,"sessionId":"s","startMs":3000}],"version":1}"""
        val EXPECTED = """
three a:s1:0-10000:-:0 b:s1:20000-30000:pushups:10 c:s2:5000-25000:squat:8
overlap d:s1:8000-22000:barbell-curl:12 c:s2:5000-25000:squat:8
touching d:s1:8000-22000:barbell-curl:12 e:s1:30000-40000:pushups:9 c:s2:5000-25000:squat:8
refused d:s1:8000-22000:barbell-curl:12 e:s1:30000-40000:pushups:9 c:s2:5000-25000:squat:8
replaced d:s1:8000-22000:barbell-curl:12 e:s1:31000-39000:pushups:10 c:s2:5000-25000:squat:8
session d:s1:8000-22000:barbell-curl:12 e:s1:31000-39000:pushups:10
cover d,none,e,none,none
removed e:s1:31000-39000:pushups:10 c:s2:5000-25000:squat:8
dropped c:s2:5000-25000:squat:8
        """.trimIndent()
    }
}
