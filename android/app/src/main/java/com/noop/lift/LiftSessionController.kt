package com.noop.lift

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.noop.analytics.LiftMetrics
import com.noop.data.LiftMuscle
import com.noop.data.LiftProgramItemRow
import com.noop.data.LiftSetPlan
import com.noop.data.LiftSetTarget
import com.noop.data.planning
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.UUID

/**
 * The live session, owned ABOVE any screen, so that closing the sheet stops neither the strap gesture nor the
 * rest warning. Twin of Swift `LiftSessionController`; touched on the main thread only.
 *
 * Nothing here knows about Bluetooth, storage or the clock: all are injected, so it is tested without a strap.
 */
class LiftSessionController(
    private val scope: CoroutineScope,
    private val buzz: (Int) -> Unit,
    private val store: (String?) -> Unit,
    private val log: (String) -> Unit = {},
    private val now: () -> Long = { System.currentTimeMillis() / 1000 },
) {
    /** Numbers typed into a set that has not happened yet. A field left alone stays grey. */
    data class PendingSetValues(val weightKg: Double? = null, val reps: Int? = null, val rpe: Double? = null) {
        val isEmpty: Boolean get() = weightKg == null && reps == null && rpe == null
    }

    /** The running session, or null when none is in flight. */
    var engine by mutableStateOf<LiftSessionEngine?>(null)
        private set
    var programId by mutableStateOf<String?>(null)
        private set
    var programName by mutableStateOf<String?>(null)
        private set

    /** True while the full sheet is shown; false when minimised to the bar. */
    var isPresented by mutableStateOf(false)

    /** Slots marked a warm-up before they were done; applied when the set is recorded. */
    var pendingWarmups by mutableStateOf<Set<LiftSlot>>(emptySet())
        private set

    /** Numbers typed into sets before they were done; applied, and beating the grey ones, when recorded. */
    var pendingValues by mutableStateOf<Map<LiftSlot, PendingSetValues>>(emptyMap())
        private set

    /** What each exercise was last session, by name then set number: the middle layer of the grey numbers. */
    private var lastSession by mutableStateOf<Map<String, Map<Int, LiftSetCarry>>>(emptyMap())

    /** The rest the five-second warning has already fired for. */
    private var warnedFor: Long? = null
    private var restTimer: Job? = null
    private var lastStrapStepAt: Long? = null

    val isActive: Boolean get() = engine?.isFinished == false

    // MARK: - Lifecycle

    fun start(plan: List<LiftPlanItem>, programId: String?, programName: String?) {
        this.programId = programId
        this.programName = programName
        // Sets the template plans as warm-ups are marked as such before they are done.
        pendingWarmups = plan.flatMapIndexed { index, line ->
            line.setPlan.mapIndexedNotNull { i, set -> LiftSlot(index, i + 1).takeIf { set.isWarmup } }
        }.toSet()
        pendingValues = emptyMap()
        warnedFor = null
        isPresented = true
        change(LiftSessionEngine(plan, now()))
    }

    /** Pick up the session a previous run of NOOP left going. It comes back as the bar, not as the sheet. */
    fun resumeSaved(text: String?) {
        if (isActive) return
        val saved = LiftSessionPersistence.decode(text, now()) ?: return
        programId = saved.programId
        programName = saved.programName
        pendingValues = saved.pendingValues
        pendingWarmups = saved.pendingWarmups
        // A rest already inside its last seconds is not warned about again.
        warnedFor = restEnd(saved.engine)?.takeIf { it - now() <= REST_WARNING_LEAD_SEC }
        change(saved.engine)
        log("Lift Log: session picked up again after NOOP restarted")
    }

    /** Give up the session without saving, or close it once it is saved. */
    fun discard() {
        restTimer?.cancel()
        engine = null
        programId = null
        programName = null
        warnedFor = null
        lastStrapStepAt = null
        pendingWarmups = emptySet()
        pendingValues = emptyMap()
        isPresented = false
        store(null)
    }

    /** Every change goes through here: the session, its rest timer, and the copy on disk. */
    private fun change(next: LiftSessionEngine) {
        engine = next
        scheduleRestTimer(next)
        persist()
    }

    private fun persist() {
        val running = engine?.takeIf { !it.isFinished } ?: return
        store(LiftSessionPersistence.encode(
            LiftSessionPersistence.Snapshot(running, programId, programName, pendingValues, pendingWarmups),
        ))
    }

    // MARK: - Actions

    /**
     * The one action. From the strap it earns one confirming buzz, sent before any other work. Returns whether
     * the strap's double-tap was taken by the session, which is so whenever one is running.
     */
    fun advance(fromStrap: Boolean = false): Boolean {
        val current = engine?.takeIf { !it.isFinished } ?: return false
        val stamp = now()
        if (current.isPaused) {
            if (fromStrap) log("Lift Log: that double-tap was not acted on — the session is paused")
            return true
        }
        if (fromStrap) {
            val last = lastStrapStepAt
            if (last != null && isKnock((stamp - last).toInt(), current.stage, stamp)) {
                // No buzz: the missing confirmation is the lifter's cue to tap again.
                log("Lift Log: that double-tap was not acted on — ${stamp - last} s after the last one it " +
                    "acted on (under $STRAP_KNOCK_WINDOW_SEC s is taken as a knock)")
                return true
            }
            lastStrapStepAt = stamp
            buzz(ADVANCE_CONFIRM_BUZZES)
        }
        warnedFor = null
        change(applyPendingInput(current.advance(stamp)))
        return true
    }

    /** Begin a specific set: the out-of-order path, for when a machine is taken. */
    fun start(slot: LiftSlot) {
        val running = engine?.takeIf { !it.isPaused } ?: return
        warnedFor = null
        change(running.start(slot, now()))
    }

    /** Put what was typed or marked in advance onto the set just recorded. The entry is used up. */
    private fun applyPendingInput(engine: LiftSessionEngine): LiftSessionEngine {
        val last = engine.sets.lastOrNull() ?: return engine
        val typed = pendingValues[last.slot]
        val warmup = last.isWarmup || last.slot in pendingWarmups
        if (typed == null && warmup == last.isWarmup) return engine
        pendingValues = pendingValues - last.slot
        return engine.updateSet(
            last.slot, typed?.weightKg ?: last.weightKg, typed?.reps ?: last.reps, typed?.rpe ?: last.rpe, warmup,
        )
    }

    /** Pause the session, or go on with a paused one. Every clock stops, and no warning fires meanwhile. */
    fun togglePause() {
        val running = engine?.takeIf { !it.isFinished } ?: return
        if (!running.isPaused) {
            change(running.pause(now()))
            return
        }
        val resumed = running.resume(now())
        // The same rest, ending later: one already warned about is not warned about twice.
        if (warnedFor != null && warnedFor == restEnd(running)) warnedFor = restEnd(resumed)
        change(resumed)
    }

    fun addSet(exercise: Int) = edit { it.addSet(exercise) }

    /** Drop an exercise's last pending set, and whatever was typed or marked for it. */
    fun removeSet(exercise: Int) {
        val running = engine?.takeIf { it.canRemoveSet(exercise) } ?: return
        val dropped = LiftSlot(exercise, running.plan[exercise].targetSets)
        pendingWarmups = pendingWarmups - dropped
        pendingValues = pendingValues - dropped
        change(running.removeSet(exercise))
    }

    /** Add an exercise the template does not have: one set, 0 kg × 0 reps until numbers are typed. */
    fun addExercise(name: String, primaryMuscle: LiftMuscle?, secondaryMuscles: List<LiftMuscle> = emptyList()) = edit {
        it.addExercise(LiftPlanItem(
            exercise = name, primaryMuscle = primaryMuscle, secondaryMuscles = secondaryMuscles - setOfNotNull(primaryMuscle),
            targetRepsLow = 0, targetWeightKg = 0.0, programItemId = UUID.randomUUID().toString(), addedInSession = true,
        ))
    }

    /** Make an exercise a superset with the one after it, or end that. */
    fun setLinkedToNext(linked: Boolean, exercise: Int) = edit { it.setLinkedToNext(linked, exercise) }

    /** Plan the rest after one set, in seconds. */
    fun setRest(seconds: Int, slot: LiftSlot) = edit { it.setRest(seconds, slot) }

    /** Turn an exercise's rest timer off or on. */
    fun setRestTimer(on: Boolean, exercise: Int) = edit { it.setRestTimer(on, exercise) }

    /** File an exercise under other muscles, from here on and for the sets already done in this session. */
    fun setMuscles(exercise: String, primary: LiftMuscle?, secondary: List<LiftMuscle>) = edit { running ->
        running.copy(plan = running.plan.map {
            if (it.exercise == exercise) it.copy(primaryMuscle = primary, secondaryMuscles = secondary) else it
        })
    }

    fun undo() = edit { it.undo() }

    fun finish() = edit { it.finish(now()) }

    private fun edit(action: (LiftSessionEngine) -> LiftSessionEngine) {
        engine?.let { change(action(it)) }
    }

    /** Move an exercise to another place. What was typed or marked in advance goes with it. */
    fun moveExercise(from: Int, to: Int) = rearranged(engine?.moveExercise(from, to))

    /** Take an exercise out of the session: one no set of which was started. */
    fun removeExercise(index: Int) = rearranged(engine?.removeExercise(index))

    private fun rearranged(result: LiftSessionEngine.Rearranged?) {
        result ?: return
        fun follow(slot: LiftSlot) = result.moved[slot.exerciseIndex]?.let { slot.copy(exerciseIndex = it) }
        pendingWarmups = pendingWarmups.mapNotNull(::follow).toSet()
        pendingValues = pendingValues.entries.mapNotNull { (slot, v) -> follow(slot)?.let { it to v } }.toMap()
        change(result.engine)
    }

    // MARK: - Numbers

    fun learnLastSession(values: Map<String, Map<Int, LiftSetCarry>>) {
        lastSession = values
    }

    private fun lastSessionSets(slot: LiftSlot): Map<Int, LiftSetCarry> =
        engine?.planItem(slot)?.let { lastSession[it.exercise] }.orEmpty()

    /** The grey numbers a slot shows: the one chain every surface reads. */
    fun carry(slot: LiftSlot): LiftSetCarry = engine?.carry(slot, lastSessionSets(slot)) ?: LiftSetCarry()

    /** What a slot counts as: typed numbers, else its grey ones. */
    fun values(slot: LiftSlot): LiftSetCarry = engine?.values(slot, lastSessionSets(slot)) ?: LiftSetCarry()

    /** What a slot's row shows: also a number typed before the set was done. */
    fun shown(slot: LiftSlot): LiftSetCarry {
        val typed = pendingValues[slot]
        val grey = values(slot)
        return LiftSetCarry(typed?.weightKg ?: grey.weightKg, typed?.reps ?: grey.reps)
    }

    fun setWarmup(slot: LiftSlot, isWarmup: Boolean) {
        pendingWarmups = if (isWarmup) pendingWarmups + slot else pendingWarmups - slot
        val row = engine?.recordedSet(slot)
        if (row != null) edit { it.updateSet(slot, row.weightKg, row.reps, row.rpe, isWarmup) } else persist()
    }

    fun isWarmup(slot: LiftSlot): Boolean = engine?.recordedSet(slot)?.isWarmup ?: (slot in pendingWarmups)

    /** Fill in or correct any set at any time. A set not done yet keeps the numbers until it is. */
    fun updateSet(slot: LiftSlot, weightKg: Double?, reps: Int?, rpe: Double?, isWarmup: Boolean) {
        val running = engine ?: return
        if (running.recordedSet(slot) != null) {
            change(running.updateSet(slot, weightKg, reps, rpe, isWarmup))
        } else if (running.planItem(slot) != null) {
            val typed = PendingSetValues(weightKg, reps, rpe)
            pendingValues = if (typed.isEmpty) pendingValues - slot else pendingValues + (slot to typed)
            persist()
        }
    }

    /** What was typed into a slot, done or not. */
    fun enteredValues(slot: LiftSlot): PendingSetValues =
        engine?.recordedSet(slot)?.let { PendingSetValues(it.weightKg, it.reps, it.rpe) }
            ?: pendingValues[slot] ?: PendingSetValues()

    // MARK: - Finishing

    /** One set as the finished session saves it. Timing is null for a set completed without being started. */
    data class FinishedSet(
        val slot: LiftSlot,
        val weightKg: Double? = null,
        val reps: Int? = null,
        val rpe: Double? = null,
        val isWarmup: Boolean = false,
        val startTs: Long? = null,
        val endTs: Long? = null,
        val restSec: Int? = null,
    )

    /**
     * The sets the session saves: every slot on the sheet. A done set saves what was typed, and a blank takes
     * the grey number. Sets never started save with their grey numbers when [completingUnfinished], else as
     * 0 kg × 0 reps, which every figure leaves out ([LiftMetrics.isPerformed]).
     */
    fun setsToSave(completingUnfinished: Boolean): List<FinishedSet> {
        val running = engine ?: return emptyList()
        fun planned(slot: LiftSlot) = running.planItem(slot)?.targetRpe
        val done = running.sets.map {
            val shown = values(it.slot)
            FinishedSet(
                it.slot, shown.weightKg, shown.reps, it.rpe ?: planned(it.slot), it.isWarmup,
                it.startTs, it.endTs, it.restSec,
            )
        }
        return done + running.unperformedSlots.map { slot ->
            val shown = shown(slot)
            if (completingUnfinished) {
                FinishedSet(slot, shown.weightKg, shown.reps, pendingValues[slot]?.rpe ?: planned(slot), slot in pendingWarmups)
            } else {
                FinishedSet(slot, 0.0, 0, null, slot in pendingWarmups)
            }
        }
    }

    /** What the template would plan for each set of each line if it kept this session as it stands. */
    val setTargets: List<List<LiftSetTarget>>
        get() = engine?.let { running ->
            running.plan.mapIndexed { index, line ->
                running.slots(index).map { slot ->
                    val shown = shown(slot)
                    LiftSetTarget(shown.weightKg, shown.reps, line.plannedRest(slot.setIndex), isWarmup(slot))
                }
            }
        }.orEmpty()

    // MARK: - The rest's warning

    /** One timer per rest, set when the rest starts and replaced when it does. Nothing runs between taps. */
    private fun scheduleRestTimer(engine: LiftSessionEngine) {
        restTimer?.cancel()
        val endsAt = restEnd(engine)?.takeIf { !engine.isPaused && warnedFor != it } ?: return
        val at = restWarningTime(endsAt, now())
        restTimer = scope.launch {
            delay((at - now()) * 1000)
            warnedFor = endsAt
            buzz(REST_WARNING_BUZZES)
        }
    }

    companion object {
        /** One pulse confirms a strap double-tap; three mean the rest is nearly up. */
        const val ADVANCE_CONFIRM_BUZZES = 1
        const val REST_WARNING_BUZZES = 3
        const val REST_WARNING_LEAD_SEC = 5
        const val STRAP_KNOCK_WINDOW_SEC = 5

        private fun restEnd(engine: LiftSessionEngine): Long? = (engine.stage as? LiftStage.Resting)?.endsAt

        /**
         * Whether a strap double-tap this soon after the last one acted on is a knock of the arm against a bar.
         * Not so for a rest already over, where going straight on is the plan. See the Swift twin for the
         * sessions this was measured on.
         */
        fun isKnock(secondsSinceLastStep: Int, stage: LiftStage, now: Long): Boolean {
            if (secondsSinceLastStep !in 0 until STRAP_KNOCK_WINDOW_SEC) return false
            return !(stage is LiftStage.Resting && stage.endsAt <= now)
        }

        /** When a rest's warning fires: five seconds before its end, or a second from now when inside that. */
        fun restWarningTime(endsAt: Long, now: Long): Long = maxOf(now + 1, endsAt - REST_WARNING_LEAD_SEC)

        /** Whether any of [sets] was performed. When none was, there is nothing to file. */
        fun anyPerformed(sets: List<FinishedSet>): Boolean = sets.any { LiftMetrics.isPerformed(it.reps) }

        /**
         * The template's lines with each one's HEAVIEST done set as its new weight and reps. Warm-ups, sets
         * not done and numbers the set lacks move nothing. See the Swift twin.
         */
        fun applyingHeaviestSets(
            sets: List<FinishedSet>, plan: List<LiftPlanItem>, items: List<LiftProgramItemRow>,
        ): List<LiftProgramItemRow> {
            val heaviest = HashMap<String, FinishedSet>()
            for (set in sets) {
                if (set.startTs == null || set.isWarmup || !LiftMetrics.isPerformed(set.reps)) continue
                val id = plan.getOrNull(set.slot.exerciseIndex)?.programItemId ?: continue
                val best = heaviest[id]
                if (best == null || isHeavier(set, best)) heaviest[id] = set
            }
            return items.map { row ->
                val top = heaviest[row.id] ?: return@map row
                row.copy(
                    targetWeightKg = top.weightKg ?: row.targetWeightKg,
                    targetRepsLow = top.reps ?: row.targetRepsLow,
                    targetRepsHigh = row.targetRepsHigh?.takeIf { it >= (top.reps ?: 0) },
                )
            }
        }

        private fun isHeavier(a: FinishedSet, b: FinishedSet): Boolean {
            val weightA = a.weightKg ?: -1.0
            val weightB = b.weightKg ?: -1.0
            return if (weightA != weightB) weightA > weightB else (a.reps ?: -1) > (b.reps ?: -1)
        }

        /** A line planned set by set takes each done set's own numbers. */
        fun applyingDoneSets(
            sets: List<FinishedSet>, plan: List<LiftPlanItem>, items: List<LiftProgramItemRow>,
        ): List<LiftProgramItemRow> = items.map { row ->
            val targets = LiftSetPlan.decode(row.setPlan).toMutableList()
            if (targets.isEmpty()) return@map row
            for (set in sets) {
                val index = set.slot.setIndex - 1
                if (set.startTs == null || !LiftMetrics.isPerformed(set.reps) || index !in targets.indices) continue
                if (plan.getOrNull(set.slot.exerciseIndex)?.programItemId != row.id) continue
                targets[index] = targets[index].copy(
                    weightKg = set.weightKg ?: targets[index].weightKg, reps = set.reps ?: targets[index].reps,
                )
            }
            row.copy(setPlan = LiftSetPlan.encode(targets))
        }

        /**
         * The lines with the session's own shape: each set's plan, the rests, the supersets and the order.
         * Lines the session did not run keep their place when the order did not change, else follow the others.
         */
        fun applyingShape(
            plan: List<LiftPlanItem>, targets: List<List<LiftSetTarget>>, items: List<LiftProgramItemRow>,
        ): List<LiftProgramItemRow> {
            val position = HashMap<String, Int>()
            plan.forEachIndexed { index, line -> line.programItemId?.let { position[it] = index } }
            val lines = items.map { row ->
                val index = position[row.id]?.takeIf { it in targets.indices } ?: return@map row
                row.copy(restSec = plan[index].restSec, linkedToNext = plan[index].linkedToNext).planning(targets[index])
            }
            val ran = lines.mapNotNull { position[it.id] }
            if (ran == ran.sorted()) return lines
            val (known, others) = lines.partition { it.id in position }
            return (known.sortedBy { position.getValue(it.id) } + others).mapIndexed { i, row -> row.copy(ord = i) }
        }

        /**
         * The template's lines after this session. Numbers of done sets always reach it. With [keepingChanges]
         * ("Update template") so do set counts, exercises added, rests, supersets and the order.
         */
        fun programAfterSession(
            sets: List<FinishedSet>, plan: List<LiftPlanItem>, items: List<LiftProgramItemRow>,
            keepingChanges: Boolean, programId: String, deviceId: String,
            targets: List<List<LiftSetTarget>> = emptyList(),
        ): List<LiftProgramItemRow> {
            var lines = items
            if (keepingChanges) {
                val counts = plan.mapNotNull { line -> line.programItemId?.let { it to line.targetSets } }.toMap()
                lines = items.map { row ->
                    val count = counts[row.id]
                    if (count == null || count == maxOf(1, row.targetSets ?: 1)) row else row.copy(targetSets = count)
                }
                val next = (items.maxOfOrNull { it.ord } ?: -1) + 1
                val known = items.map { it.id }.toSet()
                lines = lines + plan.filter { it.addedInSession }.mapIndexedNotNull { offset, line ->
                    val id = line.programItemId?.takeIf { it !in known } ?: return@mapIndexedNotNull null
                    LiftProgramItemRow(
                        id = id, deviceId = deviceId, programId = programId, ord = next + offset,
                        exercise = line.exercise, targetSets = line.targetSets, targetRepsLow = 0, targetWeightKg = 0.0,
                    )
                }
            }
            val done = applyingDoneSets(sets, plan, applyingHeaviestSets(sets, plan, lines))
            return if (keepingChanges) applyingShape(plan, targets, done) else done
        }
    }
}
