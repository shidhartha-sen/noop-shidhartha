package com.noop.analytics

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Names as people type them, against the real bundled catalog. Same literals as Swift `ExerciseLookTests`. */
class ExerciseLookTest {
    private val catalog = ExerciseCatalog.parse(File("src/main/assets/exercise_catalog.json").readText())

    @Test fun typedNames() {
        val typed = listOf("Bench Press", "squat", "Wide Grip Lat Pulldown", "RDL", "pull-ups", "Leg press", "My lift", "", "Dumbbell Bench Press")
        assertEquals(
            listOf("barbell-bench-press-medium-grip", "barbell-squat", "wide-grip-lat-pulldown", "romanian-deadlift",
                "pullups", "leg-press", "-", "-", "dumbbell-bench-press"),
            typed.map { ExerciseLook.entry(it, catalog)?.id ?: "-" },
        )
        assertFalse("dumbbell-bench-press" in ExerciseLook.pictured)
    }

    @Test fun everyNamedIdIsInTheCatalogAndHasAPicture() {
        val ids = catalog.map { it.id }.toSet()
        assertTrue(ids.containsAll(ExerciseLook.pictured))
        assertEquals(emptySet<String>(), ExerciseLook.otherNames.values.toSet() - ExerciseLook.pictured)
        for (id in ExerciseLook.pictured) {
            assertTrue(id, File("src/main/res/drawable-nodpi/exercise_${id.replace('-', '_')}.webp").isFile)
        }
    }

    @Test fun muscles() {
        val counts = catalog.groupingBy { ExerciseLook.muscle(it)?.name ?: "-" }.eachCount()
        assertEquals("-=121 abductors=2 abs=88 adductors=7 biceps=50 calves=15 chest=80 forearms=23 glutes=17 hamstrings=61 lats=35 lowerBack=15 neck=5 quads=139 traps=15 triceps=69 upperBack=32", counts.toSortedMap().map { "${it.key}=${it.value}" }.joinToString(" "))
    }
}
