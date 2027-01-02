package com.noop.lift

import com.noop.data.LiftProgramItemRow
import com.noop.data.LiftSetTarget
import com.noop.data.planning
import com.noop.data.targets

/** One exercise of a template while it is being edited: every set written out. Twin of Swift `LiftDraftLine`. */
data class LiftDraftLine(
    /** The stored line's id, or a new one for an exercise added here. */
    val id: String,
    val exercise: String,
    val sets: List<LiftSetTarget> = listOf(LiftSetTarget(reps = 8)),
    val restTimer: Boolean = true,
    val linkedToNext: Boolean = false,
    /** Shown above the sets while training. */
    val note: String? = null,
) {
    /** The rest planned after a set, counted from 0. */
    fun rest(set: Int): Int = sets.getOrNull(set)?.restSec ?: LiftPlanItem.DEFAULT_REST_SEC

    fun updating(set: Int, change: (LiftSetTarget) -> LiftSetTarget): LiftDraftLine =
        copy(sets = sets.mapIndexed { i, old -> if (i == set) change(old) else old })

    /** One more set, like the last one but never a warm-up. */
    fun addingSet(): LiftDraftLine =
        if (sets.size >= LiftSessionEngine.MAX_SETS_PER_EXERCISE) this
        else copy(sets = sets + (sets.lastOrNull() ?: LiftSetTarget(reps = 8)).copy(isWarmup = false))

    /** Without one set. The last one left stays: the exercise itself is what gets removed then. */
    fun removingSet(set: Int): LiftDraftLine =
        if (sets.size <= 1) this else copy(sets = sets.filterIndexed { i, _ -> i != set })
}

/** What the template editor does with its lines. Twin of Swift `LiftTemplateDraft`. */
object LiftTemplateDraft {
    fun lines(items: List<LiftProgramItemRow>): List<LiftDraftLine> = items.mapIndexed { i, row ->
        val sets = row.targets.map { it.copy(restSec = it.restSec ?: row.restSec ?: LiftPlanItem.DEFAULT_REST_SEC) }
        val timed = sets.any { (it.restSec ?: 0) > 0 }
        // Without a timer no set keeps a rest, so turning it back on starts from the usual one, not from 0:00.
        LiftDraftLine(
            row.id, row.exercise, if (timed) sets else sets.map { it.copy(restSec = null) }, timed,
            row.linkedToNext && i < items.size - 1, row.note,
        )
    }

    /** The lines as they are stored. What the editor does not show (RPE, rep range) is kept from [stored]. */
    fun items(
        lines: List<LiftDraftLine>, stored: List<LiftProgramItemRow>, programId: String, deviceId: String,
    ): List<LiftProgramItemRow> = lines.mapIndexed { i, line ->
        val row = stored.firstOrNull { it.id == line.id }
            ?: LiftProgramItemRow(id = line.id, deviceId = deviceId, programId = programId, ord = i, exercise = line.exercise)
        row.copy(
            ord = i,
            exercise = line.exercise,
            restSec = if (line.restTimer) LiftPlanItem.DEFAULT_REST_SEC else 0,
            linkedToNext = line.linkedToNext && i < lines.size - 1,
            note = line.note?.trim()?.ifEmpty { null },
        ).planning(line.sets.mapIndexed { s, set -> set.copy(restSec = if (line.restTimer) line.rest(s) else null) })
    }

    fun moving(lines: List<LiftDraftLine>, from: Int, to: Int): List<LiftDraftLine> {
        if (from !in lines.indices || to !in lines.indices || from == to) return lines
        return relinked(
            LiftPlanOrder.moving(from, to, lines.size).map { lines[it] },
            LiftPlanOrder.links(lines.map { it.linkedToNext }, from, to),
        )
    }

    fun removing(lines: List<LiftDraftLine>, index: Int): List<LiftDraftLine> {
        if (index !in lines.indices) return lines
        return relinked(
            lines.filterIndexed { i, _ -> i != index },
            LiftPlanOrder.linksRemoving(lines.map { it.linkedToNext }, index),
        )
    }

    private fun relinked(lines: List<LiftDraftLine>, links: List<Boolean>): List<LiftDraftLine> =
        lines.mapIndexed { i, line -> line.copy(linkedToNext = links[i]) }
}
