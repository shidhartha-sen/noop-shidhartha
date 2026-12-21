package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Pins [ExerciseMatcher] to the Swift twin bit for bit. The generator is an integer-only port of the one
 * in `ExerciseMatcherTests.swift`, and [EXPECTED] is that file's oracle output pasted verbatim.
 */
class ExerciseMatcherTest {
    private class Kind(val id: String, val gravity: IntArray, val amp: IntArray, val shift: IntArray)

    private val curl = Kind("curl", intArrayOf(0, -3500, 2100), intArrayOf(0, 1800, 1500, 2500, 0, 0), intArrayOf(0, 0, 1, 0, 0, 0))
    private val squat = Kind("squat", intArrayOf(4000, 0, 800), intArrayOf(1200, 0, 300, 300, 300, 0), intArrayOf(0, 0, 2, 0, 1, 0))
    private val press = Kind("press", intArrayOf(-3000, 2500, 1000), intArrayOf(900, 900, 0, 0, 1500, 800), intArrayOf(0, 1, 0, 0, 0, 3))
    private val pushup = Kind("pushup", intArrayOf(-3000, 2400, 1300), intArrayOf(500, 600, 1400, 0, 400, 1800), intArrayOf(0, 0, 1, 0, 2, 0))
    private val kinds = listOf(curl, squat, press, pushup)
    private val row = Kind("row", intArrayOf(0, 0, 4096), intArrayOf(700, 1500, 0, 0, 0, 2000), intArrayOf(0, 1, 0, 0, 0, 2))

    private fun fingerprint(k: Kind, reps: Int, periodMs: Int, scale: Int, seed: Long): DoubleArray? {
        val baseTs = 1_700_000_000L
        val startMs = 2000
        val endMs = startMs + reps * periodMs
        val seconds = (endMs + 2000) / 1000 + 1
        var rng = seed and 0xFFFFFFFFL
        val points = ArrayList<ExerciseMatcher.Point>()
        for (s in 0 until seconds) {
            val columns = ShortArray(600)
            for (i in 0 until 100) {
                val t = s * 1000 + i * 10
                for (axis in 0 until 6) {
                    var v = if (axis < 3) k.gravity[axis] else 0
                    if (t >= startMs && t < endMs) {
                        val phase = (t - startMs + k.shift[axis] * periodMs / 4) % periodMs
                        val tri = if (phase < periodMs / 2) -1000 + 4000 * phase / periodMs else 3000 - 4000 * phase / periodMs
                        v += k.amp[axis] * scale / 100 * tri / 1000
                    }
                    rng = (rng * 1_103_515_245L + 12_345L) and 0xFFFFFFFFL
                    v += ((rng ushr 16) % 41).toInt() - 20
                    columns[axis * 100 + i] = v.toShort()
                }
            }
            points += ExerciseMatcher.points(baseTs + s, columns)
        }
        val repMs = (1..reps).map { baseTs * 1000 + startMs + it * periodMs }
        return ExerciseMatcher.fingerprint(points, repMs)
    }

    private fun hex(v: Double): String = java.lang.Long.toHexString(v.toRawBits())

    private fun trace(): String {
        val lines = ArrayList<String>()
        val library = ArrayList<ExerciseMatcher.Example>()
        val variants = listOf(Triple(2000, 100, 1L), Triple(1700, 85, 2L), Triple(2400, 115, 3L), Triple(2100, 95, 4L))
        val periods = mapOf("curl" to 2000, "squat" to 3000, "press" to 2500, "pushup" to 1800)
        for (k in kinds) {
            variants.forEachIndexed { n, v ->
                val period = periods.getValue(k.id) * v.first / 2000
                val f = fingerprint(k, 6 + n, period, v.second, v.third + k.id.length * 7L)
                if (f == null) lines += "${k.id}#$n nil" else library += ExerciseMatcher.Example(k.id, f)
            }
        }
        library.firstOrNull()?.let { first ->
            lines += "len ${first.vector.size}"
            lines += "fp " + first.vector.joinToString(",") { hex(it) }
        }
        for (k in kinds) {
            val f = fingerprint(k, 8, periods.getValue(k.id) * 2200 / 2000, 105, 99)!!
            val m = ExerciseMatcher.match(f, library)!!
            lines += "${k.id} -> ${m.exerciseId} ${hex(m.distance)} ${m.runnerUpDistance?.let { hex(it) } ?: "-"} ${m.confident}"
        }
        val r = fingerprint(row, 7, 2600, 100, 42)!!
        val rm = ExerciseMatcher.match(r, library)!!
        lines += "row -> ${rm.exerciseId} ${hex(rm.distance)} ${rm.runnerUpDistance?.let { hex(it) } ?: "-"} ${rm.confident}"
        val acc = ExerciseMatcher.leaveOneOut(library)
        lines += "loo ${acc.total} ${acc.correct} ${acc.confident} ${acc.confidentCorrect}"
        val still = fingerprint(curl, 2, 2000, 100, 5)
        lines += "tworeps ${if (still == null) "nil" else "some"}"
        lines += "empty ${if (ExerciseMatcher.match(library[0].vector, emptyList()) == null) "nil" else "some"}"
        return lines.joinToString("\n")
    }

    @Test fun matchesSwiftOracle() = assertEquals(EXPECTED, trace())

    @Test fun fingerprintNeedsThreeReps() = assertNull(ExerciseMatcher.fingerprint(emptyList(), listOf(1L, 2L)))

    @Test fun ignoresBuffersOfTheWrongSize() = assertTrue(ExerciseMatcher.points(0, ShortArray(599)).isEmpty())

