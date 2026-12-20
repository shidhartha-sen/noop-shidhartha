import Combine
import Foundation
import StrandAnalytics
import WhoopProtocol

/// Workout motion recording, stage 1 (Experimental, default off). While a manual workout runs on a
/// WHOOP 5/MG, this keeps the strap's 100 Hz raw IMU stream on and saves it as a raw-data session, the
/// same storage the 5/MG Raw Data Collector uses, so the recording can be exported from there. It also
/// keeps the last 10 seconds of a motion envelope for the live workout graph.
///
/// Sets and reps are detected live by `RepDetector`, with no training and no exercise names yet. This is
/// still instrumentation: the count has been checked on synthetic motion only, not yet on a real strap. Twin of Android's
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

    /// A set the detector found. `endMs` is nil while it is still going.
    struct TrackedSet: Equatable {
        let number: Int
        var reps: Int
        let startMs: Int64
        var endMs: Int64?
    }

    private var detector = RepDetector()

    var isRecording: Bool { sessionId != nil }

    private let store: RawDataSessionStore

    /// `nil` builds the default store here, inside the main actor, because a default argument would be
    /// evaluated outside it.
    init(store: RawDataSessionStore? = nil) {
        self.store = store ?? RawDataSessionStore()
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
        if !keep { store.removeMetadata(id) }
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
            apply(detector.ingest(baseTs: Int64(ts), columns: columns))
        }
    }

    private func resetTracking() {
        detector = RepDetector()
        currentSet = nil
        finishedSets = []
    }

    /// Fold detector events into what the screen shows. The detector is the only source of set and rep
    /// numbers, so the count on screen is always the detector's count.
    private func apply(_ events: [RepDetector.Event]) {
        for event in events {
            switch event.kind {
            case .setStart:
                currentSet = TrackedSet(number: event.set, reps: 0, startMs: event.atMs, endMs: nil)
            case .rep:
                currentSet?.reps = event.reps
            case .setEnd:
                guard var set = currentSet else { continue }
                set.reps = event.reps
                set.endMs = event.atMs
                finishedSets.append(set)
                currentSet = nil
            }
        }
    }
}
