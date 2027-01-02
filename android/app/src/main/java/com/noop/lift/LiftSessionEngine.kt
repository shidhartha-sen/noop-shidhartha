package com.noop.lift

import com.noop.data.LiftMuscle
import com.noop.data.LiftSetTarget

// The session state machine of the Lift Log. Twin of Swift `LiftSessionEngine`; the same cases are tested
// on both sides.
//
// A GYM IS NOT A QUEUE. Every set of every exercise is a slot on a sheet, and any pending slot can be
// started at any time. Order is a suggestion the session follows by default, not a rail.
//
// PURE: no timers, no store, no UI. TIME ENTERS ONLY AS A PARAMETER (unix seconds), and a rest is an
// absolute end instant, never a counter, so a phone that sleeps through a rest wakes up telling the truth.
//
// Values are immutable here: each action returns the session after it.

/** One set of one exercise: a position on the sheet. [setIndex] is 1-based within its exercise. */
data class LiftSlot(val exerciseIndex: Int, val setIndex: Int)

/** One planned exercise line, flattened from a template for the session to run. */
data class LiftPlanItem(
    val exercise: String,
    val primaryMuscle: LiftMuscle? = null,
    val secondaryMuscles: List<LiftMuscle> = emptyList(),
    /** Planned sets, at least 1. */
    val targetSets: Int = 1,
    /** Intended rest after each set, in seconds. Zero is no rest timer. */
    val restSec: Int = DEFAULT_REST_SEC,
    val targetRepsLow: Int? = null,
    val targetRepsHigh: Int? = null,
    val targetRpe: Double? = null,
    val targetWeightKg: Double? = null,
    val note: String? = null,
    /** The `liftProgramItem.id` this line came from, so changes can be offered back to the template. */
    val programItemId: String? = null,
    /** Added while the session ran, so the template has no line for it yet. */
    val addedInSession: Boolean = false,
    /** What the template plans for each set on its own, by position. Empty or short where a set follows the line. */
    val setPlan: List<LiftSetTarget> = emptyList(),
    /** Done back to back with the line after it: a superset. */
    val linkedToNext: Boolean = false,
) {
    /** The template's own plan for one set (1-based). Null where it has none. */
    fun planned(set: Int): LiftSetTarget? = setPlan.getOrNull(set - 1)

    /** The rest planned after one set: its own, else the line's. */
    fun plannedRest(set: Int): Int = planned(set)?.restSec ?: restSec

    /** The per-set plan grown to cover the whole line, so a single set of it can be changed. */
    fun expandSetPlan(): List<LiftSetTarget> = setPlan + List(maxOf(0, targetSets - setPlan.size)) { LiftSetTarget() }

    companion object {
        /** Rest used when a template line does not name one. */
        const val DEFAULT_REST_SEC = 120
    }
}

/**
 * The order of a template's or a session's lines, and which of them are supersets. One set of rules for the
 * template editor and the running session. `links[i]` says line `i` is done back to back with line `i + 1`.
 */
object LiftPlanOrder {
    /** The lines done back to back with [index], itself included. */
    fun group(index: Int, links: List<Boolean>): IntRange {
        var low = index
        var high = index
        while (low > 0 && links[low - 1]) low -= 1
        while (high + 1 < links.size && links[high]) high += 1
        return low..high
    }

    /** The line positions after moving one line, as old positions in their new order. */
    fun moving(from: Int, to: Int, count: Int): List<Int> =
        (0 until count).toMutableList().apply { add(to, removeAt(from)) }

    /** Links after moving one line. It leaves the superset it was in, and joins one it is dropped inside. */
    fun links(links: List<Boolean>, from: Int, to: Int): List<Boolean> {
        val out = linksRemoving(links, from).toMutableList()
        out.add(to, to > 0 && out[to - 1])
        out[out.size - 1] = false
        return out
    }

    /** Links after taking one line out. What is left of its superset stays one. */
    fun linksRemoving(links: List<Boolean>, index: Int): List<Boolean> {
        val out = links.toMutableList()
        if (index > 0 && !out[index]) out[index - 1] = false
        out.removeAt(index)
        if (out.isNotEmpty()) out[out.size - 1] = false
        return out
    }
}

/** One set as actually performed. */
data class LiftRecordedSet(
    val exerciseIndex: Int,
    val setIndex: Int,
    val weightKg: Double? = null,
    val reps: Int? = null,
    val rpe: Double? = null,
    val isWarmup: Boolean = false,
    val startTs: Long,
    val endTs: Long,
    /** Rest actually taken after this set. Null while the rest still runs. */
    val restSec: Int? = null,
) {
    val slot: LiftSlot get() = LiftSlot(exerciseIndex, setIndex)
}

