package com.noop.analytics

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Same literals as Swift `ExerciseNetTests`, from a plain numpy reading of the model file, which matches
 * the trained PyTorch model to within 3e-7.
 */
class ExerciseNetTest {
    private fun tinyModel(dropLastByte: Boolean = false, extraByte: Boolean = false): ByteArray {
        val header = """{"version":1,"window":16,"hop":8,"conv":[{"out":4,"in":6,"kernel":3},{"out":3,"in":4,"kernel":5}],"classes":[{"name":"A","catalogId":"a"},{"name":"B","catalogId":null},{"name":"Not exercise","catalogId":null}]}"""
        val count = 4 * 6 * 3 + 4 + 3 * 4 * 5 + 3 + 3 * 3 + 3
        val h = header.toByteArray(Charsets.UTF_8)
        val out = ByteArrayOutputStream()
        out.write("NOOPXNET".toByteArray(Charsets.US_ASCII))
        out.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(h.size).array())
        out.write(h)
        val w = ByteBuffer.allocate(count * 4).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until count) w.putFloat((((i * 37) % 19) - 9).toFloat() / 16f)
        out.write(w.array())
        if (extraByte) out.write(0)
        val bytes = out.toByteArray()
        return if (dropLastByte) bytes.copyOf(bytes.size - 1) else bytes
    }

    private fun rows(n: Int): List<DoubleArray> =
        (0 until n).map { t -> DoubleArray(6) { c -> (((t * 7 + c * 3) % 11) - 5).toDouble() / 8.0 } }

    /** One second of raw columns, different every second. */
    private fun columns(second: Long): ShortArray =
        ShortArray(600) { (((it * 131 + second.toInt() * 59) % 2001) - 1000).toShort() }

    /** A tracker fed [seconds] seconds from second 100, with a set started before the first. */
    private fun track(net: ExerciseNet, seconds: Long): ExerciseNet.Tracker {
        val tracker = ExerciseNet.Tracker(net)
        tracker.startSet(100_000L)
        for (second in 100L until 100L + seconds) tracker.add(second, columns(second))
        return tracker
    }

    private fun tiny(): ExerciseNet = get(ExerciseNet.load(tinyModel()))

    @Test fun tinyModelLogitsMatchTheOracle() {
        val net = tiny()
        assertEquals(listOf("A", "B", "Not exercise"), net.labels.map { it.name })
        assertEquals(listOf("a", null, null), net.labels.map { it.catalogId })
        assertEquals(16, net.window)
        assertEquals(8, net.hop)
        assertArrayEquals(doubleArrayOf(0.02547454833984375, -0.3658599853515625, -0.7571945190429688),
            net.logits(rows(16)), 0.0)
    }

    @Test fun trackerAveragesEveryWindowOfTheSet() {
        val tracker = track(tiny(), 2)
        val g = get(tracker.guess)
        assertEquals(11, g.windows)
        assertEquals(0, g.classIndex)
        assertEquals(0.43745267127435794, g.probability, 1e-12)
        assertNull(g.suggestedId)
        tracker.endSet()
        tracker.add(102L, columns(102L))
        assertEquals(11, tracker.guess?.windows)
    }

    @Test fun trackerSeedsTheSetFromItsStart() {
        val tracker = ExerciseNet.Tracker(tiny())
        tracker.add(100L, columns(100L))
        tracker.add(101L, columns(101L))
        assertNull(tracker.guess)
        tracker.startSet(101_600L)
        assertEquals(1, tracker.guess?.windows)
        assertEquals(0, tracker.guess?.classIndex)
        tracker.startSet(101_700L)
        assertNull(tracker.guess)
        tracker.add(102L, ShortArray(599))
        assertNull(tracker.guess)
    }

    @Test fun suggestedIdNeedsACatalogIdAndEnoughProbability() {
        val a = ExerciseNet.Label("A", "a")
        val rest = ExerciseNet.Label("Not exercise", null)
        assertEquals("a", ExerciseNet.Guess(0, a, 0.5, 1).suggestedId)
        assertNull(ExerciseNet.Guess(0, a, 0.49, 1).suggestedId)
        assertNull(ExerciseNet.Guess(2, rest, 0.99, 1).suggestedId)
    }

    @Test fun wrongShapeGivesNothing() {
        val net = tiny()
        assertNull(net.logits(rows(15)))
        assertNull(net.logits(rows(17)))
        assertNull(net.logits(List(16) { DoubleArray(3) }))
    }

    @Test fun malformedFilesAreRefused() {
        assertNull(ExerciseNet.load(ByteArray(0)))
        assertNull(ExerciseNet.load("NOTAMODEL123".toByteArray()))
        assertNull(ExerciseNet.load(tinyModel(dropLastByte = true)))
        assertNull(ExerciseNet.load(tinyModel(extraByte = true)))
    }

    @Test fun samplesHalveTheRateAndScale() {
        val columns = ShortArray(600) { (((it * 131) % 2001) - 1000).toShort() }
        val r = ExerciseNet.samples(columns)
        assertEquals(50, r.size)
        assertArrayEquals(doubleArrayOf(-0.2281494140625, 0.0389404296875, -0.1824951171875,
            0.21148681640625, -0.34210205078125, 0.32562255859375), r[0], 0.0)
        assertArrayEquals(doubleArrayOf(-0.0250244140625, -0.002197265625, 0.0206298828125,
            -0.50201416015625, 0.16571044921875, -0.38787841796875), r[49], 0.0)
        assertTrue(ExerciseNet.samples(columns.copyOf(599)).isEmpty())
    }

    /** The asset the app ships parses and gives the oracle's answer on a fixed input. */
    @Test fun shippedModelLoadsAndAgreesWithTheOracle() {
        val net = get(ExerciseNet.load(asset().readBytes()))
        assertEquals(38, net.labels.size)
        assertEquals(250, net.window)
        assertEquals(125, net.hop)
        assertEquals(37, net.labels.count { it.catalogId != null })
        assertTrue(net.labels.any { it.name == ExerciseNet.REST_LABEL && it.catalogId == null })
        val g = get(track(net, 8).guess)
        assertEquals(2, g.windows)
        assertEquals(28, g.classIndex)
        assertEquals("Side plank", g.label.name)
        assertEquals(0.8997304718553049, g.probability, 1e-9)
        assertEquals("side-plank", g.suggestedId)
    }

    /** Android and Apple ship the same model file. */
    @Test fun bundledCopiesAreTheSameFile() {
        val android = asset()
        val repo = android.absoluteFile.parentFile.parentFile.parentFile.parentFile.parentFile.parentFile
        assertArrayEquals(File(repo, "Strand/Resources/ExerciseNet.bin").readBytes(), android.readBytes())
    }

    private fun asset(): File = listOf("src/main/assets/exercise_net.bin", "app/src/main/assets/exercise_net.bin")
        .map { File(it) }.first { it.exists() }

    private fun <T> get(value: T?): T { assertNotNull(value); return value!! }
}
