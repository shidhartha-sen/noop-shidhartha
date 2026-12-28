package com.noop.analytics

import org.json.JSONArray
import org.json.JSONObject

/**
 * The user's own sets, named and not yet named, that [ExerciseMatcher] learns from. A set is kept under the
 * app's guess when it had one, but only a name the user gave becomes an example. Each exercise keeps
 * at most [ExerciseMatcher.EXAMPLES_PER_EXERCISE] fingerprints (most recently named win) and at most
 * [PENDING_LIMIT] for sets the user has not named. A set past those limits loses its fingerprint and keeps its
 * name, reps and times, so a workout's exercise log never loses a set. Only fingerprints
 * and set times are kept; the raw motion stays in the raw-data session. Twin of Swift `ExerciseLibrary`;
 * both read and write the same JSON.
 */
object ExerciseLibrary {
    data class Entry(
        val id: String,
        /** Catalog id: the user's name, or the app's guess while [namedAt] is null. Null when neither. */
        val exerciseId: String?,
        val createdAt: Long,
        /** Unix seconds the user named it, null until then. */
        val namedAt: Long?,
        val sessionId: String,
        val startMs: Long,
        val endMs: Long,
        val reps: Int,
        /** The set's fingerprint. Empty once newer sets have used up the limit, and then it teaches nothing. */
        val vector: DoubleArray,
    ) {
        /** Whether the user named it, so it can teach the matcher. Twin of Swift `Entry.isUserNamed`. */
        val isUserNamed: Boolean get() = exerciseId != null && namedAt != null
    }

    /** Fingerprints kept for sets the user has not named. The oldest go first. */
    const val PENDING_LIMIT = 200

    /** Add a newly detected set, keeping any name it came with. Twin of Swift `ExerciseLibrary.adding`. */
    fun adding(entry: Entry, entries: List<Entry>): List<Entry> =
        capped(entries.filter { it.id != entry.id } + entry)

    /** Name (or rename) a set; null puts it back to waiting. Twin of Swift `ExerciseLibrary.naming`. */
    fun naming(id: String, exerciseId: String?, now: Long, entries: List<Entry>): List<Entry> =
        capped(entries.map { if (it.id == id) it.copy(exerciseId = exerciseId, namedAt = if (exerciseId == null) null else now) else it })

    /** Drop a set. Twin of Swift `ExerciseLibrary.removing`. */
    fun removing(id: String, entries: List<Entry>): List<Entry> = entries.filter { it.id != id }

    /** The sets the user named, as matcher examples. Twin of Swift `ExerciseLibrary.examples`. */
    fun examples(entries: List<Entry>): List<ExerciseMatcher.Example> =
        entries.filter { it.isUserNamed && it.vector.isNotEmpty() }.mapNotNull { e -> e.exerciseId?.let { ExerciseMatcher.Example(it, e.vector) } }

    /** Exercise ids by when last named, most recent first. Twin of Swift `ExerciseLibrary.recentExerciseIds`. */
    fun recentExerciseIds(entries: List<Entry>): List<String> {
        val latest = HashMap<String, Long>()
        for (e in entries) {
            val ex = e.exerciseId ?: continue
            val at = e.namedAt ?: continue
            val current = latest[ex]
            if (current != null && current >= at) continue
            latest[ex] = at
        }
        return latest.entries.sortedWith(compareByDescending<Map.Entry<String, Long>> { it.value }.thenBy { it.key }).map { it.key }
    }

    /** The sets that overlap a workout's window, earliest first. Twin of Swift `ExerciseLibrary.during`. */
    fun during(startMs: Long, endMs: Long, entries: List<Entry>): List<Entry> =
        entries.filter { it.startMs < endMs && it.endMs > startMs }.sortedWith(compareBy<Entry> { it.startMs }.thenBy { it.id })

    /** Every set in original order, with fingerprints only on the newest per exercise and the newest the user has
     *  not named. Twin of Swift `ExerciseLibrary.capped`. */
    fun capped(entries: List<Entry>): List<Entry> {
        val groups = LinkedHashMap<String, MutableList<Entry>>()
        for (e in entries) if (e.vector.isNotEmpty()) groups.getOrPut(if (e.isUserNamed) e.exerciseId ?: "" else "") { ArrayList() }.add(e)
        val keep = HashSet<String>()
        for ((key, group) in groups) {
            val limit = if (key.isEmpty()) PENDING_LIMIT else ExerciseMatcher.EXAMPLES_PER_EXERCISE
            val newest = group.sortedWith { x, y ->
                val a = x.namedAt ?: x.createdAt
                val b = y.namedAt ?: y.createdAt
                if (a != b) b.compareTo(a) else y.id.compareTo(x.id)
            }
            for (e in newest.take(limit)) keep.add(e.id)
        }
        return entries.map { if (it.vector.isEmpty() || it.id in keep) it else it.copy(vector = DoubleArray(0)) }
    }

    /** Read the library file; missing or damaged is empty. Twin of Swift `ExerciseLibrary.decode`. */
    fun decode(json: String): List<Entry> = try {
        val sets = JSONObject(json).getJSONArray("sets")
        (0 until sets.length()).map { i ->
            val o = sets.getJSONObject(i)
            val v = o.getJSONArray("vector")
            Entry(
                id = o.getString("id"),
                exerciseId = if (o.isNull("exerciseId") || !o.has("exerciseId")) null else o.getString("exerciseId"),
                createdAt = o.getLong("createdAt"),
                namedAt = if (o.isNull("namedAt") || !o.has("namedAt")) null else o.getLong("namedAt"),
                sessionId = o.getString("sessionId"),
                startMs = o.getLong("startMs"),
                endMs = o.getLong("endMs"),
                reps = o.getInt("reps"),
                vector = DoubleArray(v.length()) { v.getDouble(it) },
            )
        }
    } catch (e: Exception) {
        emptyList()
    }

    /** The library file's text. Twin of Swift `ExerciseLibrary.encode`. */
    fun encode(entries: List<Entry>): String {
        val sets = JSONArray()
        for (e in entries) {
            val o = JSONObject()
            o.put("id", e.id)
            e.exerciseId?.let { o.put("exerciseId", it) }
            o.put("createdAt", e.createdAt)
            e.namedAt?.let { o.put("namedAt", it) }
            o.put("sessionId", e.sessionId)
            o.put("startMs", e.startMs)
            o.put("endMs", e.endMs)
            o.put("reps", e.reps)
            o.put("vector", JSONArray().apply { e.vector.forEach { put(it) } })
            sets.put(o)
        }
        return JSONObject().put("version", 1).put("sets", sets).toString()
    }
}
