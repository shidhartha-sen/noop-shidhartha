package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Twin of the Swift `RepDetectorTests`. The expected traces are the Swift detector's stdout, compiled
 * standalone over these same synthetic workouts, so the two detectors agree event for event: different rep
 * counts, tempos and axes, two sets in one session, and stillness, two stray reps, sub-threshold jiggle,
 * uneven fidgeting and walking opening no set, while jumping jacks that land on every rep still count.
 */
class RepDetectorTest {
    private sealed class Seg {
        data class Rest(val ms: Int) : Seg()
        data class Reps(val count: Int, val periodMs: Int, val amp: Int, val axis: Int) : Seg()
        /** Reps with a 30 ms, 0.75 g jolt on z every [spikeEveryMs], as a footstep or a landing gives. */
        data class Spiky(val count: Int, val periodMs: Int, val amp: Int, val axis: Int, val spikeEveryMs: Int) : Seg()
        /** One rep per period, each a different length. */
        data class Irregular(val periodsMs: List<Int>, val amp: Int, val axis: Int) : Seg()
    }

    private fun cycle(samples: MutableList<IntArray>, periodMs: Int, amp: Int, axis: Int) {
        val n = periodMs / 10
        for (i in 0 until n) {
            val half = n / 2
            val v = if (i < half) -amp + (2 * amp * i) / half else amp - (2 * amp * (i - half)) / (n - half)
            val s = intArrayOf(0, 0, 4096)
            when (axis) { 0 -> s[0] = v; 1 -> s[1] = v; else -> s[2] = 4096 + v }
            samples.add(s)
        }
    }

    /** One rep is a triangle cycle on [Seg.Reps.axis] from -amp up to +amp and back; gravity sits on z. */
    private fun session(segs: List<Seg>): List<ShortArray> {
        val samples = mutableListOf<IntArray>()
        for (seg in segs) when (seg) {
            is Seg.Rest -> repeat(seg.ms / 10) { samples.add(intArrayOf(0, 0, 4096)) }
            is Seg.Reps -> repeat(seg.count) { cycle(samples, seg.periodMs, seg.amp, seg.axis) }
            is Seg.Spiky -> {
                val start = samples.size
                repeat(seg.count) { cycle(samples, seg.periodMs, seg.amp, seg.axis) }
                for (i in start until samples.size) if (((i - start) * 10) % seg.spikeEveryMs < 30) samples[i][2] += 3_000
            }
            is Seg.Irregular -> seg.periodsMs.forEach { cycle(samples, it, seg.amp, seg.axis) }
        }
        while (samples.size % 100 != 0) samples.add(intArrayOf(0, 0, 4096))
        return (samples.indices step 100).map { f ->
            ShortArray(600).also { c ->
                for (i in 0 until 100) {
                    c[i] = samples[f + i][0].toShort(); c[100 + i] = samples[f + i][1].toShort()
                    c[200 + i] = samples[f + i][2].toShort()
                }
            }
        }
    }

    private fun run(segs: List<Seg>): String {
        val detector = RepDetector()
        val out = mutableListOf<String>()
        fun add(e: RepDetector.Event) { out += "${e.kind.raw}#${e.set}/${e.reps}@${e.atMs - 1_700_000_000_000L}" }
        session(segs).forEachIndexed { i, f -> detector.ingest(1_700_000_000L + i, f).forEach(::add) }
        detector.finish().forEach(::add)
        return out.joinToString(" ")
    }

    private val cases = listOf(
        "still" to listOf(Seg.Rest(20_000)),
        "twoReps" to listOf(Seg.Rest(3_000), Seg.Reps(2, 1_500, 2_000, 0), Seg.Rest(8_000)),
        "curls10" to listOf(Seg.Rest(3_000), Seg.Reps(10, 2_000, 2_500, 0), Seg.Rest(8_000)),
        "jacks20" to listOf(Seg.Rest(3_000), Seg.Reps(20, 1_000, 3_000, 1), Seg.Rest(8_000)),
        "squats6slow" to listOf(Seg.Rest(3_000), Seg.Reps(6, 4_000, 1_600, 2), Seg.Rest(8_000)),
        "twoSets" to listOf(Seg.Rest(3_000), Seg.Reps(8, 1_500, 2_000, 0), Seg.Rest(30_000),
            Seg.Reps(12, 1_200, 2_000, 1), Seg.Rest(8_000)),
        "tiny" to listOf(Seg.Rest(3_000), Seg.Reps(10, 1_000, 300, 0), Seg.Rest(8_000)),
        "openAtEnd" to listOf(Seg.Rest(3_000), Seg.Reps(5, 1_000, 2_000, 0)),
        "walking" to listOf(Seg.Rest(3_000), Seg.Spiky(20, 1_000, 1_200, 0, 500), Seg.Rest(8_000)),
        "jacksLanding" to listOf(Seg.Rest(3_000), Seg.Spiky(10, 1_000, 4_000, 1, 1_000), Seg.Rest(8_000)),
        "fidget" to listOf(Seg.Rest(3_000), Seg.Irregular(listOf(700, 2_500, 800, 3_000, 900, 2_800), 1_500, 0),
            Seg.Rest(8_000)),
        "curlsThenWalk" to listOf(Seg.Rest(3_000), Seg.Reps(6, 1_500, 2_500, 0), Seg.Spiky(10, 1_000, 1_200, 0, 500),
            Seg.Rest(8_000)),
    )

