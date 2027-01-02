package com.noop.lift

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.noop.data.LiftExerciseRow
import com.noop.data.LiftMuscle
import com.noop.data.LiftProgramItemRow
import com.noop.data.LiftProgramRow
import com.noop.data.LiftSessionRow
import com.noop.data.LiftSetEntity
import com.noop.data.LiftSetPlan
import com.noop.data.LiftSetTarget
import com.noop.data.WhoopRepository
import com.noop.data.WorkoutRow
import kotlinx.coroutines.CoroutineScope
import java.util.UUID

/** A saved template with its lines. */
data class LiftTemplate(val program: LiftProgramRow, val items: List<LiftProgramItemRow>) {
    val setCount: Int get() = items.sumOf { maxOf(1, it.targetSets ?: 1) }
}

/** The muscles an exercise was filed under, by name. */
data class LiftKnownExercise(val name: String, val primary: LiftMuscle?, val secondary: List<LiftMuscle>)

/** One earlier session of an exercise. */
data class LiftPast(val startTs: Long, val sets: List<LiftSetEntity>)

/**
 * Everything the lifting screens do beyond one running session: which of them is open, the saved templates,
 * and filing a finished session. Owned by the app's view model, above any screen.
 */
class LiftLogModel(
    private val repository: WhoopRepository,
    scope: CoroutineScope,
    private val deviceId: () -> String,
    buzz: (Int) -> Unit,
    store: (String?) -> Unit,
    log: (String) -> Unit,
    private val saveWorkout: suspend (WorkoutRow) -> Unit,
    private val deleteWorkout: suspend (WorkoutRow) -> Unit,
    private val now: () -> Long = { System.currentTimeMillis() / 1000 },
) {
    val session = LiftSessionController(scope, buzz, store, log, now)

    sealed interface Screen {
        data object Templates : Screen
        data class Ready(val templateId: String) : Screen

        /** Null for a new template. */
        data class Edit(val templateId: String?) : Screen
        data class Done(val summary: LiftSummary) : Screen
    }

    /** The open lifting screens, the last on top. The running session itself is `session.isPresented`. */
    var screens by mutableStateOf<List<Screen>>(emptyList())
        private set

    /** Goes up with every stored change, so lists know to read again. */
    var revision by mutableIntStateOf(0)
        private set

    fun open(screen: Screen) {
        if (screens.lastOrNull() != screen) screens = screens + screen
    }

    fun back() {
        screens = screens.dropLast(1)
    }

    fun closeAll() {
        screens = emptyList()
    }

    // MARK: - Templates

    suspend fun templates(): List<LiftTemplate> {
        val log = repository.strengthLog(0, 0)
        val items = log.items.groupBy { it.programId }
        return log.programs.filter { !it.archived }.map { LiftTemplate(it, items[it.id].orEmpty().sortedBy { row -> row.ord }) }
    }

    suspend fun template(id: String): LiftTemplate? = templates().firstOrNull { it.program.id == id }

    /** Save a new or edited template. Returns its id. */
    suspend fun save(stored: LiftTemplate?, name: String, lines: List<LiftDraftLine>): String {
        val stamp = now()
        val program = stored?.program?.copy(name = name, updatedAt = stamp) ?: LiftProgramRow(
            id = UUID.randomUUID().toString(), deviceId = deviceId(), name = name, createdAt = stamp, updatedAt = stamp,
        )
        repository.saveLiftProgram(
            program, LiftTemplateDraft.items(lines, stored?.items.orEmpty(), program.id, program.deviceId),
        )
        revision += 1
        return program.id
    }

    suspend fun duplicate(template: LiftTemplate, name: String) {
        save(null, name, LiftTemplateDraft.lines(template.items).map { it.copy(id = UUID.randomUUID().toString()) })
    }

    suspend fun delete(template: LiftTemplate) {
        repository.deleteLiftProgram(template.program.id)
        revision += 1
    }

    // MARK: - Exercises

    suspend fun knownExercises(): List<LiftKnownExercise> = repository.liftExercises().map {
        LiftKnownExercise(it.name, LiftMuscle.fromRaw(it.primaryMuscle), LiftMuscle.decodeList(it.secondaryMuscles))
    }

    /** Remember an exercise with its muscles, so it is offered first next time. False when the list is full. */
    suspend fun remember(exercise: LiftKnownExercise): Boolean {
        val stamp = now()
        return repository.rememberLiftExercise(LiftExerciseRow(
            id = UUID.randomUUID().toString(), deviceId = deviceId(), name = exercise.name,
            primaryMuscle = exercise.primary?.name,
            secondaryMuscles = LiftMuscle.encodeList(exercise.secondary, exercise.primary),
            createdAt = stamp, lastUsedTs = stamp,
        ))
    }

    /** Take a name out of the list. Sets already logged under it keep it. */
    suspend fun forget(exercise: LiftKnownExercise) = repository.forgetLiftExercise(exercise.name)

    /** The last session [exercise] was done in, warm-ups included. Null when it never was. */
    suspend fun lastTime(exercise: String): LiftPast? {
        val sets = repository.lastLiftSets(exercise)
        val first = sets.firstOrNull() ?: return null
        val session = repository.strengthLog(0, Long.MAX_VALUE).sessions.firstOrNull { it.id == first.sessionId }
        return LiftPast(session?.startTs ?: first.startTs ?: return null, sets)
    }

    /** Every session [exercise] was done in, newest first. */
    suspend fun history(exercise: String): List<LiftPast> {
        val log = repository.strengthLog(0, Long.MAX_VALUE)
        val starts = log.sessions.associate { it.id to it.startTs }
        return log.sets.filter { it.exercise == exercise && it.reps != 0 }.groupBy { it.sessionId }
            .mapNotNull { (id, sets) -> starts[id]?.let { LiftPast(it, sets.sortedBy { set -> set.ord }) } }
            .sortedByDescending { it.startTs }
    }

    // MARK: - Running

    /** The plan a session of this template runs. Muscles come from the exercise list, which alone owns them. */
    suspend fun plan(template: LiftTemplate): List<LiftPlanItem> {
        val known = knownExercises().associateBy { it.name }
        return template.items.map { row ->
            LiftPlanItem(
                exercise = row.exercise,
                primaryMuscle = known[row.exercise]?.primary,
                secondaryMuscles = known[row.exercise]?.secondary.orEmpty(),
                targetSets = maxOf(1, row.targetSets ?: 1),
                restSec = row.restSec ?: LiftPlanItem.DEFAULT_REST_SEC,
                targetRepsLow = row.targetRepsLow,
                targetRepsHigh = row.targetRepsHigh,
                targetRpe = row.targetRpe,
                targetWeightKg = row.targetWeightKg,
                note = row.note,
                programItemId = row.id,
                setPlan = LiftSetPlan.decode(row.setPlan),
                linkedToNext = row.linkedToNext,
            )
        }
    }

    /** What each exercise was last time, by set number: what a set without a plan of its own shows. */
    suspend fun lastValues(plan: List<LiftPlanItem>, before: Long): Map<String, Map<Int, LiftSetCarry>> =
        plan.map { it.exercise }.distinct().associateWith { exercise ->
            repository.lastLiftSets(exercise, before).filter { !it.isWarmup }
                .associate { it.setIndex to LiftSetCarry(it.weightKg, it.reps) }
        }

    /** Start a template. A session already running is shown instead: two would both claim the strap. */
    suspend fun start(template: LiftTemplate) {
        if (session.isActive) {
            session.isPresented = true
            return
        }
        val plan = plan(template)
        if (plan.isEmpty()) return
        session.start(plan, template.program.id, template.program.name)
        loadLastValues()
        closeAll()
    }

    /** Also needed for a session that came back after a restart. */
    suspend fun loadLastValues() {
        val engine = session.engine ?: return
        session.learnLastSession(lastValues(engine.plan, engine.startTs))
    }

    /**
     * File the running session and close it. Null when no set was done, and then nothing is filed at all: a
     * workout with no sets in it would still collect strain from the heart rate measured meanwhile.
     */
    suspend fun finish(effort: Double?, completingUnfinished: Boolean): LiftSummary? {
        val running = session.engine ?: return null
        // A session ended from a pause ended when the pause began.
        val endTs = running.pausedAt ?: now()
        val seconds = running.elapsed(endTs)
        session.finish()
        val engine = session.engine ?: return null
        val finished = session.setsToSave(completingUnfinished)
        val targets = session.setTargets
        val programId = session.programId
        val name = session.programName
        if (!LiftSessionController.anyPerformed(finished)) {
            session.discard()
            return null
        }

        val device = deviceId()
        val row = LiftSessionRow(
            id = UUID.randomUUID().toString(), deviceId = device, startTs = engine.startTs, endTs = endTs,
            sport = SPORT, programId = programId, programName = name, sessionRpe = effort, note = name,
        )
        val sets = finished.mapIndexed { ord, s ->
            val line = engine.planItem(s.slot)
            LiftSetEntity(
                id = UUID.randomUUID().toString(), deviceId = device, sessionId = row.id, ord = ord,
                exercise = line?.exercise.orEmpty(), primaryMuscle = line?.primaryMuscle?.name,
                secondaryMuscles = LiftMuscle.encodeList(line?.secondaryMuscles.orEmpty(), line?.primaryMuscle),
                setIndex = s.slot.setIndex, weightKg = s.weightKg, reps = s.reps, rpe = s.rpe, isWarmup = s.isWarmup,
                startTs = s.startTs, endTs = s.endTs, restSec = s.restSec,
            )
        }
        repository.saveLiftSession(row, sets)
        val summary = LiftSummary(row, sets, seconds, engine.plan, finished, targets)
        writeTemplate(summary, keepingChanges = false)
        val workout = summary.workout
        saveWorkout(workout)
        session.discard()
        revision += 1
        return summary
    }

    // MARK: - After a session

    private suspend fun templateAfter(summary: LiftSummary, keepingChanges: Boolean): Pair<List<LiftProgramItemRow>, List<LiftProgramItemRow>>? {
        val template = summary.session.programId?.let { template(it) } ?: return null
        return template.items to LiftSessionController.programAfterSession(
            summary.finished, summary.plan, template.items, keepingChanges,
            template.program.id, template.program.deviceId, summary.targets,
        )
    }

    /** Whether the session differs from its template in more than the numbers, which are kept already. */
    suspend fun canUpdateTemplate(summary: LiftSummary): Boolean =
        templateAfter(summary, keepingChanges = true)?.let { (stored, next) -> !sameTemplate(stored, next) } ?: false

    suspend fun updateTemplate(summary: LiftSummary) = writeTemplate(summary, keepingChanges = true)

    /** Lines are read again first, so what was edited elsewhere meanwhile stays. */
    private suspend fun writeTemplate(summary: LiftSummary, keepingChanges: Boolean) {
        val (stored, next) = templateAfter(summary, keepingChanges) ?: return
        if (next == stored) return
        repository.replaceLiftProgramItems(summary.session.programId ?: return, next)
        revision += 1
    }

    /** Remove a session just saved, and the workout filed with it. */
    suspend fun delete(summary: LiftSummary) {
        repository.deleteLiftSession(summary.session.id)
        deleteWorkout(summary.workout)
        revision += 1
    }

    companion object {
        /** The sport every logged session is filed under, the same as the importers use. */
        const val SPORT = "Strength Training"

        /**
         * Whether two versions of a template run the same. Writing a plain line out set by set is no change
         * in itself. Twin of Swift `LiftLogModel.sameTemplate`.
         */
        fun sameTemplate(a: List<LiftProgramItemRow>, b: List<LiftProgramItemRow>): Boolean =
            LiftTemplateDraft.lines(a) == LiftTemplateDraft.lines(b)
    }
}

