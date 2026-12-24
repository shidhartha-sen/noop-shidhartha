package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Searches the real bundled catalog; [EXPECTED] is the Swift twin's oracle output pasted verbatim. */
class ExerciseCatalogTest {
    private fun catalog() = ExerciseCatalog.parse(File("src/main/assets/exercise_catalog.json").readText())

    @Test fun searchMatchesSwiftOracle() {
        val entries = catalog()
        val lines = arrayListOf("count ${entries.size}")
        for (q in listOf("", "push up", "curl", "Bench Press", "squat", "jumping", "dumbbell row", "zzz", "Pull-Up")) {
            val r = ExerciseCatalog.search(q, entries, if (q.isEmpty()) listOf("burpees", "missing", "pullups") else emptyList())
            lines += "[$q] ${r.size}: " + r.take(5).joinToString(",") { it.id }
        }
        assertEquals(EXPECTED, lines.joinToString("\n"))
    }

    @Test fun catalogIsBigEnoughAndUnique() {
        val entries = catalog()
        assertTrue(entries.size >= 400)
        assertEquals(entries.size, entries.map { it.id }.toSet().size)
    }

    @Test fun malformedJsonGivesAnEmptyList() = assertTrue(ExerciseCatalog.parse("{").isEmpty())

    private companion object {
        val EXPECTED = """
count 774
[] 774: burpees,pullups,3-4-sit-up,ab-crunch-machine,ab-roller
[push up] 21: push-up-to-side-plank,push-up-wide,push-ups-close-triceps-position,push-ups-with-feet-elevated,push-ups-with-feet-on-an-exercise-ball
[curl] 69: alternate-hammer-curl,alternate-incline-dumbbell-curl,ball-leg-curl,barbell-curl,barbell-curls-lying-against-an-incline
[Bench Press] 21: bench-press-powerlifting,bench-press-with-bands,bench-press-with-chains,barbell-bench-press-medium-grip,barbell-guillotine-bench-press
[squat] 56: squat-jerk,squat-with-bands,squat-with-chains,squat-with-plate-movers,squats-with-bands
[jumping] 2: jumping-jacks,rope-jumping
[dumbbell row] 7: bent-over-two-dumbbell-row,bent-over-two-dumbbell-row-with-palms-in,dumbbell-deadlift-row,dumbbell-incline-row,dumbbell-one-arm-upright-row
[zzz] 0: 
[Pull-Up] 8: pullups,band-assisted-pull-up,rocky-pull-ups-pulldowns,scapular-pull-up,seated-two-arm-palms-up-low-pulley-wrist-curl
""".trimIndent()
    }
}
