package com.noop.analytics

import org.json.JSONArray

/**
 * The bundled exercise names (`assets/exercise_catalog.json`, built by `Tools/exercise_catalog.py` from the
 * public-domain free-exercise-db) and the picker's search over them. A name here does not mean the app can
 * recognise that exercise: [ExerciseMatcher] only knows what the user has named. Twin of Swift
 * `ExerciseCatalog`.
 */
object ExerciseCatalog {
    data class Entry(val id: String, val name: String, val category: String, val equipment: String, val muscle: String)

    /** Read the bundled JSON; malformed input gives an empty list. Twin of Swift `ExerciseCatalog.parse`. */
    fun parse(json: String): List<Entry> = try {
        val array = JSONArray(json)
        (0 until array.length()).map { i ->
            val o = array.getJSONObject(i)
            Entry(o.getString("id"), o.getString("name"), o.getString("category"),
                o.getString("equipment"), o.getString("muscle"))
        }
    } catch (e: Exception) {
        emptyList()
    }

    /** The picker's list for what has been typed. Twin of Swift `ExerciseCatalog.search`. */
    fun search(query: String, entries: List<Entry>, recentIds: List<String> = emptyList()): List<Entry> {
        val words = splitWords(query)
        if (words.isEmpty()) {
            val byId = HashMap<String, Entry>()
            for (e in entries) byId[e.id] = e
            val out = ArrayList<Entry>()
            val used = HashSet<String>()
            for (id in recentIds) {
                val e = byId[id]
                if (e != null && id !in used) { out.add(e); used.add(id) }
            }
            for (e in entries.sortedWith(NAME_ORDER)) if (e.id !in used) out.add(e)
            return out
        }
        val joined = words.joinToString("")
        val ranked = ArrayList<Pair<Int, Entry>>()
        for (e in entries) {
            val compact = compactForm(e.name)
            val nameWords = splitWords(e.name)
            if (!(compact.contains(joined) || words.all { w -> nameWords.any { it.contains(w) } })) continue
            val rank = if (compact.startsWith(joined)) 0 else if (nameWords.any { it.startsWith(words[0]) }) 1 else 2
            ranked.add(rank to e)
        }
        return ranked.sortedWith(compareBy<Pair<Int, Entry>> { it.first }.then { a, b -> NAME_ORDER.compare(a.second, b.second) })
            .map { it.second }
    }

    /** Lower-case letters and digits only. Twin of Swift `ExerciseCatalog.compactForm`. */
    fun compactForm(text: String): String = text.lowercase().filter { isWordCharacter(it) }

    /** Lower-case runs of letters and digits. Twin of Swift `ExerciseCatalog.splitWords`. */
    private fun splitWords(text: String): List<String> =
        text.lowercase().split(Regex("[^a-z0-9]+")).filter { it.isNotEmpty() }

    /** ASCII letter or digit. Twin of Swift `ExerciseCatalog.isWordCharacter`. */
    private fun isWordCharacter(c: Char): Boolean = c in 'a'..'z' || c in '0'..'9'

    /** By name ignoring case, then by id. Twin of Swift `ExerciseCatalog.nameOrder`. */
    private fun nameOrder(a: Entry, b: Entry): Int {
        val x = a.name.lowercase()
        val y = b.name.lowercase()
        return if (x != y) x.compareTo(y) else a.id.compareTo(b.id)
    }

    private val NAME_ORDER = Comparator<Entry> { a, b -> nameOrder(a, b) }
}
