package com.noop.lift

import com.noop.data.LiftMuscle
import com.noop.data.LiftSetPlan
import org.json.JSONArray
import org.json.JSONObject

/**
 * Crash-safety for a running gym session: written on every change and read back at launch, so a crash, a
 * call or a flat battery costs nothing. Twin of Swift `LiftSessionPersistence`; the field names match, and
 * the text never leaves the phone it was written on.
 */
object LiftSessionPersistence {
    /** What is needed to go on with a session and still save it after a relaunch. */
    data class Snapshot(
        val engine: LiftSessionEngine,
        val programId: String? = null,
        val programName: String? = null,
        val pendingValues: Map<LiftSlot, LiftSessionController.PendingSetValues> = emptyMap(),
        val pendingWarmups: Set<LiftSlot> = emptySet(),
    )

    fun encode(s: Snapshot): String = JSONObject().apply {
        val e = s.engine
        put("startSec", e.startTs)
        putOpt("programId", s.programId)
        putOpt("programName", s.programName)
        put("plan", JSONArray(e.plan.map(::line)))
        put("stage", box(e.stage))
        put("sets", JSONArray(e.sets.map { set ->
            slot(set.slot).apply {
                putOpt("weightKg", set.weightKg)
                putOpt("reps", set.reps)
                putOpt("rpe", set.rpe)
                put("isWarmup", set.isWarmup)
                put("startTs", set.startTs)
                put("endTs", set.endTs)
                putOpt("restSec", set.restSec)
            }
        }))
        put("stageStartedAt", e.stageStartedAt)
        put("pendingValues", JSONArray(s.pendingValues.map { (at, v) ->
            slot(at).apply {
                putOpt("weightKg", v.weightKg)
                putOpt("reps", v.reps)
                putOpt("rpe", v.rpe)
            }
        }))
        put("pendingWarmups", JSONArray(s.pendingWarmups.map(::slot)))
        putOpt("pausedAt", e.pausedAt)
        if (e.pausedSec > 0) put("pausedSec", e.pausedSec)
    }.toString()

    /** Null for anything that is not a session worth going on with, so a corrupt write is "no session". */
    fun decode(text: String?, now: Long): Snapshot? = runCatching {
        val o = JSONObject(text ?: return null)
        val start = o.getLong("startSec")
        if (start <= 1_000_000_000 || start >= now + 86_400) return null
        val plan = o.objects("plan").map(::line).ifEmpty { return null }
        Snapshot(
            engine = LiftSessionEngine(
                plan = plan,
                startTs = start,
                stage = unbox(o.getJSONObject("stage")),
                sets = o.objects("sets").map {
                    LiftRecordedSet(
                        it.getInt("exerciseIndex"), it.getInt("setIndex"), it.double("weightKg"), it.int("reps"),
                        it.double("rpe"), it.optBoolean("isWarmup"), it.getLong("startTs"), it.getLong("endTs"),
                        it.int("restSec"),
                    )
                },
                stageStartedAt = o.getLong("stageStartedAt"),
                pausedAt = o.optLong("pausedAt").takeIf { o.has("pausedAt") },
                pausedSec = maxOf(0L, o.optLong("pausedSec")),
            ),
            programId = o.text("programId"),
            programName = o.text("programName"),
            pendingValues = o.objects("pendingValues").associate {
                slot(it) to LiftSessionController.PendingSetValues(it.double("weightKg"), it.int("reps"), it.double("rpe"))
            },
            pendingWarmups = o.objects("pendingWarmups").map(::slot).toSet(),
        )
    }.getOrNull()

    private fun line(l: LiftPlanItem) = JSONObject().apply {
        put("exercise", l.exercise)
        putOpt("primaryMuscle", l.primaryMuscle?.name)
        put("secondaryMuscles", JSONArray(l.secondaryMuscles.map { it.name }))
        put("targetSets", l.targetSets)
        put("restSec", l.restSec)
        putOpt("targetRepsLow", l.targetRepsLow)
        putOpt("targetRepsHigh", l.targetRepsHigh)
        putOpt("targetRpe", l.targetRpe)
        putOpt("targetWeightKg", l.targetWeightKg)
        putOpt("note", l.note)
        putOpt("programItemId", l.programItemId)
        if (l.addedInSession) put("addedInSession", true)
        putOpt("setPlan", LiftSetPlan.encode(l.setPlan))
        if (l.linkedToNext) put("linkedToNext", true)
    }

    private fun line(o: JSONObject) = LiftPlanItem(
        exercise = o.getString("exercise"),
        primaryMuscle = LiftMuscle.fromRaw(o.text("primaryMuscle")),
        secondaryMuscles = o.optJSONArray("secondaryMuscles")
            ?.let { a -> List(a.length()) { LiftMuscle.fromRaw(a.optString(it)) }.filterNotNull() }.orEmpty(),
        targetSets = maxOf(1, o.getInt("targetSets")),
        restSec = maxOf(0, o.getInt("restSec")),
        targetRepsLow = o.int("targetRepsLow"),
        targetRepsHigh = o.int("targetRepsHigh"),
        targetRpe = o.double("targetRpe"),
        targetWeightKg = o.double("targetWeightKg"),
        note = o.text("note"),
        programItemId = o.text("programItemId"),
        addedInSession = o.optBoolean("addedInSession"),
        setPlan = LiftSetPlan.decode(o.text("setPlan")),
        linkedToNext = o.optBoolean("linkedToNext"),
    )

    private fun slot(s: LiftSlot) = JSONObject().put("exerciseIndex", s.exerciseIndex).put("setIndex", s.setIndex)
    private fun slot(o: JSONObject) = LiftSlot(o.getInt("exerciseIndex"), o.getInt("setIndex"))

    private fun box(stage: LiftStage): JSONObject {
        fun at(kind: String, slot: LiftSlot) =
            JSONObject().put("kind", kind).put("item", slot.exerciseIndex).put("set", slot.setIndex)
        return when (stage) {
            LiftStage.Warmup -> JSONObject().put("kind", "warmup")
            is LiftStage.Working -> at("working", stage.slot)
            is LiftStage.Resting -> at("resting", stage.slot).put("endsAt", stage.endsAt)
            LiftStage.Finished -> JSONObject().put("kind", "finished")
        }
    }

    /** Anything unrecognised is the warm-up: every completed set is kept, only the cursor is forgotten. */
    private fun unbox(o: JSONObject): LiftStage {
        val item = o.int("item")
        val set = o.int("set")
        val slot = if (item != null && set != null) LiftSlot(item, set) else null
        return when (o.optString("kind")) {
            "working" -> slot?.let { LiftStage.Working(it) }
            "resting" -> slot?.takeIf { o.has("endsAt") }?.let { LiftStage.Resting(it, o.getLong("endsAt")) }
            "finished" -> LiftStage.Finished
            else -> null
        } ?: LiftStage.Warmup
    }

    private fun JSONObject.objects(key: String): List<JSONObject> =
        optJSONArray(key)?.let { a -> List(a.length()) { a.getJSONObject(it) } }.orEmpty()

    private fun JSONObject.text(key: String): String? = if (isNull(key)) null else getString(key)
    private fun JSONObject.int(key: String): Int? = if (isNull(key)) null else getInt(key)
    private fun JSONObject.double(key: String): Double? = if (isNull(key)) null else getDouble(key)
}
