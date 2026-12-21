package com.noop.analytics

/**
 * Names a detected set by comparing it with sets the user has already named: personal template
 * matching, the workout-motion stage after [RepDetector]. Each named set is boiled down to a fingerprint
 * (wrist direction, one typical rep's shape on all six axes, per-axis spread, tempo) and a new set takes
 * the name of the closest one, or is "not sure" when nothing is close or two exercises tie.
 *
 * SHIP STATUS: instrumentation behind the Experimental workout-motion toggle; weights and thresholds are
 * unvalidated starting values checked on synthetic motion only. Must not feed any score.
 *
 * Twin of Swift `ExerciseMatcher`, pinned to its output bit for bit by `ExerciseMatcherTest`.
 */
object ExerciseMatcher {
    /** One 10 Hz point: the mean of 10 raw samples on each of [ax, ay, az, gx, gy, gz]. */
    data class Point(val atMs: Long, val values: DoubleArray)

    /** One named set in the user's library. */
    data class Example(val exerciseId: String, val vector: DoubleArray)

    /** The closest exercise for a set, and whether it is clear enough to say so. */
    data class Match(
        val exerciseId: String,
        val distance: Double,
        val runnerUpDistance: Double?,
        val confident: Boolean,
    )

    /** How a library does at naming its own sets, each judged against all the others. */
    data class Accuracy(val total: Int, val correct: Int, val confident: Int, val confidentCorrect: Int)

    data class Ranked(val exerciseId: String, val distance: Double)

    const val SHAPE_POINTS = 16
    const val VECTOR_LENGTH = 3 + 6 * 16 + 6 + 1
    const val RAW_SCALE = 4096.0
    const val GRAVITY_WEIGHT = 2.0
    const val TEMPO_WEIGHT = 0.5
    /** A match further than this fraction of the set's own [size] is "not sure". See the Swift twin. */
    const val CONFIDENT_DISTANCE = 0.6
    const val CONFIDENT_MARGIN = 0.15
    /** The cut-off when only one exercise is named. See the Swift twin. */
    const val SINGLE_EXERCISE_DISTANCE = 0.6
    /** How many points one rep's shape may shift against the other's when warping. */
    const val WARP_BAND = 3
    const val EXAMPLES_PER_EXERCISE = 100

    /** Average a 1-second raw buffer into ten 6-axis points. Twin of Swift `ExerciseMatcher.points`. */
    fun points(baseTs: Long, columns: ShortArray): List<Point> {
        if (columns.size != 600) return emptyList()
        val out = ArrayList<Point>(10)
        for (bin in 0 until 10) {
            val values = DoubleArray(6)
            for (axis in 0 until 6) {
                var sum = 0
                for (i in 0 until 10) sum += columns[axis * 100 + bin * 10 + i].toInt()
                values[axis] = sum.toDouble() / 10.0
            }
            out.add(Point(baseTs * 1000 + bin * 100L, values))
        }
        return out
    }

    /** The fingerprint of one set from its 10 Hz points and rep completion times, or null when there is
     *  not enough to go on. Twin of Swift `ExerciseMatcher.fingerprint`. */
    fun fingerprint(points: List<Point>, repMs: List<Long>): DoubleArray? {
        if (repMs.size < 3) return null
        val first = repMs.first()
        val last = repMs.last()
        if (last <= first) return null
        val window = points.filter { it.atMs >= first && it.atMs <= last && it.values.size == 6 }
        if (window.size < 2) return null
        val n = window.size.toDouble()

        val mean = DoubleArray(6)
        for (p in window) for (a in 0 until 6) mean[a] += p.values[a]
        for (a in 0 until 6) mean[a] /= n
        val norm = Math.sqrt(mean[0] * mean[0] + mean[1] * mean[1] + mean[2] * mean[2])
        if (!(norm > 0)) return null

        val spread = DoubleArray(6)
        for (p in window) {
            for (a in 0 until 6) {
                val d = p.values[a] - mean[a]
                spread[a] += d * d
            }
        }

        val shape = DoubleArray(6 * SHAPE_POINTS)
        val intervals = ArrayList<Long>()
        for (i in 1 until repMs.size) {
            val a = repMs[i - 1]
            val b = repMs[i]
            if (b <= a) continue
            intervals.add(b - a)
            for (axis in 0 until 6) {
                val samples = DoubleArray(SHAPE_POINTS)
                for (k in 0 until SHAPE_POINTS) {
                    val t = a + (b - a) * k.toLong() / SHAPE_POINTS.toLong()
                    samples[k] = valueAt(t, axis, window)
                }
                var axisMean = 0.0
                for (s in samples) axisMean += s
                axisMean /= SHAPE_POINTS.toDouble()
                for (k in 0 until SHAPE_POINTS) shape[axis * SHAPE_POINTS + k] += samples[k] - axisMean
            }
        }
        if (intervals.isEmpty()) return null
        val cycles = intervals.size.toDouble()
        val sorted = intervals.sorted()
        val tempoMs = if (sorted.size % 2 == 1) sorted[sorted.size / 2].toDouble()
        else (sorted[sorted.size / 2 - 1] + sorted[sorted.size / 2]).toDouble() / 2.0

        val vector = DoubleArray(VECTOR_LENGTH)
        var o = 0
        for (a in 0 until 3) vector[o++] = mean[a] / norm * GRAVITY_WEIGHT
        for (v in shape) vector[o++] = v / cycles / RAW_SCALE
        for (a in 0 until 6) vector[o++] = Math.sqrt(spread[a] / n) / RAW_SCALE
        vector[o] = tempoMs / 1000.0 * TEMPO_WEIGHT
        return vector
    }

