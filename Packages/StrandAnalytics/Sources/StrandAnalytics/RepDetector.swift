// RepDetector.swift — live rep and set detection over the WHOOP 5/MG 100 Hz raw IMU (workout motion).
//
// Feed it each 1-second raw IMU buffer as it arrives and it reports, as they happen:
//   • a SET STARTING once three steady reps have been seen in a row (so a stray arm movement never opens
//     one), with those three reps reported straight after it;
//   • a REP DONE at the moment each further rep completes;
//   • a SET ENDING once the wrist has made no rep for `setEndPauseMs`.
// It does not name the exercise; `ExerciseMatcher` does that from the sets the user has named.
//
// Two guards keep ordinary movement out. The three opening reps must keep a steady rhythm: no gap between
// them more than twice another, so fidgeting, which is uneven, opens no set. And WALKING is recognised and
// ignored. An arm swinging while walking has a rhythm too, but every footstep also jolts the wrist. A jolt
// is a burst of the accelerometer's second difference at the full 100 Hz, which a smooth curl or press
// barely moves. When at least `walkingJolts` of the last 40 points carry one and the swing is under 1 g,
// the motion is taken as walking: no set opens, and reps inside a set stop counting. Jumping jacks also
// land hard, but they swing the arm overhead, well past 1 g, so they still count.
//
// How a rep is seen. Accelerometer samples are averaged into 10 points a second per axis (gravity
// included). Over the last 4 seconds, the axis with the widest swing is the one that carries the movement:
// a curl tips the forearm through gravity, a squat or a jumping jack moves the wrist up and down. A rep is
// one full swing across that axis's midline and back, with hysteresis at a quarter of the swing either
// side so jitter near the middle is not counted. The axis is held fixed for the rest of a set.
//
// SHIP STATUS: instrumentation behind the Experimental workout-motion toggle. Validated only on synthetic
// signals that recover several different injected rep counts and tempos (see `RepDetectorTests`), not yet
// on a real strap. Per the derived-signal rule it must not feed any score.
//
// All arithmetic is on integer sums turned into Doubles with the same operations in the same order as the
// Kotlin twin, `com.noop.analytics.RepDetector`, which is pinned to this file's output bit for bit.

import Foundation

/// Streaming rep and set detector. Twin of Kotlin `RepDetector`.
public struct RepDetector {
    /// What the detector reports, in time order.
    public struct Event: Equatable {
        public enum Kind: String { case setStart, rep, setEnd }
        public let kind: Kind
        /// 1-based set number in this session.
        public let set: Int
        /// Reps in the set so far: for `rep` the number of this rep, for `setEnd` the set's total.
        public let reps: Int
        /// Wall-clock milliseconds the event refers to.
        public let atMs: Int64

        public init(kind: Kind, set: Int, reps: Int, atMs: Int64) {
            self.kind = kind; self.set = set; self.reps = reps; self.atMs = atMs
        }
    }

    /// Points per second after averaging 10 samples each.
    public static let pointsPerSecond = 10
    /// Points the axis choice and the midline look back over: 4 seconds.
    public static let windowPoints = 40
    /// Points needed before anything is judged: 2 seconds.
    public static let minimumPoints = 20
    /// Smallest swing, in accelerometer LSB (4096 = 1 g), that counts as movement: 0.25 g.
    public static let minimumRange = 1024.0
    /// Reps closer together than this are noise, not reps.
    public static let minimumRepMs: Int64 = 500
    /// Steady reps that open a set.
    public static let repsToStartSet = 3
    /// Longest gap between those opening reps.
    public static let maximumRepGapMs: Int64 = 6_000
    /// Stillness that ends a set.
    public static let setEndPauseMs: Int64 = 5_000
    /// A gap in the data longer than this starts the window over.
    public static let dataGapMs: Int64 = 2_000
    /// Sum of absolute second differences over one point's 10 samples, all three axes, that marks a jolt.
    /// A still strap sums to about 500 from sensor noise.
    public static let joltThreshold = 2_400
    /// Jolted points in the 4-second window that, with a small swing, mean walking.
    public static let walkingJolts = 6
    /// The swing below which jolting motion is walking rather than exercise: 1 g.
    public static let walkingMaxRange = 4096.0
    /// The opening reps' longest gap may be at most this many times their shortest.
    public static let steadyRatio: Int64 = 2

    private var axes: [[Double]] = [[], [], []]
    private var lockedAxis: Int?
    private var high: Bool?
    private var riseMs: Int64?
    private var lastCompletionMs: Int64?
    private var candidates: [(riseMs: Int64, doneMs: Int64)] = []
    private var setActive = false
    private var setNumber = 0
    private var setReps = 0
    private var lastRepMs: Int64 = 0
    private var lastPointMs: Int64?
    private var jolts: [Bool] = []
    /// Whether the point `step` is about to take carries a jolt; set by `ingest` just before.
    private var jolted = false

    /// True while the recent motion looks like walking, so it is not being counted.
    public private(set) var isWalking = false
    /// Reps seen that have not yet opened a set: movement the detector is watching.
    public var pendingReps: Int { candidates.count }

    public init() {}

