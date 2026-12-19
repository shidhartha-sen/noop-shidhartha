package com.noop.ui

import android.content.Context
import com.noop.ble.WhoopBleClient
import com.noop.protocol.Whoop5RawImu
import com.noop.testcentre.GroundTruthCollector
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Workout motion recording, stage 1 (Experimental, default off). While a manual workout runs on a WHOOP
 * 5/MG, this keeps the strap's 100 Hz raw IMU stream on and saves it as a raw-data session, the same
 * storage the 5/MG Raw Data Collector uses, so the recording can be exported from there. It also keeps
 * the last 10 seconds of a motion envelope for the live workout graph.
 *
 * Nothing is inferred from the motion yet: no exercise, no reps. This is instrumentation, which later
 * stages (marked sets, taught exercises) are built and validated on. Twin of Swift `WorkoutMotionRecorder`.
 */
object WorkoutMotionRecorder {
    /** Settings › Experimental toggle. Same key on Apple. */
    const val ENABLED_KEY = "experimental.workoutMotionRecording"
    /** Prefix of the raw-data session comment, which is also how a relaunch finds its own session. */
    const val COMMENT_PREFIX = "Workout: "
    /** Points kept for the live graph: 10 seconds at [Whoop5RawImu.motionBinsPerFrame] points a second. */
    const val WINDOW_POINTS = 10 * Whoop5RawImu.motionBinsPerFrame

    private val _sessionId = MutableStateFlow<String?>(null)
    val sessionId: StateFlow<String?> = _sessionId.asStateFlow()
    private val _envelope = MutableStateFlow<List<Double>>(emptyList())
    val envelope: StateFlow<List<Double>> = _envelope.asStateFlow()

    fun isEnabled(context: Context): Boolean = NoopPrefs.of(context).getBoolean(ENABLED_KEY, false)

    fun setEnabled(context: Context, enabled: Boolean) {
        NoopPrefs.of(context).edit().putBoolean(ENABLED_KEY, enabled).apply()
    }

    /** Start recording alongside a workout that just began. Does nothing unless the toggle is on, the
     *  strap is a bonded 5/MG, and no other raw-data session (the collector's own) is running. */
    @Synchronized
    fun start(context: Context, ble: WhoopBleClient, deviceId: String, sport: String, bonded: Boolean) {
        if (!isEnabled(context) || !bonded || deviceId.isBlank() || _sessionId.value != null) return
        val collector = GroundTruthCollector.from(context)
        if (collector.snapshot().active) return
        val id = collector.start(deviceId).sessionId ?: return
        if (!ble.startGroundTruthImuCapture(id)) {
            // Not a 5/MG, or the command channel isn't ready: drop the empty session again.
            collector.stop()
            collector.deleteSession(id)
            return
        }
        collector.setComment(id, COMMENT_PREFIX + sport)
        _envelope.value = emptyList()
        _sessionId.value = id
    }

    /** Re-arm after a relaunch or reconnect while a workout is still running. The BLE layer accepts a
     *  repeat arm, so this is safe when capture never stopped. */
    @Synchronized
    fun resumeIfNeeded(context: Context, ble: WhoopBleClient, bonded: Boolean) {
        if (!bonded) return
        val id = _sessionId.value ?: ownActiveSession(context)?.also { _sessionId.value = it } ?: return
        ble.startGroundTruthImuCapture(id)
    }

    /** Stop with the workout. [keep] is false when the workout itself was deleted, so its motion goes too. */
    @Synchronized
    fun stop(context: Context, ble: WhoopBleClient, keep: Boolean) {
        val id = _sessionId.value ?: ownActiveSession(context) ?: return
        _sessionId.value = null
        _envelope.value = emptyList()
        val collector = GroundTruthCollector.from(context)
        collector.stop()
        ble.stopGroundTruthImuCapture()
        if (!keep) collector.deleteSession(id)
    }

    /** How far a buffer's strap timestamp may sit from now and still count as live. History replayed
     *  during a sync passes through the same seam, and it is saved, but it must not draw on the graph. */
    const val LIVE_TOLERANCE_SECONDS = 10L

    /** Feed one complete frame from the live seam. Ignores everything that isn't a live raw IMU buffer. */
    fun ingest(frame: ByteArray, nowMs: Long = System.currentTimeMillis()) {
        if (_sessionId.value == null) return
        val ts = Whoop5RawImu.baseTs(frame) ?: return
        if (kotlin.math.abs(nowMs / 1_000L - ts) > LIVE_TOLERANCE_SECONDS) return
        val bins = Whoop5RawImu.motionEnvelope(frame) ?: return
        _envelope.value = appendWindow(_envelope.value, bins, WINDOW_POINTS)
    }

    /** The graph window after adding [bins]: oldest points drop off so at most [capacity] remain. */
    internal fun appendWindow(current: List<Double>, bins: DoubleArray, capacity: Int): List<Double> =
        (current + bins.toList()).takeLast(capacity)

    private fun ownActiveSession(context: Context): String? {
        val collector = GroundTruthCollector.from(context)
        if (!collector.snapshot().active) return null
        return collector.sessions().firstOrNull { it.active && it.comment.startsWith(COMMENT_PREFIX) }?.id
    }
}
