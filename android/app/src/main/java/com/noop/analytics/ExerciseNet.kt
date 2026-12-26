package com.noop.analytics

import org.json.JSONObject

/**
 * A small general exercise classifier over the WHOOP 5/MG raw IMU. Twin of Swift `ExerciseNet`.
 *
 * [ExerciseMatcher] only knows exercises the user has already named. This model knows a fixed list of gym
 * exercises before the user names anything: a 1D convolutional network over 5-second windows of
 * accelerometer and gyroscope, trained offline on the Microsoft "Exercise Recognition from Wearable
 * Sensors" dataset (94 people, forearm IMU, CDLA-Permissive-2.0). Training tilted every window to a random
 * orientation, because the study's armband and a WHOOP strap do not share axes.
 *
 * SHIP STATUS: a default-off Experimental guess, about 8 in 10 five-second windows right on people the
 * model never saw. A set is saved under its guess, which the user can change with a tap; it must not feed any score.
 *
 * File layout, read by [load]: "NOOPXNET", a little-endian UInt32 header length, a UTF-8 JSON header, then
 * little-endian Float32 weights: each conv's [out][in][kernel] weights and [out] biases (batch norm
 * folded in), then the [classes][features] head and its [classes] biases. The forward pass runs in the same
 * order as the Swift twin, so logits match bit for bit.
 */
