package com.noop.analytics

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Pins [ExerciseLibrary] to the Swift twin: the same edit trace, and each side reads the other's file. */
class ExerciseLibraryTest {
    private fun entry(id: String, at: Long) = ExerciseLibrary.Entry(id, null, at, null, "s1", at * 1000,
        at * 1000 + 30_000, 10, doubleArrayOf(0.5, -0.25, 1e-5))

    /** The sets that still have a fingerprint. */
    private fun whole(lib: List<ExerciseLibrary.Entry>) = lib.filter { it.vector.isNotEmpty() }

    @Test fun editsMatchSwiftOracle() {
        val lines = ArrayList<String>()
        var lib = emptyList<ExerciseLibrary.Entry>()
        for (i in 0 until 210) lib = ExerciseLibrary.adding(entry("p%03d".format(i), 1000L + i), lib)
        lines += "pending ${whole(lib).size} first ${whole(lib).first().id}"
        for (i in 0 until 105) lib = ExerciseLibrary.naming("p%03d".format(100 + i), "barbell-curl", 5000L + i, lib)
        lib = ExerciseLibrary.naming("p010", "pushups", 9000, lib)
        lib = ExerciseLibrary.naming("p011", "squat", 8000, lib)
        lib = ExerciseLibrary.naming("p012", "pushups", 7000, lib)
        val named = whole(lib).filter { it.exerciseId == "barbell-curl" }
        lines += "curl ${named.size} oldest ${named.minOf { it.id }}"
        lines += "total ${whole(lib).size} examples ${ExerciseLibrary.examples(lib).size}"
        lines += "recent " + ExerciseLibrary.recentExerciseIds(lib).joinToString(",")
        lib = ExerciseLibrary.naming("p010", null, 9100, lib)
        lib = ExerciseLibrary.removing("p011", lib)
        lines += "after " + ExerciseLibrary.recentExerciseIds(lib).joinToString(",") + " total ${whole(lib).size}"
        assertEquals("only the removed set is gone", 209, lib.size)
        assertEquals(EXPECTED, lines.joinToString("\n"))
    }

    @Test fun aGuessedNameIsKeptButTeachesNothing() {
        var lib = ExerciseLibrary.adding(entry("g", 1000).copy(exerciseId = "squat"), emptyList())
        assertEquals("squat", lib.single().exerciseId)
        assertEquals("squat", ExerciseLibrary.decode(ExerciseLibrary.encode(lib)).single().exerciseId)
        assertTrue(ExerciseLibrary.examples(lib).isEmpty())
        assertTrue(ExerciseLibrary.recentExerciseIds(lib).isEmpty())

        lib = ExerciseLibrary.naming("g", "squat", 1100, lib)
        assertEquals(listOf("squat"), ExerciseLibrary.examples(lib).map { it.exerciseId })
    }

    @Test fun guessesNeverPushOutSetsTheUserNamed() {
        var lib = ExerciseLibrary.naming("mine", "squat", 1, ExerciseLibrary.adding(entry("mine", 1), emptyList()))
        for (i in 0 until 210) {
            lib = ExerciseLibrary.adding(entry("g%03d".format(i), 1000L + i).copy(exerciseId = "squat"), lib)
        }
        assertEquals(211, lib.size)
        assertEquals(201, whole(lib).size)
        assertEquals(1, ExerciseLibrary.examples(lib).size)
    }

    @Test fun aSetPastTheLimitKeepsItsPlaceInTheLog() {
        var lib = emptyList<ExerciseLibrary.Entry>()
        for (i in 0 until 201) lib = ExerciseLibrary.adding(entry("p%03d".format(i), 1000L + i), lib)
        assertTrue(lib[0].vector.isEmpty())
        assertEquals(10, lib[0].reps)
        val again = ExerciseLibrary.decode(ExerciseLibrary.encode(lib))
        assertEquals(lib.map { it.id to it.vector.size }, again.map { it.id to it.vector.size })
        lib = ExerciseLibrary.naming("p000", "squat", 5000, lib)
        assertEquals("squat", lib[0].exerciseId)
        assertTrue(ExerciseLibrary.examples(lib).isEmpty())
    }

    @Test fun duringTakesOnlyTheWorkoutsSetsEarliestFirst() {
        // Each set lasts 30 seconds from its start.
        val lib = listOf(entry("late", 200), entry("early", 100), entry("before", 60), entry("after", 300), entry("edge", 80))
        assertEquals(listOf("edge", "early", "late"), ExerciseLibrary.during(90_000, 300_000, lib).map { it.id })
    }

    @Test fun readsWhatSwiftWrites() {
        val read = ExerciseLibrary.decode(SWIFT_FILE).single()
        assertEquals("a", read.id)
        assertEquals("pushups", read.exerciseId)
        assertEquals(10L, read.createdAt)
        assertEquals(11L, read.namedAt)
        assertEquals("s", read.sessionId)
        assertEquals(1L, read.startMs)
        assertEquals(2L, read.endMs)
        assertEquals(3, read.reps)
        assertArrayEquals(doubleArrayOf(0.1, -2.5, 1e-5), read.vector, 0.0)
        val again = ExerciseLibrary.decode(ExerciseLibrary.encode(listOf(read))).single()
        assertArrayEquals(read.vector, again.vector, 0.0)
        assertEquals(read.copy(vector = again.vector), again)
    }

    @Test fun damagedFileIsEmpty() = assertTrue(ExerciseLibrary.decode("not json").isEmpty())

    private companion object {
        const val SWIFT_FILE = """{"sets":[{"createdAt":10,"namedAt":11,"exerciseId":"pushups","endMs":2,"sessionId":"s","reps":3,"startMs":1,"id":"a","vector":[0.1,-2.5,1e-05]}],"version":1}"""
        val EXPECTED = """
pending 200 first p010
curl 100 oldest p105
total 195 examples 103
recent pushups,squat,barbell-curl
after pushups,barbell-curl total 194
""".trimIndent()
    }
}