/** The numbers a set shows in grey: what it saves if completed without anything typed. Never an RPE. */
data class LiftSetCarry(val weightKg: Double? = null, val reps: Int? = null)

sealed interface LiftStage {
    /** Before the first set. */
    data object Warmup : LiftStage

    /** Performing a set. */
    data class Working(val slot: LiftSlot) : LiftStage

    /** Resting after a set. [endsAt] is an absolute unix second. */
    data class Resting(val slot: LiftSlot, val endsAt: Long) : LiftStage

    /** Ended; ready to save. */
    data object Finished : LiftStage
}

data class LiftSessionEngine internal constructor(
    /** The lines being worked: the template as it was at start, plus what the lifter changed since. */
    val plan: List<LiftPlanItem>,
    val startTs: Long,
    val stage: LiftStage = LiftStage.Warmup,
    /** Completed sets in COMPLETION order, which is the order they happened. */
    val sets: List<LiftRecordedSet> = emptyList(),
    val stageStartedAt: Long = startTs,
    /** When the running pause began. Null while the session runs. */
    val pausedAt: Long? = null,
    /** Seconds spent in pauses already over. */
    val pausedSec: Long = 0,
    /** Undo steps, as whole-state snapshots rather than inverse operations. Never saved to disk. */
    internal val history: List<Snapshot> = emptyList(),
) {
    internal data class Snapshot(
        val plan: List<LiftPlanItem>,
        val stage: LiftStage,
        val sets: List<LiftRecordedSet>,
        val stageStartedAt: Long,
    )

    // MARK: - The sheet

    /** Every slot of one exercise, in order. */
    fun slots(exercise: Int): List<LiftSlot> =
        plan.getOrNull(exercise)?.let { line -> (1..line.targetSets).map { LiftSlot(exercise, it) } }.orEmpty()

    /** Every slot of the session, in plan order. */
    val allSlots: List<LiftSlot> get() = plan.indices.flatMap { slots(it) }

    fun recordedSet(slot: LiftSlot): LiftRecordedSet? = sets.firstOrNull { it.slot == slot }

    fun isCompleted(slot: LiftSlot): Boolean = recordedSet(slot) != null

    /** The slot being worked or rested from. */
    val currentSlot: LiftSlot?
        get() = when (stage) {
            is LiftStage.Working -> stage.slot
            is LiftStage.Resting -> stage.slot
            LiftStage.Warmup, LiftStage.Finished -> null
        }

    /** The first uncompleted slot in plan order. Null when the whole sheet is done. */
    val nextPendingSlot: LiftSlot? get() = allSlots.firstOrNull { !isCompleted(it) }

    /**
     * Where the session goes after finishing [slot]: the next uncompleted set of the SAME exercise, and only
     * once that is finished, the first uncompleted slot in plan order. Plan order alone would throw a lifter
     * back to the busy machine they walked away from after every set.
     *
     * A superset is one exercise for this purpose: the session goes round its lines, one set of each.
     */
    fun slotAfter(slot: LiftSlot): LiftSlot? = pendingSlot(slot, null)

    private fun pendingSlot(after: LiftSlot, leavingOut: LiftSlot?): LiftSlot? {
        fun open(candidate: LiftSlot) = !isCompleted(candidate) && candidate != leavingOut
        for (index in round(after.exerciseIndex)) slots(index).firstOrNull(::open)?.let { return it }
        return allSlots.firstOrNull(::open)
    }

    /** The superset a line is in: itself alone when it is in none. */
    fun superset(index: Int): IntRange = LiftPlanOrder.group(index, plan.map { it.linkedToNext })

    /** The lines of a superset in the order they come up after [index], ending with [index] itself. */
    private fun round(index: Int): List<Int> {
        if (index !in plan.indices) return emptyList()
        val (later, earlier) = superset(index).partition { it > index }
        return later + earlier
    }

    /**
     * The rest the session takes after a set. None while a later line of the same superset still has a set to
     * do: the whole round is done first, then rested from.
     */
    fun restSec(slot: LiftSlot): Int {
        val item = planItem(slot) ?: return LiftPlanItem.DEFAULT_REST_SEC
        val roundGoesOn = superset(slot.exerciseIndex).any { index ->
            index > slot.exerciseIndex && slots(index).any { !isCompleted(it) }
        }
        return if (roundGoesOn) 0 else item.plannedRest(slot.setIndex)
    }

    /** The set the session is heading to after the current one. Null when nothing is left after it. */
    val upcomingSlot: LiftSlot?
        get() = when (stage) {
            LiftStage.Warmup -> nextPendingSlot
            is LiftStage.Working -> pendingSlot(stage.slot, stage.slot)
            is LiftStage.Resting -> pendingSlot(stage.slot, stage.slot)
            LiftStage.Finished -> null
        }

    val allCompleted: Boolean get() = nextPendingSlot == null
    val isFinished: Boolean get() = stage == LiftStage.Finished
    val canUndo: Boolean get() = history.isNotEmpty()

    fun planItem(slot: LiftSlot): LiftPlanItem? = plan.getOrNull(slot.exerciseIndex)

    /** Seconds left in the current rest, floored at zero. Null when not resting. */
    fun restRemaining(now: Long): Int? =
        (stage as? LiftStage.Resting)?.let { maxOf(0L, it.endsAt - (pausedAt ?: now)).toInt() }

    val isPaused: Boolean get() = pausedAt != null

    /** Seconds the session has run, without its pauses. */
    fun elapsed(now: Long): Int = maxOf(0L, (pausedAt ?: now) - startTs - pausedSec).toInt()

    /** Seconds in the current stage, without its pauses. */
    fun stageElapsed(now: Long): Int = maxOf(0L, (pausedAt ?: now) - stageStartedAt).toInt()

    /** The nearest earlier set of this exercise already performed in THIS session. */
    fun previousSetInSession(slot: LiftSlot): LiftRecordedSet? =
        (slot.setIndex - 1 downTo 1).firstNotNullOfOrNull { recordedSet(LiftSlot(slot.exerciseIndex, it)) }

    /**
     * The numbers a slot shows in grey, in order of preference: this exercise earlier in THIS session, then
     * the same set number LAST session, then the template's target. Grey stays grey: finishing a set records
     * its timing, and a number becomes the set's own only when it is typed.
     *
     * A template that plans THIS set on its own is followed as written. Where it plans the same number for
     * this set and the one before, the two still move together, so a weight corrected on set 1 corrects the
     * ones planned like it.
     */
    fun carry(slot: LiftSlot, lastSession: Map<Int, LiftSetCarry>): LiftSetCarry {
        val earlier = previousSetInSession(slot)
        val previous = earlier?.let { values(it.slot, lastSession) }
        val last = lastSession[slot.setIndex]
        val item = planItem(slot)
        val planned = item?.planned(slot.setIndex)
        val plannedEarlier = earlier?.let { item?.planned(it.setIndex) }

        fun <T> pick(own: T?, earlierPlan: T?, earlierValue: T?, lastValue: T?, target: T?): T? = when (own) {
            null -> earlierValue ?: lastValue ?: target
            earlierPlan -> earlierValue ?: own
            else -> own
        }
        return LiftSetCarry(
            pick(planned?.weightKg, plannedEarlier?.weightKg, previous?.weightKg, last?.weightKg, item?.targetWeightKg),
            pick(planned?.reps, plannedEarlier?.reps, previous?.reps, last?.reps, item?.targetRepsLow),
        )
    }

    /** What a slot counts as: each number typed into it, else its grey number. */
    fun values(slot: LiftSlot, lastSession: Map<Int, LiftSetCarry>): LiftSetCarry {
        val grey = carry(slot, lastSession)
        val set = recordedSet(slot) ?: return grey
        return LiftSetCarry(set.weightKg ?: grey.weightKg, set.reps ?: grey.reps)
    }

    /** Slots never performed. */
    val unperformedSlots: List<LiftSlot> get() = allSlots.filter { !isCompleted(it) }

    // MARK: - Actions

    /**
     * Begin a specific set, from any stage. Starting a set while another is in progress abandons that one;
     * starting a completed slot re-opens it, dropping its record so the set is not counted twice.
     */
    fun start(slot: LiftSlot, now: Long): LiftSessionEngine {
        if (planItem(slot) == null || isPaused) return this
        return remembering().copy(
            sets = sets.filter { it.slot != slot }, stage = LiftStage.Working(slot), stageStartedAt = now,
        )
    }

    /** The big button. Context decides what it means. Does nothing while the session is paused. */
    fun advance(now: Long): LiftSessionEngine {
        if (isPaused) return this
        return when (stage) {
            LiftStage.Warmup -> nextPendingSlot?.let { start(it, now) } ?: this

            is LiftStage.Working -> {
                val slot = stage.slot
                // Timing only: the numbers stay grey until typed.
                val done = remembering().copy(
                    sets = sets + LiftRecordedSet(
                        slot.exerciseIndex, slot.setIndex, startTs = stageStartedAt, endTs = now,
                    ),
                )
                done.copy(stage = LiftStage.Resting(slot, now + done.restSec(slot)), stageStartedAt = now)
            }

            is LiftStage.Resting -> {
                val slot = stage.slot
                val rested = maxOf(0L, now - stageStartedAt).toInt()
                val next = slotAfter(slot)
                remembering().copy(
                    sets = sets.map { if (it.slot == slot) it.copy(restSec = rested) else it },
                    // Sheet complete: stay put rather than inventing a stage.
                    stage = if (next != null) LiftStage.Working(next) else LiftStage.Resting(slot, now),
                    stageStartedAt = now,
                )
            }

            LiftStage.Finished -> this
        }
    }

    /** Fill in or correct what a set was. Never appends, so typing cannot create a set nobody did. */
    fun updateSet(slot: LiftSlot, weightKg: Double?, reps: Int?, rpe: Double?, isWarmup: Boolean): LiftSessionEngine =
        copy(sets = sets.map {
            if (it.slot == slot) it.copy(weightKg = weightKg, reps = reps, rpe = rpe, isWarmup = isWarmup) else it
        })

    // MARK: - Changing how many sets a line holds

    /** Append one set to a line. Returns the same session when the line is already at the bound. */
    fun addSet(exercise: Int): LiftSessionEngine {
        val line = plan.getOrNull(exercise)?.takeIf { it.targetSets < MAX_SETS_PER_EXERCISE } ?: return this
        // A line planned set by set plans the new one like the set before it, as working weight.
        val target = line.setPlan.lastOrNull()?.takeIf { line.setPlan.size == line.targetSets }?.copy(isWarmup = false)
        return remembering().withLine(
            exercise, line.copy(targetSets = line.targetSets + 1, setPlan = line.setPlan + listOfNotNull(target)),
        )
    }

    /** Only the last set of a line can be dropped, and only while it is pending and not the one in hand. */
    fun canRemoveSet(exercise: Int): Boolean {
        val line = plan.getOrNull(exercise) ?: return false
        val last = LiftSlot(exercise, line.targetSets)
        return line.targetSets > 1 && !isCompleted(last) && currentSlot != last
    }

    fun removeSet(exercise: Int): LiftSessionEngine {
        if (!canRemoveSet(exercise)) return this
        val line = plan[exercise]
        return remembering().withLine(
            exercise, line.copy(targetSets = line.targetSets - 1, setPlan = line.setPlan.take(line.targetSets - 1)),
        )
    }

    /** Append an exercise the template does not have, as one set at the end of the sheet. */
    fun addExercise(item: LiftPlanItem): LiftSessionEngine {
        if (isFinished || plan.size >= MAX_EXERCISES) return this
        return remembering().copy(plan = plan + item.copy(targetSets = 1))
    }

    private fun withLine(index: Int, line: LiftPlanItem): LiftSessionEngine =
        copy(plan = plan.mapIndexed { i, old -> if (i == index) line else old })

    // MARK: - Rests, supersets and order

    /** Plan the rest after one set. A rest running after that very set ends by the new number. */
    fun setRest(seconds: Int, slot: LiftSlot): LiftSessionEngine {
        val line = planItem(slot)?.takeIf { slot.setIndex <= it.targetSets } ?: return this
        val sets = line.expandSetPlan().mapIndexed { i, set ->
            if (i == slot.setIndex - 1) set.copy(restSec = maxOf(0, seconds)) else set
        }
        return remembering().withLine(slot.exerciseIndex, line.copy(setPlan = sets)).followPlannedRest(slot.exerciseIndex)
    }

    /** Turn a line's rest timer off, or back on at the default rest. */
    fun setRestTimer(on: Boolean, exercise: Int): LiftSessionEngine {
        val line = plan.getOrNull(exercise) ?: return this
        val rest = if (on) LiftPlanItem.DEFAULT_REST_SEC else 0
        return remembering()
            .withLine(exercise, line.copy(restSec = rest, setPlan = line.setPlan.map { it.copy(restSec = null) }))
            .followPlannedRest(exercise)
    }

    private fun followPlannedRest(exercise: Int): LiftSessionEngine {
        val rest = stage as? LiftStage.Resting ?: return this
        if (rest.slot.exerciseIndex != exercise || allCompleted) return this
        return copy(stage = LiftStage.Resting(rest.slot, stageStartedAt + restSec(rest.slot)))
    }

    /** Make a line a superset with the one after it, or end that. */
    fun setLinkedToNext(linked: Boolean, exercise: Int): LiftSessionEngine {
        if (exercise < 0 || exercise + 1 >= plan.size) return this
        return remembering().withLine(exercise, plan[exercise].copy(linkedToNext = linked))
    }

    /** A session whose lines changed places, and where each went (old position to new). */
    data class Rearranged(val engine: LiftSessionEngine, val moved: Map<Int, Int>)

    /** Put a line somewhere else in the order, at any point in the session. Null when nothing moved. */
    fun moveExercise(from: Int, to: Int): Rearranged? {
        if (from !in plan.indices || to !in plan.indices || from == to) return null
        return rearrange(
            LiftPlanOrder.moving(from, to, plan.size), LiftPlanOrder.links(plan.map { it.linkedToNext }, from, to),
        )
    }

    /** Whether a line can be taken out: no set of it is done or being done, and it is not the only one. */
    fun canRemoveExercise(index: Int): Boolean =
        index in plan.indices && plan.size > 1 && currentSlot?.exerciseIndex != index &&
            sets.none { it.exerciseIndex == index }

    /** Take a line out of the session. */
    fun removeExercise(index: Int): Rearranged? {
        if (!canRemoveExercise(index)) return null
        return rearrange(
            plan.indices.filter { it != index }, LiftPlanOrder.linksRemoving(plan.map { it.linkedToNext }, index),
        )
    }

    /**
     * Every recorded set and the current stage follow their line to its new position. The undo steps before
     * this are dropped: they hold slots of the old order, which now name other exercises.
     */
    private fun rearrange(order: List<Int>, links: List<Boolean>): Rearranged {
        val moved = order.withIndex().associate { (new, old) -> old to new }
        fun follow(slot: LiftSlot) = slot.copy(exerciseIndex = moved[slot.exerciseIndex] ?: slot.exerciseIndex)
        val engine = copy(
            plan = order.zip(links) { old, linked -> plan[old].copy(linkedToNext = linked) },
            sets = sets.map { it.copy(exerciseIndex = follow(it.slot).exerciseIndex) },
            stage = when (stage) {
                is LiftStage.Working -> LiftStage.Working(follow(stage.slot))
                is LiftStage.Resting -> stage.copy(slot = follow(stage.slot))
                LiftStage.Warmup, LiftStage.Finished -> stage
            },
            history = emptyList(),
        )
        return Rearranged(engine, moved)
    }

    // MARK: - Pausing

    /** Stop every clock of the session: its own, the running set's or rest's. */
    fun pause(now: Long): LiftSessionEngine = if (isPaused || isFinished) this else copy(pausedAt = now)

    /**
     * Go on where the pause began. The running set's start and the running rest's start and end move by the
     * length of the pause, here and in every undo step, so no clock ever counts it.
     */
    fun resume(now: Long): LiftSessionEngine {
        val length = maxOf(0L, now - (pausedAt ?: return this))
        return copy(
            pausedAt = null, pausedSec = pausedSec + length,
            stage = shifted(stage, length), stageStartedAt = stageStartedAt + length,
            history = history.map {
                it.copy(stage = shifted(it.stage, length), stageStartedAt = it.stageStartedAt + length)
            },
        )
    }

    private fun shifted(stage: LiftStage, seconds: Long): LiftStage =
        if (stage is LiftStage.Resting) stage.copy(endsAt = stage.endsAt + seconds) else stage

    /** End the session. The rest that was running is closed out first, so its length is not lost. */
    fun finish(now: Long): LiftSessionEngine {
        if (isFinished) return this
        val running = resume(now)
        val slot = (running.stage as? LiftStage.Resting)?.slot
        return running.remembering().copy(
            sets = running.sets.map {
                if (it.slot == slot && it.restSec == null) {
                    it.copy(restSec = maxOf(0L, now - running.stageStartedAt).toInt())
                } else {
                    it
                }
            },
            stage = LiftStage.Finished, stageStartedAt = now,
        )
    }

    fun undo(): LiftSessionEngine {
        val last = history.lastOrNull() ?: return this
        return copy(
            plan = last.plan, stage = last.stage, sets = last.sets, stageStartedAt = last.stageStartedAt,
            history = history.dropLast(1),
        )
    }

    private fun remembering(): LiftSessionEngine =
        copy(history = history + Snapshot(plan, stage, sets, stageStartedAt))

    companion object {
        /** The most sets one line may hold: a bound against a stuck finger, not a recommendation. */
        const val MAX_SETS_PER_EXERCISE = 20

        /** The most lines one session may hold, the cap on one imported template. */
        const val MAX_EXERCISES = 200
    }
}
