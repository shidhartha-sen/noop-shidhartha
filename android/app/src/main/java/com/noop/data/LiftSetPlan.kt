package com.noop.data

import kotlin.math.floor

/**
 * What a template plans for ONE set of an exercise line. Any value left out falls back to the line's own
 * target. Twin of Swift `LiftSetTarget`.
 */
data class LiftSetTarget(
    val weightKg: Double? = null,
    val reps: Int? = null,
    val restSec: Int? = null,
    val isWarmup: Boolean = false,
)

/**
 * The text stored in `liftProgramItem.setPlan`: one entry per set, joined by `|`, each entry
 * `grams:reps:restSec:warmup`. A missing number is an empty field.
 *
 * THE TEXT IS A STORED-DATA CONTRACT shared with Swift `LiftSetPlan`. Weight is written as whole grams
 * because the two platforms print the same fraction differently, and a gram is finer than any plate.
 */
object LiftSetPlan {
    /** The heaviest weight an entry can hold, in grams. Anything above it is a damaged value. */
    private const val MAX_GRAMS = 10_000_000

    /** Null for a line that plans nothing per set. Twin of Swift `LiftSetPlan.encode`. */
    fun encode(sets: List<LiftSetTarget>): String? {
        if (sets.isEmpty()) return null
        return sets.joinToString("|") { set ->
            // floor(x + 0.5) is Swift's `.rounded()` for the non-negative weights kept here.
            val grams = set.weightKg?.let { floor(it * 1000 + 0.5) }?.takeIf { it >= 0 && it <= MAX_GRAMS }
            listOf(grams?.toInt()?.toString().orEmpty(), set.reps?.toString().orEmpty(),
                set.restSec?.toString().orEmpty(), if (set.isWarmup) "1" else "0").joinToString(":")
        }
    }

    /** An entry this build cannot read becomes an empty one. Twin of Swift `LiftSetPlan.decode`. */
    fun decode(text: String?): List<LiftSetTarget> {
        if (text.isNullOrEmpty()) return emptyList()
        return text.split("|").map { entry ->
            val fields = entry.split(":")
            val number = { i: Int -> fields.getOrNull(i)?.toIntOrNull()?.takeIf { it in 0..MAX_GRAMS } }
            LiftSetTarget(number(0)?.let { it / 1000.0 }, number(1), number(2), number(3) == 1)
        }
    }
}

/** What this line plans for each of its sets: the set's own plan, else the line's targets. */
val LiftProgramItemRow.targets: List<LiftSetTarget>
    get() {
        val own = LiftSetPlan.decode(setPlan)
        return List(maxOf(1, targetSets ?: maxOf(1, own.size))) { index ->
            val set = own.getOrNull(index) ?: LiftSetTarget()
            LiftSetTarget(set.weightKg ?: targetWeightKg, set.reps ?: targetRepsLow, set.restSec ?: restSec, set.isWarmup)
        }
    }

/**
 * The line planning exactly [sets]. Its own weight and reps become those of the heaviest working set, so
 * whatever reads only the line still reads the working weight. Twin of Swift `planning`.
 */
fun LiftProgramItemRow.planning(sets: List<LiftSetTarget>): LiftProgramItemRow {
    val row = copy(setPlan = LiftSetPlan.encode(sets), targetSets = maxOf(1, sets.size))
    val top = sets.filter { !it.isWarmup }.ifEmpty { sets }
        .maxWithOrNull(compareBy({ it.weightKg ?: -1.0 }, { it.reps ?: -1 })) ?: return row
    return row.copy(
        targetWeightKg = top.weightKg,
        targetRepsLow = top.reps,
        targetRepsHigh = targetRepsHigh?.takeIf { it >= (top.reps ?: 0) },
    )
}