class ExerciseNet private constructor(
    val labels: List<Label>,
    val window: Int,
    val hop: Int,
    private val convs: List<Conv>,
    private val head: DoubleArray,
    private val headBias: DoubleArray,
) {
    /** One class: its training-data name and the bundled catalog id it maps to, null when none fits. */
    data class Label(val name: String, val catalogId: String?)

    /** The best guess over a stretch of motion; [probability] is the softmax of the window-averaged logits. */
    data class Guess(val classIndex: Int, val label: Label, val probability: Double, val windows: Int) {
        /** The catalog id to show as "likely", or null when the model is not sure enough, the guess is
         *  "not an exercise", or the catalog has no entry for it. Twin of Swift `ExerciseNet.Guess.suggestedId`. */
        val suggestedId: String? get() = if (probability >= SUGGEST_PROBABILITY) label.catalogId else null
    }

    /**
     * Follows one workout's motion and guesses the set in progress. Every raw buffer goes in through [add];
     * the last [HISTORY_ROWS] rows are kept so a set can include the seconds before the rep detector noticed
     * it. Between [startSet] and [endSet] each full window is scored once as it fills, and [guess] is the
     * softmax of the mean logits so far. Twin of Swift `ExerciseNet.Tracker`.
     */
    class Tracker(val net: ExerciseNet) {
        private val history = ArrayList<DoubleArray>()
        private var historyEndMs = 0L
        private val pending = ArrayList<DoubleArray>()
        private var inSet = false
        private val sum = DoubleArray(net.labels.size)
        private var windows = 0

        /** One second of raw columns stamped [baseTs] (seconds). Other sizes are ignored.
         *  Twin of Swift `ExerciseNet.Tracker.add`. */
        fun add(baseTs: Long, columns: ShortArray) {
            val rows = samples(columns)
            if (rows.isEmpty()) return
            history.addAll(rows)
            if (history.size > HISTORY_ROWS) history.subList(0, history.size - HISTORY_ROWS).clear()
            historyEndMs = baseTs * 1_000L + 1_000L
            if (inSet) feed(rows)
        }

        /** Begin a set the detector says started at [atMs], taking in the kept rows from then on.
         *  Twin of Swift `ExerciseNet.Tracker.startSet`. */
        fun startSet(atMs: Long) {
            inSet = true
            pending.clear()
            windows = 0
            for (k in sum.indices) sum[k] = 0.0
            val msPerRow = (1_000 / SAMPLE_RATE_HZ).toLong()
            val back = maxOf(0L, (historyEndMs - atMs) / msPerRow)
            feed(history.takeLast(minOf(back, history.size.toLong()).toInt()))
        }

        /** Stop scoring; the guess stays readable until the next [startSet]. Twin of Swift `ExerciseNet.Tracker.endSet`. */
        fun endSet() { inSet = false; pending.clear() }

        /** The guess for the current or last set, null until one full window has been scored.
         *  Twin of Swift `ExerciseNet.Tracker.guess`. */
        val guess: Guess? get() {
            if (windows == 0) return null
            val mean = DoubleArray(sum.size)
            var best = 0
            for (k in sum.indices) {
                mean[k] = sum[k] / windows.toDouble()
                if (mean[k] > mean[best]) best = k
            }
            var total = 0.0
            for (k in mean.indices) total += Math.exp(mean[k] - mean[best])
            return Guess(best, net.labels[best], 1.0 / total, windows)
        }

        /** Score every window that has filled. Twin of Swift `ExerciseNet.Tracker.feed`. */
        private fun feed(rows: List<DoubleArray>) {
            pending.addAll(rows)
            while (pending.size >= net.window) {
                val z = net.logits(pending.subList(0, net.window))
                if (z != null) {
                    for (k in sum.indices) sum[k] += z[k]
                    windows++
                }
                pending.subList(0, net.hop).clear()
            }
        }
    }

    private class Conv(val out: Int, val inputs: Int, val kernel: Int, val weights: DoubleArray, val bias: DoubleArray)

    /** Raw scores for one window of exactly [window] rows of 6 values; null for any other shape.
     *  Twin of Swift `ExerciseNet.logits`. */
    fun logits(rows: List<DoubleArray>): DoubleArray? {
        if (rows.size != window || rows.any { it.size != 6 }) return null
        var length = window
        var x = DoubleArray(6 * length)
        for (t in 0 until length) for (c in 0 until 6) x[c * length + t] = rows[t][c]
        for (conv in convs) {
            val pad = conv.kernel / 2
            val y = DoubleArray(conv.out * length)
            for (o in 0 until conv.out) {
                for (t in 0 until length) {
                    var acc = conv.bias[o]
                    for (i in 0 until conv.inputs) {
                        val wBase = (o * conv.inputs + i) * conv.kernel
                        val xBase = i * length
                        for (k in 0 until conv.kernel) {
                            val s = t + k - pad
                            if (s >= 0 && s < length) acc += conv.weights[wBase + k] * x[xBase + s]
                        }
                    }
                    y[o * length + t] = if (acc > 0) acc else 0.0
                }
            }
            val half = length / 2
            val pooled = DoubleArray(conv.out * half)
            for (o in 0 until conv.out) {
                for (t in 0 until half) {
                    val a = y[o * length + 2 * t]
                    val b = y[o * length + 2 * t + 1]
                    pooled[o * half + t] = if (a > b) a else b
                }
            }
            x = pooled
            length = half
        }
        val features = convs.last().out
        val mean = DoubleArray(features)
        for (f in 0 until features) {
            var sum = 0.0
            for (t in 0 until length) sum += x[f * length + t]
            mean[f] = sum / length.toDouble()
        }
        val out = DoubleArray(labels.size)
        for (k in labels.indices) {
            var acc = headBias[k]
            for (f in 0 until features) acc += head[k * features + f] * mean[f]
            out[k] = acc
        }
        return out
    }

    companion object {
        /** Samples per second the model reads; [samples] halves the strap's 100 Hz. */
        const val SAMPLE_RATE_HZ = 50
        /** Gyro is fed in hundreds of °/s so it sits on the same scale as accel in g. */
        const val GYRO_DIVISOR = 100.0
        /** The class meaning "not an exercise". */
        const val REST_LABEL = "Not exercise"
        /** The least probability at which a guess is shown. A starting value, not tuned on a strap. */
        const val SUGGEST_PROBABILITY = 0.5
        /** Ten seconds of 50 Hz rows, kept by [Tracker]. */
        const val HISTORY_ROWS = 500

        /** Parse a model file. Anything malformed, truncated or with leftover bytes gives null.
         *  Twin of Swift `ExerciseNet.load`. */
        fun load(bytes: ByteArray): ExerciseNet? {
            try {
                if (bytes.size < 12 || String(bytes, 0, 8, Charsets.US_ASCII) != "NOOPXNET") return null
                val headerLength = u32(bytes, 8)
                if (headerLength <= 0 || 12 + headerLength > bytes.size) return null
                val header = JSONObject(String(bytes, 12, headerLength.toInt(), Charsets.UTF_8))
                val window = header.getInt("window")
                val hop = header.getInt("hop")
                if (window <= 0 || hop <= 0) return null
                val convSpecs = header.getJSONArray("conv")
                val classSpecs = header.getJSONArray("classes")
                if (convSpecs.length() == 0 || classSpecs.length() == 0) return null
                val payload = bytes.size - 12 - headerLength.toInt()
                if (payload % 4 != 0) return null
                val floats = DoubleArray(payload / 4)
                var offset = 12 + headerLength.toInt()
                for (n in floats.indices) {
                    floats[n] = java.lang.Float.intBitsToFloat(u32(bytes, offset).toInt()).toDouble()
                    offset += 4
                }
                val shapes = ArrayList<IntArray>()
                var channels = 6
                for (i in 0 until convSpecs.length()) {
                    val spec = convSpecs.getJSONObject(i)
                    val out = spec.getInt("out")
                    val inputs = spec.getInt("in")
                    val kernel = spec.getInt("kernel")
                    if (out <= 0 || inputs != channels || kernel <= 0 || kernel % 2 != 1) return null
                    shapes.add(intArrayOf(out, inputs, kernel))
                    channels = out
                }
                val labels = (0 until classSpecs.length()).map { i ->
                    val spec = classSpecs.getJSONObject(i)
                    Label(spec.getString("name"), if (spec.isNull("catalogId")) null else spec.getString("catalogId"))
                }
                var needed = labels.size * channels + labels.size
                for (shape in shapes) needed += shape[0] * shape[1] * shape[2] + shape[0]
                if (needed != floats.size) return null
                var cursor = 0
                val convs = ArrayList<Conv>()
                for (shape in shapes) {
                    val n = shape[0] * shape[1] * shape[2]
                    val w = floats.copyOfRange(cursor, cursor + n); cursor += n
                    val b = floats.copyOfRange(cursor, cursor + shape[0]); cursor += shape[0]
                    convs.add(Conv(shape[0], shape[1], shape[2], w, b))
                }
                val head = floats.copyOfRange(cursor, cursor + labels.size * channels); cursor += labels.size * channels
                val headBias = floats.copyOfRange(cursor, cursor + labels.size)
                return ExerciseNet(labels, window, hop, convs, head, headBias)
            } catch (e: Exception) {
                return null
            }
        }

        /**
         * One second of stored raw columns ([ax×100 … gz×100], strap units) as 50 rows of
         * [ax, ay, az, gx, gy, gz] in g and hundreds of °/s, each the mean of two samples.
         * Anything but 600 values gives an empty list. Twin of Swift `ExerciseNet.samples(columns:)`.
         */
        fun samples(columns: ShortArray): List<DoubleArray> {
            if (columns.size != 600) return emptyList()
            val accelScale = 1.0 / 4096.0
            val gyroScale = 2000.0 / 32768.0 / GYRO_DIVISOR
            return (0 until 50).map { r ->
                DoubleArray(6) { c ->
                    val scale = if (c < 3) accelScale else gyroScale
                    val a = columns[c * 100 + 2 * r].toDouble() * scale
                    val b = columns[c * 100 + 2 * r + 1].toDouble() * scale
                    (a + b) * 0.5
                }
            }
        }

        /** Little-endian UInt32 at [o]. Twin of Swift `ExerciseNet.u32`. */
        private fun u32(b: ByteArray, o: Int): Long =
            (b[o].toLong() and 0xff) or ((b[o + 1].toLong() and 0xff) shl 8) or
                ((b[o + 2].toLong() and 0xff) shl 16) or ((b[o + 3].toLong() and 0xff) shl 24)
    }
}
