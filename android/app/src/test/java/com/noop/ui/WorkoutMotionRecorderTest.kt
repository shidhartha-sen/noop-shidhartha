package com.noop.ui

import com.noop.protocol.Whoop5RawImu
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WorkoutMotionRecorderTest {
    @Test
    fun graphWindowKeepsTheNewestTenSeconds() {
        var window = emptyList<Double>()
        repeat(12) { second ->
            val bins = DoubleArray(Whoop5RawImu.motionBinsPerFrame) { second.toDouble() }
            window = WorkoutMotionRecorder.appendWindow(window, bins, WorkoutMotionRecorder.WINDOW_POINTS)
        }
        assertEquals(WorkoutMotionRecorder.WINDOW_POINTS, window.size)
        // Seconds 0 and 1 have dropped off; the window runs from second 2 to second 11.
        assertEquals(2.0, window.first(), 0.0)
        assertEquals(11.0, window.last(), 0.0)
    }

    @Test
    fun ingestIgnoresFramesWhenNothingIsRecording() {
        WorkoutMotionRecorder.ingest(ByteArray(Whoop5RawImu.bufferLength))
        assertTrue(WorkoutMotionRecorder.envelope.value.isEmpty())
    }

    @Test
    fun windowIsTenSecondsOfPoints() {
        assertEquals(100, WorkoutMotionRecorder.WINDOW_POINTS)
    }
}
