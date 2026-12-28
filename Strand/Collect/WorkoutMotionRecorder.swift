import Combine
import Foundation
import StrandAnalytics
import WhoopProtocol

/// Workout motion recording, stage 1 (Experimental, default off). While a manual workout runs on a
/// WHOOP 5/MG, this keeps the strap's 100 Hz raw IMU stream on and saves it as a raw-data session, the
/// same storage the 5/MG Raw Data Collector uses, so the recording can be exported from there. It also
/// keeps the last 10 seconds of a motion envelope for the live workout graph.
///
/// Sets and reps are detected live by `RepDetector`. Each finished set is fingerprinted into
/// `ExerciseLibraryStore`, where the user names it, and `ExerciseMatcher` guesses the name of the next
/// one from the sets named so far. Still instrumentation: checked on synthetic motion only, not yet on a
/// real strap. Twin of Android's
/// `WorkoutMotionRecorder`.
@MainActor
final class WorkoutMotionRecorder: ObservableObject {
    /// Settings › Experimental toggle. Same key on Android.
    static let enabledKey = "experimental.workoutMotionRecording"
    /// Prefix of the raw-data session comment, which is also how a relaunch finds its own session.
    static let commentPrefix = "Workout: "
    /// Points kept for the live graph: 10 seconds at `Whoop5RawImu.motionBinsPerFrame` points a second.
    static let windowPoints = 10 * Whoop5RawImu.motionBinsPerFrame

    static let shared = WorkoutMotionRecorder()

    @Published private(set) var sessionId: String?
    @Published private(set) var envelope: [Double] = []
    /// The set in progress, as `RepDetector` reports it: reps tick up the moment each one completes.
    @Published private(set) var currentSet: TrackedSet?
    /// Sets that have ended in this workout, oldest first.
    @Published private(set) var finishedSets: [TrackedSet] = []
    /// What the live screen's status line says right now. Worked out once a frame from the detector.
    @Published private(set) var phase: Phase = .waiting

    /// The live status, in the order the screen checks it.
    enum Phase: Equatable {
        /// No motion data from the strap yet.
        case waiting
        /// Data is arriving and nothing is moving.
        case ready
        /// Repeating movement the detector is watching, not yet a set.
        case movement
        /// A set is under way and the matcher is not sure what it is.
        case analyzing
        /// A set is under way and the personal matcher, or failing that the general model, is sure: the
        /// exercise's catalog id.
        case likely(String)
        /// A set is under way and it cannot tell what it is: nothing is named yet, or it is still unsure
        /// after `unsureAfterReps` reps.
        case unknown
        /// The last set ended without a name or a confident guess and waits for the user to label it:
        /// its number and its `ExerciseLibraryStore` entry. Held until it is named or another set ends.
        case unlabelled(number: Int, entryId: String)
        /// A set just ended, shown for `setDoneShownMs`.
        case setDone(number: Int, reps: Int)
    }

    /// How long the status line holds a finished set before going back to ready.
    static let setDoneShownMs: Int64 = 8_000
    /// Reps after which a set the matcher is still unsure of is shown as not detected.
    static let unsureAfterReps = 6

    /// A set the detector found. `endMs` is nil while it is still going. Once it ends, `libraryId` is its
    /// entry in `ExerciseLibraryStore` (nil when it was too short to fingerprint) and `suggestion` the
    /// matcher's best guess at the time. `modelGuess` is the general model's catalog id, when it is sure,
    /// and `chosenId` the name the user picked while the set was under way.
    struct TrackedSet: Equatable {
        let number: Int
        var reps: Int
        let startMs: Int64
        var endMs: Int64?
        var libraryId: String?
        var suggestion: ExerciseMatcher.Match?
        var modelGuess: String?
        var chosenId: String?
        /// The last name the screen showed for this set. A guess fades while the wrist rests before the set
        /// is called over, and the name must not fade with it.
        var shownId: String?

        /// What the set is called while it runs, and what it is saved as when it ends: the user's pick,
        /// then the personal matcher when it is sure, then the general model, then the last name shown.
        /// Nil only when no name was ever shown.
        var exerciseId: String? {
            if let chosenId { return chosenId }
            if let suggestion, suggestion.confident { return suggestion.exerciseId }
            return modelGuess ?? shownId
        }

        /// Take the general model's latest guess, keeping the last name shown when it is no longer sure.
        /// Twin of Kotlin `TrackedSet.withGuess`.
        func withGuess(_ guess: String?) -> TrackedSet {
            var next = self
            next.modelGuess = guess
            next.shownId = next.exerciseId
            return next
        }
    }