    /** A later peak inside the warp band costs nothing; one past it still does. */
    @Test fun warpingForgivesAChangeOfPaceInsideTheRep() {
        fun bump(step: Int) = DoubleArray(ExerciseMatcher.VECTOR_LENGTH).also { it[3 + step] = 1.0 }
        assertEquals(0.0, ExerciseMatcher.distance(bump(5), bump(7)), 0.0)
        assertEquals(Math.sqrt(2.0), ExerciseMatcher.distance(bump(5), bump(10)), 0.0)
    }

    /** The cut-off is relative to how big the movement is. */
    @Test fun confidenceIsRelativeToTheSizeOfTheMovement() {
        fun set(swing: Double, tempo: Double) = DoubleArray(ExerciseMatcher.VECTOR_LENGTH).also {
            for (i in 3 until ExerciseMatcher.VECTOR_LENGTH - 1) it[i] = swing
            it[ExerciseMatcher.VECTOR_LENGTH - 1] = tempo
        }
        val small = listOf(ExerciseMatcher.Example("curl", set(0.1, 0.0)))
        assertEquals(true, ExerciseMatcher.match(set(0.1, 0.3), small)?.confident)
        assertEquals(false, ExerciseMatcher.match(set(0.1, 0.7), small)?.confident)
        val big = listOf(ExerciseMatcher.Example("jacks", set(1.0, 0.0)))
        assertEquals(true, ExerciseMatcher.match(set(1.0, 0.7), big)?.confident)
        assertEquals(5.0, ExerciseMatcher.size(doubleArrayOf(3.0, 4.0)), 0.0)
    }

    @Test fun distanceOfDifferentLengthsIsInfinite() =
        assertEquals(Double.POSITIVE_INFINITY, ExerciseMatcher.distance(doubleArrayOf(1.0), doubleArrayOf(1.0, 2.0)), 0.0)

    private companion object {
        val EXPECTED = """
len 106
fp 3f39d9143feb0306,bffb708fe5ae1926,3ff076c83c1a3e29,bf3327ae147ae148,3f42fb851eb851ec,3f357c28f5c28f5b,bf243ae147ae147b,bf283ae147ae147a,bf11bd70a3d70a3b,3f2f2147ae147ae3,bf18c7ae147ae145,3f272147ae147ae0,bf1119999999999a,3f267d70a3d70a3d,befcb851eb851eb0,bf23bfffffffffff,bf1edc28f5c28f5b,bf0fa3d70a3d70a3,bf3231eb851eb852,bfd994d2e147ae15,bfd29180f5c28f5b,bfc712499999999a,bfb231ef5c28f5c2,3fa4a4ee147ae150,3fc30ccae147ae16,3fd08c6051eb8520,3fd7a44bd70a3d71,3fd9a06051eb8520,3fd2956fae147ae2,3fc723f3d70a3d72,3fb2238147ae147d,bfa46407ae147add,bfc32c7ccccccccc,bfd097e75c28f5c2,bfd7a5be66666665,3fa12fa3d70a3d7a,3fbfb119999999a0,3fcba7e8f5c28f60,3fd3b1f99999999b,3fd55950a3d70a3e,3fceed8cccccccd0,3fc332f333333336,3fadcad70a3d70aa,bfa1005c28f5c286,bfbfdfc7ae147add,bfcb9fb0a3d70a3b,bfd3a90147ae147a,bfd557f70a3d70a2,bfcef0f851eb851d,bfc33587ae147ade,bfadf83333333326,bfe1bd311eb851eb,bfd9ce7bd70a3d70,bfd000b428f5c28f,bfb8ed88f5c28f5d,3fac3a5eb851eb86,3fca8f5000000000,3fd70c93851eb852,3fe06b6b0a3d70a3,3fe1c58733333333,3fd9c88947ae147a,3fcfecc0a3d70a3d,3fb8eb1ae147ae15,bfac1ac000000000,bfcaa10c28f5c290,bfd710623d70a3d8,bfe066f3ae147ae2,bf163851eb851eb3,bf436ae147ae147b,bf3bcb851eb851eb,3ef7c28f5c28f5ce,bf3c9851eb851eb6,3f1df0a3d70a3d73,3f3eecccccccccce,3f40be147ae147ae,bf3e83d70a3d70a3,bee5999999999980,3f35f70a3d70a3d6,3f36866666666666,bf2411eb851eb852,3f20bae147ae147b,3f2587ae147ae146,3f14051eb851eb88,3f416d70a3d70a3e,bf30fc28f5c28f5b,3f428c28f5c28f5c,3f2607ae147ae147,bf34d33333333333,3ecb851eb851ec1a,bf0da3d70a3d70a2,3f1ef0a3d70a3d75,bef4e147ae147ae0,3f1ac7ae147ae148,bf16800000000000,3f1dfae147ae1476,bf33dd70a3d70a3d,bef628f5c28f5c26,bf3e95c28f5c28f3,bf134cccccccccd1,3f4853bd8ce80d43,3fd0163f008a3f3e,3fcacafa91649595,3fd65440a9b951f7,3f4a55ff7d67869a,3f510ed76630c443,3ff0000000000000
curl -> curl 3fc256db2db3b853 400b1a38468513ec true
squat -> squat 3fbbb7e98059aef2 400a3b96293b05fa true
press -> press 3fc1ed960545bb20 3ffda7903fb71e4f true
pushup -> pushup 3fbd1b9ed672e326 3ffcb7f87a0a7663 true
row -> press 4006cb056653af69 40077a986cf9377e false
loo 16 16 16 16
tworeps nil
empty nil
""".trimIndent()
    }
}