    /** Distance between two fingerprints; infinite when lengths differ. The rep-shape block is compared by
     *  dynamic time warping and everything else point by point. Twin of Swift `ExerciseMatcher.distance`. */
    fun distance(a: DoubleArray, b: DoubleArray): Double {
        if (a.size != b.size) return Double.POSITIVE_INFINITY
        val shapeStart = 3
        val shapeEnd = 3 + 6 * SHAPE_POINTS
        val warped = a.size == VECTOR_LENGTH
        var sum = 0.0
        for (i in a.indices) {
            if (warped && i >= shapeStart && i < shapeEnd) continue
            val d = a[i] - b[i]
            sum += d * d
        }
        if (warped) sum += shapeWarpCost(a, b, shapeStart)
        return Math.sqrt(sum)
    }

    /** Smallest summed squared cost of lining up two rep shapes within `WARP_BAND` steps; never more than
     *  the point-by-point cost. Twin of Swift `ExerciseMatcher.shapeWarpCost`. */
    private fun shapeWarpCost(a: DoubleArray, b: DoubleArray, start: Int): Double {
        val n = SHAPE_POINTS
        val cost = DoubleArray(n * n) { Double.POSITIVE_INFINITY }
        for (i in 0 until n) {
            for (j in maxOf(0, i - WARP_BAND)..minOf(n - 1, i + WARP_BAND)) {
                var local = 0.0
                for (axis in 0 until 6) {
                    val d = a[start + axis * n + i] - b[start + axis * n + j]
                    local += d * d
                }
                var best = Double.POSITIVE_INFINITY
                if (i == 0 && j == 0) best = 0.0
                if (i > 0 && cost[(i - 1) * n + j] < best) best = cost[(i - 1) * n + j]
                if (j > 0 && cost[i * n + j - 1] < best) best = cost[i * n + j - 1]
                if (i > 0 && j > 0 && cost[(i - 1) * n + j - 1] < best) best = cost[(i - 1) * n + j - 1]
                cost[i * n + j] = local + best
            }
        }
        return cost[n * n - 1]
    }

    /** Every named exercise with its closest example's distance, closest first; ties by id.
     *  Twin of Swift `ExerciseMatcher.ranked`. */
    fun ranked(vector: DoubleArray, library: List<Example>): List<Ranked> {
        val best = HashMap<String, Double>()
        for (example in library) {
            val d = distance(vector, example.vector)
            val current = best[example.exerciseId]
            if (current != null && current <= d) continue
            best[example.exerciseId] = d
        }
        return best.map { Ranked(it.key, it.value) }
            .sortedWith(compareBy<Ranked> { it.distance }.thenBy { it.exerciseId })
    }

    /** How big a set's movement is: the length of its rep-shape and spread parts. A vector of any other
     *  length is measured whole. Twin of Swift `ExerciseMatcher.size`. */
    fun size(vector: DoubleArray): Double {
        val from = if (vector.size == VECTOR_LENGTH) 3 else 0
        val until = if (vector.size == VECTOR_LENGTH) VECTOR_LENGTH - 1 else vector.size
        var sum = 0.0
        for (i in from until until) sum += vector[i] * vector[i]
        return Math.sqrt(sum)
    }

    /** The best match for a set, or null when nothing has been named. Twin of Swift `ExerciseMatcher.match`. */
    fun match(vector: DoubleArray, library: List<Example>): Match? {
        val ranking = ranked(vector, library)
        val top = ranking.firstOrNull() ?: return null
        if (!top.distance.isFinite()) return null
        val runnerUp = if (ranking.size > 1) ranking[1].distance else null
        val cutoff = if (runnerUp == null) SINGLE_EXERCISE_DISTANCE else CONFIDENT_DISTANCE
        var confident = top.distance <= cutoff * size(vector)
        if (confident && runnerUp != null) {
            confident = runnerUp > 0 && (runnerUp - top.distance) / runnerUp >= CONFIDENT_MARGIN
        }
        return Match(top.exerciseId, top.distance, runnerUp, confident)
    }

    /** Name every example from all the others. Twin of Swift `ExerciseMatcher.leaveOneOut`. */
    fun leaveOneOut(library: List<Example>): Accuracy {
        var total = 0
        var correct = 0
        var confident = 0
        var confidentCorrect = 0
        for (i in library.indices) {
            val rest = library.filterIndexed { j, _ -> j != i }
            val m = match(library[i].vector, rest) ?: continue
            total += 1
            val right = m.exerciseId == library[i].exerciseId
            if (right) correct += 1
            if (m.confident) {
                confident += 1
                if (right) confidentCorrect += 1
            }
        }
        return Accuracy(total, correct, confident, confidentCorrect)
    }

    /** Linear interpolation of one axis at [t], held flat past either end.
     *  Twin of Swift `ExerciseMatcher.valueAt`. */
    private fun valueAt(t: Long, axis: Int, points: List<Point>): Double {
        val j = points.indexOfFirst { it.atMs >= t }
        if (j < 0) return points[points.size - 1].values[axis]
        if (j == 0 || points[j].atMs == t) return points[j].values[axis]
        val p = points[j - 1]
        val q = points[j]
        val f = (t - p.atMs).toDouble() / (q.atMs - p.atMs).toDouble()
        return p.values[axis] + (q.values[axis] - p.values[axis]) * f
    }
}
