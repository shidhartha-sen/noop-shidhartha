package com.noop.ui

import android.content.Context
import com.noop.analytics.ExerciseLibrary
import com.noop.analytics.ExerciseMatcher
import com.noop.analytics.ExerciseNet
import com.noop.analytics.RepDetector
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
 * Sets and reps are detected live by [RepDetector]. Each finished set is fingerprinted into
 * [ExerciseLibraryStore], where the user names it, and [ExerciseMatcher] guesses the next one's name from
 * the sets named so far. Still instrumentation: checked on synthetic motion only, not on a real strap. Twin of Swift `WorkoutMotionRecorder`.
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

    /** A set the detector found. [endMs] is null while it is still going. */
    data class TrackedSet(
        val number: Int,
        val reps: Int,
        val startMs: Long,
        val endMs: Long?,
        /** Its entry in [ExerciseLibraryStore] once it ends; null when too short to fingerprint. */
        val libraryId: String? = null,
        /** The matcher's best guess when it ended. */
        val suggestion: ExerciseMatcher.Match? = null,
        /** The general model's catalog id, when it is sure. */
        val modelGuess: String? = null,
        /** The name the user picked while the set was under way. */
        val chosenId: String? = null,
        /** The last name the screen showed for this set. A guess fades while the wrist rests before the set
         *  is called over, and the name must not fade with it. */
        val shownId: String? = null,
    ) {
        /** What the set is called while it runs, and what it is saved as when it ends: the user's pick, then
         *  the personal matcher when it is sure, then the general model, then the last name shown. Null only
         *  when no name was ever shown. Twin of Swift `TrackedSet.exerciseId`. */
        val exerciseId: String?
            get() = chosenId ?: suggestion?.takeIf { it.confident }?.exerciseId ?: modelGuess ?: shownId

        /** Take the general model's latest guess, keeping the last name shown when it is no longer sure.
         *  Twin of Swift `TrackedSet.withGuess`. */
        fun withGuess(guess: String?): TrackedSet {
            val next = copy(modelGuess = guess)
            return next.copy(shownId = next.exerciseId)
        }
    }

    private val _currentSet = MutableStateFlow<TrackedSet?>(null)
    /** The set in progress, as [RepDetector] reports it: reps tick up the moment each one completes. */
    val currentSet: StateFlow<TrackedSet?> = _currentSet.asStateFlow()
    private val _finishedSets = MutableStateFlow<List<TrackedSet>>(emptyList())
    /** Sets that have ended in this workout, oldest first. */
    val finishedSets: StateFlow<List<TrackedSet>> = _finishedSets.asStateFlow()
    /** The live status, in the order the screen checks it. Twin of Swift `WorkoutMotionRecorder.Phase`. */
    sealed class Phase {
        /** No motion data from the strap yet. */
        object Waiting : Phase()
        /** Data is arriving and nothing is moving. */
        object Ready : Phase()
        /** Repeating movement the detector is watching, not yet a set. */
        object Movement : Phase()
        /** A set is under way and the matcher is not sure what it is. */
        object Analyzing : Phase()
        /** A set is under way and the personal matcher, or failing that the general model, is sure: the
         *  exercise's catalog id. */
        data class Likely(val exerciseId: String) : Phase()
        /** A set is under way and it cannot tell what it is: nothing is named yet, or it is still unsure
         *  after [UNSURE_AFTER_REPS] reps. */
        object Unknown : Phase()
        /** The last set ended without a name or a confident guess and waits for the user to label it: its
         *  number and its [ExerciseLibraryStore] entry. Held until it is named or another set ends. */
        data class Unlabelled(val number: Int, val entryId: String) : Phase()
        /** A set just ended, shown for [SET_DONE_SHOWN_MS]. */
        data class SetDone(val number: Int, val reps: Int) : Phase()
    }

    /** How long the status line holds a finished set before going back to ready. */
    const val SET_DONE_SHOWN_MS = 8_000L
    /** Reps after which a set the matcher is still unsure of is shown as not detected. */
    const val UNSURE_AFTER_REPS = 6

    private val _phase = MutableStateFlow<Phase>(Phase.Waiting)
    /** What the live screen's status line says right now. Worked out once a frame from the detector. */
    val phase: StateFlow<Phase> = _phase.asStateFlow()
    private var lastSetEndMs: Long? = null

    private var detector = RepDetector()
    /** The last 10 minutes of 6-axis points, for fingerprinting a set when it ends. */
    private val points = ArrayList<ExerciseMatcher.Point>()
    private val repTimes = ArrayList<Long>()
    private const val POINTS_KEPT = 10 * 60 * RepDetector.POINTS_PER_SECOND
    private var library: ExerciseLibraryStore? = null
    /** The bundled general exercise model, read on first start; null if the asset is missing or
     *  unreadable, and then only the personal matcher guesses. */
    private var exerciseNet: ExerciseNet? = null
    private var tracker: ExerciseNet.Tracker? = null

    private fun loadNet(context: Context) {
        if (exerciseNet == null) {
            exerciseNet = runCatching { context.assets.open("exercise_net.bin").use { it.readBytes() } }
                .getOrNull()?.let { ExerciseNet.load(it) }
        }
        if (tracker == null) tracker = exerciseNet?.let { ExerciseNet.Tracker(it) }
    }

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
        library = ExerciseLibraryStore.from(context)
        _envelope.value = emptyList()
        resetTracking()
        loadNet(context)
        _sessionId.value = id
    }

    /** Re-arm after a relaunch or reconnect while a workout is still running. The BLE layer accepts a
     *  repeat arm, so this is safe when capture never stopped. */
    @Synchronized
    fun resumeIfNeeded(context: Context, ble: WhoopBleClient, bonded: Boolean) {
        if (!bonded) return
        val id = _sessionId.value ?: ownActiveSession(context)?.also { _sessionId.value = it } ?: return
        if (library == null) library = ExerciseLibraryStore.from(context)
        loadNet(context)
        ble.startGroundTruthImuCapture(id)
    }

    /** Stop with the workout. [keep] is false when the workout itself was deleted, so its motion goes too. */
    @Synchronized
    fun stop(context: Context, ble: WhoopBleClient, keep: Boolean) {
        val id = _sessionId.value ?: ownActiveSession(context)?.also { _sessionId.value = it } ?: return
        if (library == null) library = ExerciseLibraryStore.from(context)
        apply(detector.finish())
        _sessionId.value = null
        _envelope.value = emptyList()
        resetTracking()
        val collector = GroundTruthCollector.from(context)
        collector.stop()
        ble.stopGroundTruthImuCapture()
        if (!keep) {
            collector.deleteSession(id)
            ExerciseLibraryStore.from(context).removeSession(id)
        }
    }

    /** How far a buffer's strap timestamp may sit from now and still count as live. History replayed
     *  during a sync passes through the same seam, and it is saved, but it must not draw on the graph. */
    const val LIVE_TOLERANCE_SECONDS = 10L

    /** Feed one complete frame from the live seam. Ignores everything that isn't a live raw IMU buffer. */
    @Synchronized
    fun ingest(frame: ByteArray, nowMs: Long = System.currentTimeMillis()) {
        if (_sessionId.value == null) return
        val ts = Whoop5RawImu.baseTs(frame) ?: return
        if (kotlin.math.abs(nowMs / 1_000L - ts) > LIVE_TOLERANCE_SECONDS) return
        val bins = Whoop5RawImu.motionEnvelope(frame) ?: return
        _envelope.value = appendWindow(_envelope.value, bins, WINDOW_POINTS)
        val columns = Whoop5RawImu.rawColumns(frame) ?: return
        points.addAll(ExerciseMatcher.points(ts, columns))
        if (points.size > POINTS_KEPT) points.subList(0, points.size - POINTS_KEPT).clear()
        tracker?.add(ts, columns)
        apply(detector.ingest(ts, columns))
        _currentSet.value = _currentSet.value?.withGuess(tracker?.guess?.suggestedId)
        updatePhase(ts * 1_000L + 999L)
    }

    /** Name the set in progress, for when the user taps its name. It is saved under this name when it ends. */
    @Synchronized
    fun nameCurrentSet(exerciseId: String) {
        val set = _currentSet.value ?: return
        _currentSet.value = set.copy(chosenId = exerciseId)
        updatePhase(lastSetEndMs ?: set.startMs)
    }

    /** Throw away the set in progress, for when the user says it was not a set. Nothing of it is kept. */
    @Synchronized
    fun discardCurrentSet() {
        if (_currentSet.value == null) return
        detector.discardSet()
        _currentSet.value = null
        repTimes.clear()
        updatePhase(lastSetEndMs ?: 0L)
    }

    private fun updatePhase(nowMs: Long) {
        val set = _currentSet.value
        val last = _finishedSets.value.lastOrNull()
        val end = lastSetEndMs
        val named = set?.exerciseId
        val store = library
        val lastId = last?.libraryId
        _phase.value = when {
            set != null -> when {
                named != null -> Phase.Likely(named)
                store == null || (!store.hasNamedExercises && tracker == null) || set.reps >= UNSURE_AFTER_REPS ->
                    Phase.Unknown
                else -> Phase.Analyzing
            }
            _envelope.value.isEmpty() -> Phase.Waiting
            detector.pendingReps > 0 && !detector.isWalking -> Phase.Movement
            last != null && lastId != null && store?.entry(lastId)?.exerciseId == null &&
                last.suggestion?.confident != true -> Phase.Unlabelled(last.number, lastId)
            last != null && end != null && nowMs - end < SET_DONE_SHOWN_MS -> Phase.SetDone(last.number, last.reps)
            else -> Phase.Ready
        }
    }

    private fun resetTracking() {
        detector = RepDetector()
        tracker = exerciseNet?.let { ExerciseNet.Tracker(it) }
        _currentSet.value = null
        _finishedSets.value = emptyList()
        points.clear()
        repTimes.clear()
        lastSetEndMs = null
        _phase.value = Phase.Waiting
    }

    /** Fold detector events into what the screen shows. The detector is the only source of set and rep
     *  numbers, so the count on screen is always the detector's count. */
    private fun apply(events: List<RepDetector.Event>) {
        var repsAdded = false
        for (event in events) {
            when (event.kind) {
                RepDetector.Kind.SET_START -> {
                    _currentSet.value = TrackedSet(event.set, 0, event.atMs, null)
                    repTimes.clear()
                    tracker?.startSet(event.atMs)
                }
                RepDetector.Kind.REP -> {
                    _currentSet.value = _currentSet.value?.copy(reps = event.reps)
                    repTimes.add(event.atMs)
                    repsAdded = true
                }
                RepDetector.Kind.SET_END -> {
                    var set = _currentSet.value ?: continue
                    // The last name on screen. The end-of-set guesses below look at the whole set and can come
                    // out less sure, but a set that showed a name is saved under it.
                    val shown = set.exerciseId
                    val userPicked = set.chosenId != null
                    tracker?.endSet()
                    set = set.copy(reps = event.reps, endMs = event.atMs, modelGuess = tracker?.guess?.suggestedId)
                    val sessionId = _sessionId.value
                    val store = library
                    val vector = ExerciseMatcher.fingerprint(points, repTimes)
                    if (sessionId != null && store != null && vector != null) {
                        set = set.copy(suggestion = store.match(vector))
                        // Saved under what it was called on screen, so a set that showed a name keeps it. The
                        // user can still rename it by tapping the set. Only their own pick counts as naming it.
                        val name = shown ?: set.exerciseId
                        set = set.copy(chosenId = name)
                        val entry = ExerciseLibrary.Entry(
                            id = java.util.UUID.randomUUID().toString(), exerciseId = name,
                            createdAt = event.atMs / 1000, namedAt = if (userPicked) event.atMs / 1000 else null,
                            sessionId = sessionId,
                            startMs = set.startMs, endMs = event.atMs, reps = event.reps, vector = vector,
                        )
                        set = set.copy(libraryId = entry.id)
                        store.add(entry)
                    }
                    _finishedSets.value = _finishedSets.value + set
                    _currentSet.value = null
                    repTimes.clear()
                    lastSetEndMs = event.atMs
                    repsAdded = false
                }
            }
        }
        // Guess the exercise live, from the reps so far, so the screen can say what it looks like before
        // the set ends. Needs three reps, the same as a finished set's fingerprint.
        val set = _currentSet.value
        val store = library
        if (repsAdded && set != null && store != null) {
            val vector = ExerciseMatcher.fingerprint(points, repTimes)
            if (vector != null) _currentSet.value = set.copy(suggestion = store.match(vector))
        }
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