    /// The bundled general exercise model, read once; nil if the file is missing or unreadable, and then
    /// only the personal matcher guesses.
    static let exerciseNet: ExerciseNet? = Bundle.main.url(forResource: "ExerciseNet", withExtension: "bin")
        .flatMap { try? Data(contentsOf: $0) }.flatMap(ExerciseNet.load)
    private var tracker = WorkoutMotionRecorder.exerciseNet.map(ExerciseNet.Tracker.init(net:))

    private var detector = RepDetector()
    /// The last 10 minutes of 6-axis points, for fingerprinting a set when it ends.
    private var points: [ExerciseMatcher.Point] = []
    private var repTimes: [Int64] = []
    private var lastSetEndMs: Int64?
    private static let pointsKept = 10 * 60 * RepDetector.pointsPerSecond

    var isRecording: Bool { sessionId != nil }

    private let store: RawDataSessionStore
    private let library: ExerciseLibraryStore

    /// `nil` builds the default stores here, inside the main actor, because a default argument would be
    /// evaluated outside it.
    init(store: RawDataSessionStore? = nil, library: ExerciseLibraryStore? = nil) {
        self.store = store ?? RawDataSessionStore()
        self.library = library ?? .shared
    }

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    /// Start recording alongside a workout that just began. Does nothing unless the toggle is on, the
    /// strap is a bonded 5/MG, and no other raw-data session (the collector's own) is running.
    func start(ble: BLEManager, sport: String, bonded: Bool) {
        guard Self.isEnabled, ble.isWhoop5, bonded, sessionId == nil else { return }
        store.reload()
        guard store.active == nil, let session = store.start(deviceId: ble.deviceId) else { return }
        guard ble.startGroundTruthRawCapture(sessionId: session.id) else {
            store.stop()
            store.removeMetadata(session.id)
            return
        }
        store.setComment(Self.commentPrefix + sport, sessionId: session.id)
        sessionId = session.id
        envelope = []
        resetTracking()
    }

    /// Re-arm after a relaunch or reconnect while a workout is still running. The BLE layer rejects a
    /// duplicate arm, so this is safe when capture never stopped.
    func resumeIfNeeded(ble: BLEManager, bonded: Bool) {
        guard bonded, ble.isWhoop5 else { return }
        if sessionId == nil {
            store.reload()
            guard let active = store.active, active.comment.hasPrefix(Self.commentPrefix) else { return }
            sessionId = active.id
        }
        if let sessionId { _ = ble.startGroundTruthRawCapture(sessionId: sessionId) }
    }

    /// Stop with the workout. `keep` is false when the workout itself was deleted, so its motion goes too.
    func stop(ble: BLEManager, keep: Bool) async {
        if sessionId == nil {
            store.reload()
            if let active = store.active, active.comment.hasPrefix(Self.commentPrefix) { sessionId = active.id }
        }
        guard let id = sessionId else { return }
        apply(detector.finish())
        sessionId = nil
        envelope = []
        resetTracking()
        await ble.stopGroundTruthRawCapture()
        store.stop()
        if !keep {
            store.removeMetadata(id)
            library.removeSession(id)
        }
    }

    /// How far a buffer's strap timestamp may sit from now and still count as live. History replayed
    /// during a sync passes through the same seam, and it is saved, but it must not draw on the graph.
    static let liveToleranceSeconds = 10

    /// Feed one complete frame from the live seam. Ignores everything that isn't a live raw IMU buffer.
    func ingest(frame: [UInt8], now: Date = Date()) {
        guard sessionId != nil, let ts = Whoop5RawImu.baseTs(frame),
              abs(Int(now.timeIntervalSince1970) - ts) <= Self.liveToleranceSeconds,
              let bins = Whoop5RawImu.motionEnvelope(frame) else { return }
        envelope.append(contentsOf: bins)
        if envelope.count > Self.windowPoints { envelope.removeFirst(envelope.count - Self.windowPoints) }
        if let columns = Whoop5RawImu.rawColumns(frame) {
            points.append(contentsOf: ExerciseMatcher.points(baseTs: Int64(ts), columns: columns))
            if points.count > Self.pointsKept { points.removeFirst(points.count - Self.pointsKept) }
            tracker?.add(baseTs: Int64(ts), columns: columns)
            apply(detector.ingest(baseTs: Int64(ts), columns: columns))
            if let set = currentSet {
                let next = set.withGuess(tracker?.guess?.suggestedId)
                if next != set { currentSet = next }
            }
        }
        updatePhase(nowMs: Int64(ts) * 1_000 + 999)
    }