    /// Feed one 1-second buffer: `baseTs` is its strap unix second and `columns` the raw i16 layout
    /// [ax×100, ay×100, az×100, gx×100, gy×100, gz×100]. Returns what happened during it, oldest first.
    /// A buffer of the wrong size is ignored. Twin of Kotlin `RepDetector.ingest`.
    public mutating func ingest(baseTs: Int64, columns: [Int16]) -> [Event] {
        guard columns.count == 600 else { return [] }
        var events: [Event] = []
        for bin in 0..<Self.pointsPerSecond {
            var sums = [0, 0, 0]
            for axis in 0..<3 {
                for i in (bin * 10)..<((bin + 1) * 10) { sums[axis] += Int(columns[axis * 100 + i]) }
            }
            let point = sums.map { Double($0) / 10.0 }
            var jolt = 0
            for axis in 0..<3 {
                for i in (bin * 10)..<((bin + 1) * 10) where i >= 1 && i <= 98 {
                    let d = Int(columns[axis * 100 + i + 1]) - 2 * Int(columns[axis * 100 + i])
                        + Int(columns[axis * 100 + i - 1])
                    jolt += abs(d)
                }
            }
            jolted = jolt >= Self.joltThreshold
            events += step(atMs: baseTs * 1_000 + Int64(bin) * 100, point: point)
        }
        return events
    }

    /// Close a set still open, for when the workout ends. Returns its end event, or nothing.
    /// Twin of Kotlin `RepDetector.finish`.
    public mutating func finish() -> [Event] {
        guard setActive else { return [] }
        setActive = false
        return [Event(kind: .setEnd, set: setNumber, reps: setReps, atMs: lastRepMs)]
    }

    /// Drop the set in progress without ending it, for a set the user says was not one. Its number is
    /// used again by the next set. Twin of Kotlin `RepDetector.discardSet`.
    public mutating func discardSet() {
        guard setActive else { return }
        setActive = false
        setNumber -= 1
        setReps = 0
        lockedAxis = nil
        high = nil
        riseMs = nil
        candidates = []
    }

    /// Advance by one 10 Hz point. Twin of Kotlin `RepDetector.step`.
    private mutating func step(atMs t: Int64, point: [Double]) -> [Event] {
        var events: [Event] = []
        if let last = lastPointMs, t - last > Self.dataGapMs {
            if setActive && t - lastRepMs > Self.setEndPauseMs { events += finish() }
            axes = [[], [], []]
            high = nil
            riseMs = nil
            lastCompletionMs = nil
            candidates = []
            jolts = []
            if !setActive { lockedAxis = nil }
        }
        lastPointMs = t
        jolts.append(jolted)
        if jolts.count > Self.windowPoints { jolts.removeFirst() }
        for axis in 0..<3 {
            axes[axis].append(point[axis])
            if axes[axis].count > Self.windowPoints { axes[axis].removeFirst() }
        }
        if setActive && t - lastRepMs > Self.setEndPauseMs {
            events += finish()
            lockedAxis = nil
            high = nil
            riseMs = nil
            candidates = []
        }
        guard axes[0].count >= Self.minimumPoints else { return events }

        var axis = 0
        var bestRange = -1.0
        for a in 0..<3 {
            let range = (axes[a].max() ?? 0) - (axes[a].min() ?? 0)
            if range > bestRange { bestRange = range; axis = a }
        }
        if let locked = lockedAxis { axis = locked }
        let low = axes[axis].min() ?? 0, top = axes[axis].max() ?? 0
        let range = top - low
        var joltCount = 0
        for j in jolts where j { joltCount += 1 }
        isWalking = joltCount >= Self.walkingJolts && range < Self.walkingMaxRange
        guard range >= Self.minimumRange else {
            high = nil
            riseMs = nil
            return events
        }
        let mid = (top + low) / 2.0
        let band = range * 0.25
        let value = point[axis]

        guard let isHigh = high else {
            if value > mid + band { high = true } else if value < mid - band { high = false }
            return events
        }
        if !isHigh && value > mid + band {
            high = true
            riseMs = t
        } else if isHigh && value < mid - band {
            high = false
            guard let rise = riseMs else { return events }
            riseMs = nil
            if let previous = lastCompletionMs, t - previous < Self.minimumRepMs { return events }
            lastCompletionMs = t
            if isWalking {
                if !setActive { candidates = [] }
                return events
            }
            if setActive {
                setReps += 1
                lastRepMs = t
                events.append(Event(kind: .rep, set: setNumber, reps: setReps, atMs: t))
            } else {
                candidates.append((rise, t))
                if candidates.count >= 2,
                   t - candidates[candidates.count - 2].doneMs > Self.maximumRepGapMs {
                    candidates = [(rise, t)]
                }
                if candidates.count >= Self.repsToStartSet {
                    let n = candidates.count
                    let a = candidates[n - 2].doneMs - candidates[n - 3].doneMs
                    let b = candidates[n - 1].doneMs - candidates[n - 2].doneMs
                    if max(a, b) > Self.steadyRatio * min(a, b) {
                        candidates.removeFirst()
                        return events
                    }
                }
                if candidates.count >= Self.repsToStartSet {
                    setActive = true
                    setNumber += 1
                    lockedAxis = axis
                    events.append(Event(kind: .setStart, set: setNumber, reps: 0, atMs: candidates[0].riseMs))
                    for (index, candidate) in candidates.enumerated() {
                        events.append(Event(kind: .rep, set: setNumber, reps: index + 1, atMs: candidate.doneMs))
                    }
                    setReps = candidates.count
                    lastRepMs = t
                    candidates = []
                }
            }
        }
        return events
    }
}
