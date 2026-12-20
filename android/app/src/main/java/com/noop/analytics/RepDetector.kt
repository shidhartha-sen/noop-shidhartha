package com.noop.analytics

// RepDetector.kt — live rep and set detection over the WHOOP 5/MG 100 Hz raw IMU (workout motion).
// Kotlin twin of StrandAnalytics/RepDetector.swift: same constants, same steps, same order of
// arithmetic, pinned bit for bit to the Swift output by RepDetectorTest. See the Swift file for the full
// method notes. Instrumentation behind the Experimental workout-motion toggle; validated on synthetic
// signals only, and it must not feed any score.

/** Streaming rep and set detector. Twin of Swift `RepDetector`. */
class RepDetector {
    /** What the detector reports, in time order. [reps] is the number of this rep for [Kind.REP] and the
     *  set's total for [Kind.SET_END]. [set] is 1-based. */
    data class Event(val kind: Kind, val set: Int, val reps: Int, val atMs: Long)

    enum class Kind(val raw: String) { SET_START("setStart"), REP("rep"), SET_END("setEnd") }

    private class Candidate(val riseMs: Long, val doneMs: Long)

    private val axes = List(3) { ArrayDeque<Double>() }
    private var lockedAxis: Int? = null
    private var high: Boolean? = null
    private var riseMs: Long? = null
    private var lastCompletionMs: Long? = null
    private var candidates = mutableListOf<Candidate>()
    private var setActive = false
    private var setNumber = 0
    private var setReps = 0
    private var lastRepMs = 0L
    private var lastPointMs: Long? = null

    /** Feed one 1-second buffer: [baseTs] is its strap unix second and [columns] the raw i16 layout
     *  [ax×100, ay×100, az×100, gx×100, gy×100, gz×100]. Returns what happened during it, oldest first.
     *  A buffer of the wrong size is ignored. */
    fun ingest(baseTs: Long, columns: ShortArray): List<Event> {
        if (columns.size != 600) return emptyList()
        val events = mutableListOf<Event>()
        for (bin in 0 until POINTS_PER_SECOND) {
            val point = DoubleArray(3) { axis ->
                var sum = 0
                for (i in bin * 10 until (bin + 1) * 10) sum += columns[axis * 100 + i].toInt()
                sum.toDouble() / 10.0
            }
            events += step(baseTs * 1_000L + bin * 100L, point)
        }
        return events
    }

    /** Close a set still open, for when the workout ends. Returns its end event, or nothing. */
    fun finish(): List<Event> {
        if (!setActive) return emptyList()
        setActive = false
        return listOf(Event(Kind.SET_END, setNumber, setReps, lastRepMs))
    }

    private fun step(t: Long, point: DoubleArray): List<Event> {
        val events = mutableListOf<Event>()
        val last = lastPointMs
        if (last != null && t - last > DATA_GAP_MS) {
            if (setActive && t - lastRepMs > SET_END_PAUSE_MS) events += finish()
            axes.forEach { it.clear() }
            high = null
            riseMs = null
            lastCompletionMs = null
            candidates = mutableListOf()
            if (!setActive) lockedAxis = null
        }
        lastPointMs = t
        for (axis in 0 until 3) {
            axes[axis].addLast(point[axis])
            if (axes[axis].size > WINDOW_POINTS) axes[axis].removeFirst()
        }
        if (setActive && t - lastRepMs > SET_END_PAUSE_MS) {
            events += finish()
            lockedAxis = null
            high = null
            riseMs = null
            candidates = mutableListOf()
        }
        if (axes[0].size < MINIMUM_POINTS) return events

        var axis = 0
        var bestRange = -1.0
        for (a in 0 until 3) {
            val range = axes[a].max() - axes[a].min()
            if (range > bestRange) { bestRange = range; axis = a }
        }
        lockedAxis?.let { axis = it }
        val low = axes[axis].min()
        val top = axes[axis].max()
        val range = top - low
        if (range < MINIMUM_RANGE) {
            high = null
            riseMs = null
            return events
        }
        val mid = (top + low) / 2.0
        val band = range * 0.25
        val value = point[axis]

        val isHigh = high
        if (isHigh == null) {
            if (value > mid + band) high = true else if (value < mid - band) high = false
            return events
        }
        if (!isHigh && value > mid + band) {
            high = true
            riseMs = t
        } else if (isHigh && value < mid - band) {
            high = false
            val rise = riseMs ?: return events
            riseMs = null
            val previous = lastCompletionMs
            if (previous != null && t - previous < MINIMUM_REP_MS) return events
            lastCompletionMs = t
            if (setActive) {
                setReps += 1
                lastRepMs = t
                events += Event(Kind.REP, setNumber, setReps, t)
            } else {
                candidates.add(Candidate(rise, t))
                if (candidates.size >= 2 && t - candidates[candidates.size - 2].doneMs > MAXIMUM_REP_GAP_MS) {
                    candidates = mutableListOf(Candidate(rise, t))
                }
                if (candidates.size >= REPS_TO_START_SET) {
                    setActive = true
                    setNumber += 1
                    lockedAxis = axis
                    events += Event(Kind.SET_START, setNumber, 0, candidates[0].riseMs)
                    candidates.forEachIndexed { index, c -> events += Event(Kind.REP, setNumber, index + 1, c.doneMs) }
                    setReps = candidates.size
                    lastRepMs = t
                    candidates = mutableListOf()
                }
            }
        }
        return events
    }

    companion object {
        /** Points per second after averaging 10 samples each. */
        const val POINTS_PER_SECOND = 10
        /** Points the axis choice and the midline look back over: 4 seconds. */
        const val WINDOW_POINTS = 40
        /** Points needed before anything is judged: 2 seconds. */
        const val MINIMUM_POINTS = 20
        /** Smallest swing, in accelerometer LSB (4096 = 1 g), that counts as movement: 0.25 g. */
        const val MINIMUM_RANGE = 1024.0
        /** Reps closer together than this are noise, not reps. */
        const val MINIMUM_REP_MS = 500L
        /** Steady reps that open a set. */
        const val REPS_TO_START_SET = 3
        /** Longest gap between those opening reps. */
        const val MAXIMUM_REP_GAP_MS = 6_000L
        /** Stillness that ends a set. */
        const val SET_END_PAUSE_MS = 5_000L
        /** A gap in the data longer than this starts the window over. */
        const val DATA_GAP_MS = 2_000L
    }
}
