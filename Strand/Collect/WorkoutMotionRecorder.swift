import Combine
import Foundation
import WhoopProtocol

/// Workout motion recording, stage 1 (Experimental, default off). While a manual workout runs on a
/// WHOOP 5/MG, this keeps the strap's 100 Hz raw IMU stream on and saves it as a raw-data session, the
/// same storage the 5/MG Raw Data Collector uses, so the recording can be exported from there. It also
/// keeps the last 10 seconds of a motion envelope for the live workout graph.
///
/// Nothing is inferred from the motion yet: no exercise, no reps. This is instrumentation, which is
/// what later stages (marked sets, taught exercises) are built and validated on. Twin of Android's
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
        sessionId = nil
        envelope = []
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
    }
}
