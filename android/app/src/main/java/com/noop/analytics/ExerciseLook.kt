package com.noop.analytics

import com.noop.data.LiftMuscle

/**
 * What the lifting screens show beside an exercise name: its picture, the equipment it uses, and the
 * muscle to start from. Twin of Swift `ExerciseLook`.
 *
 * An exercise in the strength log is whatever the user typed, so it is matched to the bundled catalog by
 * name or by a common other name for it. A name that matches nothing simply has no picture.
 */
object ExerciseLook {
    /** Catalog ids with a picture of their own. A name drawn with other equipment is never shown one of these. */
    val pictured: Set<String> = setOf(
        "barbell-bench-press-medium-grip", "barbell-deadlift", "barbell-squat", "bent-over-barbell-row",
        "dumbbell-bicep-curl", "leg-press", "plank", "pullups", "romanian-deadlift", "standing-military-press",
        "triceps-pushdown-rope-attachment", "wide-grip-lat-pulldown",
    )

    /** Everyday names, letters and digits only, for catalog entries with longer ones. */
    internal val otherNames: Map<String, String> = mapOf(
        "benchpress" to "barbell-bench-press-medium-grip", "barbellbenchpress" to "barbell-bench-press-medium-grip",
        "flatbenchpress" to "barbell-bench-press-medium-grip",
        "deadlift" to "barbell-deadlift", "conventionaldeadlift" to "barbell-deadlift",
        "squat" to "barbell-squat", "backsquat" to "barbell-squat", "barbellbacksquat" to "barbell-squat",
        "barbellrow" to "bent-over-barbell-row", "bentoverrow" to "bent-over-barbell-row",
        "bicepcurl" to "dumbbell-bicep-curl", "bicepscurl" to "dumbbell-bicep-curl", "dumbbellcurl" to "dumbbell-bicep-curl",
        "dumbbellbicepscurl" to "dumbbell-bicep-curl",
        "pullup" to "pullups",
        "rdl" to "romanian-deadlift", "barbellromaniandeadlift" to "romanian-deadlift",
        "overheadpress" to "standing-military-press", "militarypress" to "standing-military-press",
        "ohp" to "standing-military-press", "barbellshoulderpress" to "standing-military-press",
        "standingbarbellshoulderpress" to "standing-military-press",
        "tricepspushdown" to "triceps-pushdown-rope-attachment", "triceppushdown" to "triceps-pushdown-rope-attachment",
        "ropepushdown" to "triceps-pushdown-rope-attachment", "cabletricepspushdown" to "triceps-pushdown-rope-attachment",
        "latpulldown" to "wide-grip-lat-pulldown",
    )

    /**
     * The catalog entry a typed name means, ignoring case, spaces and punctuation. Null for any other name.
     * Twin of Swift `ExerciseLook.entry`.
     */
    fun entry(name: String, catalog: List<ExerciseCatalog.Entry>): ExerciseCatalog.Entry? {
        val typed = ExerciseCatalog.compactForm(name)
        if (typed.isEmpty()) return null
        otherNames[typed]?.let { id -> catalog.firstOrNull { it.id == id } }?.let { return it }
        return catalog.firstOrNull { ExerciseCatalog.compactForm(it.name) == typed }
    }

    /**
     * The muscle a catalog entry works, as the log counts it. Null where the catalog's word covers several of
     * the log's muscles ("shoulders"), which the user then picks. Twin of Swift `ExerciseLook.muscle`.
     */
    fun muscle(entry: ExerciseCatalog.Entry): LiftMuscle? = when (entry.muscle) {
        "quadriceps" -> LiftMuscle.quads
        "abdominals" -> LiftMuscle.abs
        "middle back" -> LiftMuscle.upperBack
        "lower back" -> LiftMuscle.lowerBack
        else -> LiftMuscle.fromRaw(entry.muscle)
    }
}
