package com.noop.analytics

// RepDetector.kt — live rep and set detection over the WHOOP 5/MG 100 Hz raw IMU (workout motion).
// Kotlin twin of StrandAnalytics/RepDetector.swift: same constants, same steps, same order of
// arithmetic, pinned bit for bit to the Swift output by RepDetectorTest. See the Swift file for the full
// method notes, including the steady-rhythm start and the walking (footstep jolt) gate. Instrumentation behind the Experimental workout-motion toggle; validated on synthetic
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
    private val jolts = ArrayDeque<Boolean>()
    /** Whether the point [step] is about to take carries a jolt; set by [ingest] just before. */
    private var jolted = false

    /** True while the recent motion looks like walking, so it is not being counted. */
    var isWalking = false
        private set

    /** Reps seen that have not yet opened a set: movement the detector is watching. */
    val pendingReps: Int get() = candidates.size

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
            var jolt = 0
            for (axis in 0 until 3) {
                for (i in bin * 10 until (bin + 1) * 10) {
                    if (i < 1 || i > 98) continue
                    val d = columns[axis * 100 + i + 1].toInt() - 2 * columns[axis * 100 + i].toInt() +
                        columns[axis * 100 + i - 1].toInt()
                    jolt += kotlin.math.abs(d)
                }
            }
            jolted = jolt >= JOLT_THRESHOLD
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

    /** Drop the set in progress without ending it, for a set the user says was not one. Its number is used
     *  again by the next set. Twin of Swift `RepDetector.discardSet`. */
    fun discardSet() {
        if (!setActive) return
        setActive = false
        setNumber -= 1
        setReps = 0
        lockedAxis = null
        high = null
        riseMs = null
        candidates = mutableListOf()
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
            jolts.clear()
            if (!setActive) lockedAxis = null
        }
        lastPointMs = t
        jolts.addLast(jolted)
        if (jolts.size > WINDOW_POINTS) jolts.removeFirst()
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
        var joltCount = 0
        for (j in jolts) if (j) joltCount += 1
        isWalking = joltCount >= WALKING_JOLTS && range < WALKING_MAX_RANGE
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
            if (isWalking) {
                if (!setActive) candidates = mutableListOf()
                return events
            }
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
                    val n = candidates.size
                    val a = candidates[n - 2].doneMs - candidates[n - 3].doneMs
                    val b = candidates[n - 1].doneMs - candidates[n - 2].doneMs
                    if (maxOf(a, b) > STEADY_RATIO * minOf(a, b)) {
                        candidates.removeAt(0)
                        return events
                    }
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
        /** Summed absolute second differences over one point's 10 samples, all axes, that mark a jolt. */
        const val JOLT_THRESHOLD = 2_400
        /** Jolted points in the 4-second window that, with a small swing, mean walking. */
        const val WALKING_JOLTS = 6
        /** The swing below which jolting motion is walking rather than exercise: 1 g. */
        const val WALKING_MAX_RANGE = 4096.0
        /** The opening reps' longest gap may be at most this many times their shortest. */
        const val STEADY_RATIO = 2L
    }
}