/** A finished session, for the page shown after it. */
data class LiftSummary(
    val session: LiftSessionRow,
    val sets: List<LiftSetEntity>,
    /** How long it ran, without pauses. */
    val seconds: Int,
    val plan: List<LiftPlanItem> = emptyList(),
    val finished: List<LiftSessionController.FinishedSet> = emptyList(),
    val targets: List<List<LiftSetTarget>> = emptyList(),
) {
    /**
     * The workout filed with it. Strain and energy stay empty on purpose: the app fills them from the heart
     * rate the strap measured, never from typed sets.
     */
    val workout: WorkoutRow
        get() = WorkoutRow(
            deviceId = session.deviceId, startTs = session.startTs, endTs = session.endTs ?: session.startTs,
            sport = session.sport, source = "manual", durationS = seconds.toDouble(), notes = session.programName,
        )

    /** The sets that were done, by exercise, in the order they were first done. */
    val exercises: List<Pair<String, List<LiftSetEntity>>>
        get() = sets.filter { it.reps != 0 }.groupBy { it.exercise }.toList()

    /** Seconds spent inside sets. */
    val activeSeconds: Int get() = sets.sumOf { maxOf(0L, (it.endTs ?: 0) - (it.startTs ?: it.endTs ?: 0)) }.toInt()

    /** Warm-ups count in neither, as in every other strength figure. */
    val totalReps: Int get() = sets.filter { !it.isWarmup }.sumOf { it.reps ?: 0 }
    val totalKg: Double get() = sets.filter { !it.isWarmup }.sumOf { (it.weightKg ?: 0.0) * (it.reps ?: 0) }
}
