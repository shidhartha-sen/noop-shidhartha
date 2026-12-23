package com.noop.analytics

import org.json.JSONArray
import org.json.JSONObject

/**
 * What the user says happened in a recorded workout, span by span. A label marks one stretch of a
 * workout's raw motion either as an exercise with a rep count, or as not an exercise. It is the ground
 * truth a later model learns from, and how the user fixes a set the rep counter missed or one it found in
 * walking about. Labels only point at the raw-data session holding the motion. Twin of Swift
 * `WorkoutLabels`; both read and write the same JSON.
 */
object WorkoutLabels {
    /** One labelled stretch. [exerciseId] null means not an exercise, stored with 0 reps. */
    data class Label(
        val id: String,
        val sessionId: String,
        val startMs: Long,
        val endMs: Long,
        val exerciseId: String?,
        val reps: Int,
        val createdAt: Long,
    ) {
        val isExercise: Boolean get() = exerciseId != null
    }

    /** Most reps a label may claim; anything above is a typing slip. */
    const val MAXIMUM_REPS = 999

    /** Add a label, replacing whatever it overlaps in the same session. Twin of Swift `WorkoutLabels.adding`. */
    fun adding(added: Label, labels: List<Label>): List<Label> {
        if (added.endMs <= added.startMs || added.reps > MAXIMUM_REPS) return labels
        val label = cleaned(added)
        val kept = labels.filter { other ->
            other.id != label.id &&
                !(other.sessionId == label.sessionId && other.startMs < label.endMs && label.startMs < other.endMs)
        }
        return ordered(kept + label)
    }

    /** Drop a label. Twin of Swift `WorkoutLabels.removing`. */
    fun removing(id: String, labels: List<Label>): List<Label> = labels.filter { it.id != id }

    /** Drop every label on one session. Twin of Swift `WorkoutLabels.removingSession`. */
    fun removingSession(sessionId: String, labels: List<Label>): List<Label> = labels.filter { it.sessionId != sessionId }

    /** One session's labels, earliest first. Twin of Swift `WorkoutLabels.inSession`. */
    fun inSession(sessionId: String, labels: List<Label>): List<Label> = ordered(labels.filter { it.sessionId == sessionId })

    /** The label covering at least half of a detected set, the most covering first. Twin of Swift `WorkoutLabels.covering`. */
    fun covering(sessionId: String, startMs: Long, endMs: Long, labels: List<Label>): Label? {
        val length = maxOf(endMs - startMs, 1L)
        var best: Label? = null
        var bestOverlap = 0L
        for (label in inSession(sessionId, labels)) {
            val overlap = minOf(endMs, label.endMs) - maxOf(startMs, label.startMs)
            if (overlap * 2 < length || overlap <= 0) continue
            if (best == null || overlap > bestOverlap) { best = label; bestOverlap = overlap }
        }
        return best
    }

    /** Read the labels file; missing or damaged is no labels. Twin of Swift `WorkoutLabels.decode`. */
    fun decode(json: String): List<Label> = try {
        val array = JSONObject(json).getJSONArray("labels")
        ordered((0 until array.length()).map { i ->
            val o = array.getJSONObject(i)
            Label(
                id = o.getString("id"),
                sessionId = o.getString("sessionId"),
                startMs = o.getLong("startMs"),
                endMs = o.getLong("endMs"),
                exerciseId = if (!o.has("exerciseId") || o.isNull("exerciseId")) null else o.getString("exerciseId"),
                reps = o.getInt("reps"),
                createdAt = o.getLong("createdAt"),
            )
        }.filter { it.endMs > it.startMs }.map(::cleaned))
    } catch (e: Exception) {
        emptyList()
    }

    /** The labels file's text, keys sorted. Twin of Swift `WorkoutLabels.encode`. */
    fun encode(labels: List<Label>): String {
        val sb = StringBuilder("{\"labels\":[")
        ordered(labels).forEachIndexed { i, l ->
            if (i > 0) sb.append(',')
            sb.append("{\"createdAt\":").append(l.createdAt)
            sb.append(",\"endMs\":").append(l.endMs)
            l.exerciseId?.let { sb.append(",\"exerciseId\":").append(JSONObject.quote(it)) }
            sb.append(",\"id\":").append(JSONObject.quote(l.id))
            sb.append(",\"reps\":").append(l.reps)
            sb.append(",\"sessionId\":").append(JSONObject.quote(l.sessionId))
            sb.append(",\"startMs\":").append(l.startMs)
            sb.append('}')
        }
        return sb.append("],\"version\":1}").toString()
    }

    /** No reps on a stretch that was not an exercise, and none below zero. Twin of Swift `WorkoutLabels.cleaned`. */
    internal fun cleaned(label: Label): Label =
        label.copy(reps = if (label.exerciseId == null) 0 else maxOf(0, label.reps))

    /** By session, then start, then id. Twin of Swift `WorkoutLabels.ordered`. */
    internal fun ordered(labels: List<Label>): List<Label> =
        labels.sortedWith(compareBy<Label> { it.sessionId }.thenBy { it.startMs }.thenBy { it.id })
}