    /// Name the set in progress, for when the user taps its name. It is saved under this name when it ends.
    func nameCurrentSet(_ exerciseId: String) {
        guard var set = currentSet else { return }
        set.chosenId = exerciseId
        currentSet = set
        updatePhase(nowMs: lastSetEndMs ?? set.startMs)
    }

    /// Throw away the set in progress, for when the user says it was not a set. Nothing of it is kept.
    func discardCurrentSet() {
        guard currentSet != nil else { return }
        detector.discardSet()
        currentSet = nil
        repTimes = []
        updatePhase(nowMs: lastSetEndMs ?? 0)
    }

    private func updatePhase(nowMs: Int64) {
        let next: Phase
        if let set = currentSet {
            if let id = set.exerciseId {
                next = .likely(id)
            } else if (!library.hasNamedExercises && tracker == nil) || set.reps >= Self.unsureAfterReps {
                next = .unknown
            } else {
                next = .analyzing
            }
        } else if envelope.isEmpty {
            next = .waiting
        } else if detector.pendingReps > 0 && !detector.isWalking {
            next = .movement
        } else if let last = finishedSets.last, let id = last.libraryId, library.entry(id)?.exerciseId == nil,
                  last.suggestion?.confident != true {
            next = .unlabelled(number: last.number, entryId: id)
        } else if let last = finishedSets.last, let end = lastSetEndMs, nowMs - end < Self.setDoneShownMs {
            next = .setDone(number: last.number, reps: last.reps)
        } else {
            next = .ready
        }
        if next != phase { phase = next }
    }

    private func resetTracking() {
        detector = RepDetector()
        tracker = Self.exerciseNet.map(ExerciseNet.Tracker.init(net:))
        currentSet = nil
        finishedSets = []
        points = []
        repTimes = []
        lastSetEndMs = nil
        phase = .waiting
    }

    /// Fold detector events into what the screen shows. The detector is the only source of set and rep
    /// numbers, so the count on screen is always the detector's count.
    private func apply(_ events: [RepDetector.Event]) {
        var repsAdded = false
        defer {
            // Guess the exercise live, from the reps so far, so the screen can say what it looks like
            // before the set ends. Needs three reps, the same as a finished set's fingerprint.
            if repsAdded, var set = currentSet,
               let vector = ExerciseMatcher.fingerprint(points: points, repMs: repTimes) {
                set.suggestion = library.match(vector)
                currentSet = set
            }
        }
        for event in events {
            switch event.kind {
            case .setStart:
                currentSet = TrackedSet(number: event.set, reps: 0, startMs: event.atMs, endMs: nil)
                repTimes = []
                tracker?.startSet(atMs: event.atMs)
            case .rep:
                currentSet?.reps = event.reps
                repTimes.append(event.atMs)
                repsAdded = true
            case .setEnd:
                guard var set = currentSet else { continue }
                // The last name on screen. The end-of-set guesses below look at the whole set and can come
                // out less sure, but a set that showed a name is saved under it.
                let shown = set.exerciseId
                let userPicked = set.chosenId != nil
                set.reps = event.reps
                set.endMs = event.atMs
                tracker?.endSet()
                set.modelGuess = tracker?.guess?.suggestedId
                if let sessionId, let vector = ExerciseMatcher.fingerprint(points: points, repMs: repTimes) {
                    set.suggestion = library.match(vector)
                    // Saved under what it was called on screen, so a set that showed a name keeps it. The
                    // user can still rename it by tapping the set. Only their own pick counts as naming it.
                    let name = shown ?? set.exerciseId
                    set.chosenId = name
                    let entry = ExerciseLibrary.Entry(
                        id: UUID().uuidString, exerciseId: name, createdAt: event.atMs / 1000,
                        namedAt: userPicked ? event.atMs / 1000 : nil,
                        sessionId: sessionId, startMs: set.startMs, endMs: event.atMs, reps: event.reps,
                        vector: vector)
                    library.add(entry)
                    set.libraryId = entry.id
                }
                finishedSets.append(set)
                currentSet = nil
                repTimes = []
                lastSetEndMs = event.atMs
                repsAdded = false
            }
        }
    }
}