    private val expected = mapOf(
        "still" to "",
        "twoReps" to "",
        "curls10" to "setStart#1/0@3400 rep#1/1@4700 rep#1/2@6700 rep#1/3@8700 rep#1/4@10700 rep#1/5@12700 rep#1/6@14700 rep#1/7@16700 rep#1/8@18700 rep#1/9@20700 rep#1/10@22700 setEnd#1/10@22700",
        "jacks20" to "setStart#1/0@3200 rep#1/1@3900 rep#1/2@4900 rep#1/3@5900 rep#1/4@6900 rep#1/5@7900 rep#1/6@8900 rep#1/7@9900 rep#1/8@10900 rep#1/9@11900 rep#1/10@12900 rep#1/11@13900 rep#1/12@14900 rep#1/13@15900 rep#1/14@16900 rep#1/15@17900 rep#1/16@18900 rep#1/17@19900 rep#1/18@20900 rep#1/19@21900 rep#1/20@22900 setEnd#1/20@22900",
        "squats6slow" to "setStart#1/0@3800 rep#1/1@6500 rep#1/2@10500 rep#1/3@14500 rep#1/4@18500 rep#1/5@22500 rep#1/6@26500 setEnd#1/6@26500",
        "twoSets" to "setStart#1/0@3300 rep#1/1@4300 rep#1/2@5800 rep#1/3@7300 rep#1/4@8800 rep#1/5@10300 rep#1/6@11800 rep#1/7@13300 rep#1/8@14800 setEnd#1/8@14800 setStart#2/0@45200 rep#2/1@46000 rep#2/2@47200 rep#2/3@48400 rep#2/4@49600 rep#2/5@50800 rep#2/6@52000 rep#2/7@53200 rep#2/8@54400 rep#2/9@55600 rep#2/10@56800 rep#2/11@58000 rep#2/12@59200 setEnd#2/12@59200",
        "tiny" to "",
        "openAtEnd" to "setStart#1/0@3200 rep#1/1@3900 rep#1/2@4900 rep#1/3@5900 rep#1/4@6900 rep#1/5@7900 setEnd#1/5@7900",
        "walking" to "",
        "jacksLanding" to "setStart#1/0@3200 rep#1/1@3900 rep#1/2@4900 rep#1/3@5900 rep#1/4@6900 rep#1/5@7900 rep#1/6@8900 rep#1/7@9900 rep#1/8@10900 rep#1/9@11900 rep#1/10@12900 setEnd#1/10@12900",
        "fidget" to "",
        "curlsThenWalk" to "setStart#1/0@3300 rep#1/1@4300 rep#1/2@5800 rep#1/3@7300 rep#1/4@8800 rep#1/5@10300 rep#1/6@11800 setEnd#1/6@11800",
    )

    @Test
    fun matchesSwiftOracleOnEverySyntheticWorkout() {
        for ((name, segs) in cases) assertEquals(name, expected.getValue(name), run(segs))
    }

    @Test
    fun repsArriveOneAtATimeInsideASet() {
        val detector = RepDetector()
        val counts = mutableListOf<Int>()
        session(listOf(Seg.Rest(3_000), Seg.Reps(6, 1_000, 2_000, 0))).forEachIndexed { i, f ->
            detector.ingest(i.toLong(), f).filter { it.kind == RepDetector.Kind.REP }.forEach { counts += it.reps }
        }
        assertEquals(listOf(1, 2, 3, 4, 5, 6), counts)
    }

    @Test
    fun discardedSetIsDroppedAndItsNumberReused() {
        val detector = RepDetector()
        val out = mutableListOf<String>()
        var discarded = false
        session(listOf(Seg.Rest(3_000), Seg.Reps(6, 1_000, 2_000, 0), Seg.Rest(3_000), Seg.Reps(6, 1_000, 2_000, 0),
            Seg.Rest(8_000))).forEachIndexed { i, f ->
            for (e in detector.ingest(i.toLong(), f)) {
                out += "${e.kind.raw}#${e.set}/${e.reps}"
                if (e.kind == RepDetector.Kind.REP && e.reps == 4 && !discarded) {
                    detector.discardSet()
                    discarded = true
                }
            }
        }
        assertEquals(
            "setStart#1/0 rep#1/1 rep#1/2 rep#1/3 rep#1/4 setStart#1/0 rep#1/1 rep#1/2 rep#1/3 rep#1/4 rep#1/5 rep#1/6 setEnd#1/6",
            out.joinToString(" "),
        )
    }

    @Test
    fun ignoresBuffersOfTheWrongSize() {
        assertEquals(emptyList<RepDetector.Event>(), RepDetector().ingest(0, ShortArray(599)))
    }
}
