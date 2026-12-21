// ExerciseMatcher.swift — names a detected set by comparing it with sets the user has already named.
//
// Personal template matching, the workout-motion stage after `RepDetector`. Every set the user names is
// boiled down to a FINGERPRINT, a short vector of numbers: which way the wrist faces (gravity), the shape
// of one typical rep on all six IMU axes, how much each axis moves, and the rep tempo. A new set is then
// compared with every named fingerprint and given the name of the closest one. When nothing is close, or
// two exercises are nearly as close as each other, the match is "not sure" and the app asks instead.
//
// The rep shapes are compared with DYNAMIC TIME WARPING rather than point by point. Each rep is already
// stretched to the same 16 points, but people rarely move at an even pace: a curl can rise fast and lower
// slowly. DTW lets one rep's points line up with nearby points of the other, within a band of
// `warpBand` points, so a change of pace inside the rep is not mistaken for a different movement. The
// other parts of the fingerprint are still compared point by point.
//
// This is a nearest-neighbour model over the user's own examples, so it improves as they name more sets
// and it only knows exercises they have named. No training step, no server.
//
// SHIP STATUS: instrumentation behind the Experimental workout-motion toggle. The weights and thresholds
// below are starting values, checked only on synthetic motion (see `ExerciseMatcherTests`), not tuned on
// a real strap. Per the derived-signal rule it must not feed any score.
//
// Only +, -, *, / and sqrt are used, in the same order as the Kotlin twin,
// `com.noop.analytics.ExerciseMatcher`, which is pinned to this file's output bit for bit.

import Foundation

/// Set fingerprints and the nearest-neighbour match. Twin of Kotlin `ExerciseMatcher`.
public enum ExerciseMatcher {
    /// One 10 Hz point: the mean of 10 raw samples on each of the six axes [ax, ay, az, gx, gy, gz].
    public struct Point: Equatable {
        public let atMs: Int64
        public let values: [Double]

        public init(atMs: Int64, values: [Double]) {
            self.atMs = atMs; self.values = values
        }
    }

    /// One named (or not yet named) set in the user's library.
    public struct Example: Equatable {
        public let exerciseId: String
        public let vector: [Double]

        public init(exerciseId: String, vector: [Double]) {
            self.exerciseId = exerciseId; self.vector = vector
        }
    }

    /// The closest exercise for a set, and whether it is clear enough to say so.
    public struct Match: Equatable {
        public let exerciseId: String
        public let distance: Double
        /// Distance to the closest OTHER exercise, nil when only one exercise has been named.
        public let runnerUpDistance: Double?
        public let confident: Bool
    }

    /// How a library does at naming its own sets, each one judged against all the others.
    public struct Accuracy: Equatable {
        public let total: Int
        public let correct: Int
        public let confident: Int
        public let confidentCorrect: Int
    }

    /// Points a rep is resampled to, per axis.
    public static let shapePoints = 16
    /// Fingerprint length: gravity (3) + rep shape (6 × 16) + per-axis spread (6) + tempo (1).
    public static let vectorLength = 3 + 6 * 16 + 6 + 1
    /// Raw units per g. Also used for the gyro axes, whose scale is not pinned down yet: it only has to be
    /// the same on both platforms and for every set.
    public static let rawScale = 4096.0
    /// Weight of the wrist direction against the rest. It separates most exercises on its own.
    public static let gravityWeight = 2.0
    /// Weight of the rep time in seconds.
    public static let tempoWeight = 0.5
    /// A match further than this fraction of the set's own `size` is "not sure". Relative, because a big
    /// movement such as a jumping jack varies more in absolute terms than a small one. Set from one user's
    /// recordings: a second set of jumping jacks came out at 0.25 to 0.46 of its size from the third rep on,
    /// and every gym set and fidget at 1.6 or more.
    public static let confidentDistance = 0.6
    /// The runner-up must be at least this much further away, as a fraction of its distance.
    public static let confidentMargin = 0.15
    /// The cut-off when only one exercise is named, so there is no runner-up to weigh a match against. The
    /// same as `confidentDistance` on the data so far; kept apart so it can be tuned on its own.
    public static let singleExerciseDistance = 0.6
    /// How many points one rep's shape may shift against the other's when warping.
    public static let warpBand = 3
    /// Named examples kept per exercise. The oldest go first.
    public static let examplesPerExercise = 100

    /// Average a 1-second raw buffer into ten 6-axis points, like `RepDetector` does for its 3 axes.
    /// `columns` is [ax×100, ay×100, az×100, gx×100, gy×100, gz×100]; any other size gives nothing.
    /// Twin of Kotlin `ExerciseMatcher.points`.
    public static func points(baseTs: Int64, columns: [Int16]) -> [Point] {
        guard columns.count == 600 else { return [] }
        var out: [Point] = []
        for bin in 0..<10 {
            var values: [Double] = []
            for axis in 0..<6 {
                var sum = 0
                for i in 0..<10 { sum += Int(columns[axis * 100 + bin * 10 + i]) }
                values.append(Double(sum) / 10.0)
            }
            out.append(Point(atMs: baseTs * 1000 + Int64(bin) * 100, values: values))
        }
        return out
    }

    /// The fingerprint of one set. `points` are the 10 Hz points around it, oldest first, and `repMs`
    /// the times its reps completed. The set runs from the first rep to the last, so at least three reps
    /// (two whole rep cycles) are needed. Returns nil when there is not enough to go on.
    /// Twin of Kotlin `ExerciseMatcher.fingerprint`.
    public static func fingerprint(points: [Point], repMs: [Int64]) -> [Double]? {
        guard repMs.count >= 3, let first = repMs.first, let last = repMs.last, last > first else { return nil }
        let window = points.filter { $0.atMs >= first && $0.atMs <= last && $0.values.count == 6 }
        guard window.count >= 2 else { return nil }
        let n = Double(window.count)

        var mean = [Double](repeating: 0, count: 6)
        for p in window { for a in 0..<6 { mean[a] += p.values[a] } }
        for a in 0..<6 { mean[a] /= n }
        let norm = (mean[0] * mean[0] + mean[1] * mean[1] + mean[2] * mean[2]).squareRoot()
        guard norm > 0 else { return nil }

        var spread = [Double](repeating: 0, count: 6)
        for p in window {
            for a in 0..<6 {
                let d = p.values[a] - mean[a]
                spread[a] += d * d
            }
        }

        var shape = [Double](repeating: 0, count: 6 * shapePoints)
        var intervals: [Int64] = []
        for i in 1..<repMs.count {
            let a = repMs[i - 1], b = repMs[i]
            guard b > a else { continue }
            intervals.append(b - a)
            for axis in 0..<6 {
                var samples: [Double] = []
                for k in 0..<shapePoints {
                    let t = a + (b - a) * Int64(k) / Int64(shapePoints)
                    samples.append(valueAt(t, axis: axis, in: window))
                }
                var axisMean = 0.0
                for s in samples { axisMean += s }
                axisMean /= Double(shapePoints)
                for k in 0..<shapePoints { shape[axis * shapePoints + k] += samples[k] - axisMean }
            }
        }
        guard !intervals.isEmpty else { return nil }
        let cycles = Double(intervals.count)
        let sorted = intervals.sorted()
        let tempoMs = sorted.count % 2 == 1
            ? Double(sorted[sorted.count / 2])
            : Double(sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2.0

        var vector: [Double] = []
        for a in 0..<3 { vector.append(mean[a] / norm * gravityWeight) }
        for v in shape { vector.append(v / cycles / rawScale) }
        for a in 0..<6 { vector.append((spread[a] / n).squareRoot() / rawScale) }
        vector.append(tempoMs / 1000.0 * tempoWeight)
        return vector
    }

    /// Distance between two fingerprints; infinite when their lengths differ. The rep-shape block is
    /// compared by dynamic time warping and everything else point by point, and the two squared costs
    /// are added before the square root. A vector of any other length is compared point by point.
    /// Twin of Kotlin `ExerciseMatcher.distance`.
    public static func distance(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count else { return .infinity }
        let shapeStart = 3, shapeEnd = 3 + 6 * shapePoints
        let warped = a.count == vectorLength
        var sum = 0.0
        for i in 0..<a.count {
            if warped && i >= shapeStart && i < shapeEnd { continue }
            let d = a[i] - b[i]
            sum += d * d
        }
        if warped { sum += shapeWarpCost(a, b, start: shapeStart) }
        return sum.squareRoot()
    }

    /// The smallest summed squared cost of lining up two rep shapes, each `shapePoints` steps of six axes
    /// stored axis by axis from `start`, when a step may pair with any step up to `warpBand` away and the
    /// pairing never goes back in time. Never more than the point-by-point cost, which is one of the paths.
    /// Twin of Kotlin `ExerciseMatcher.shapeWarpCost`.
    private static func shapeWarpCost(_ a: [Double], _ b: [Double], start: Int) -> Double {
        let n = shapePoints
        var cost = [Double](repeating: .infinity, count: n * n)
        for i in 0..<n {
            for j in max(0, i - warpBand)...min(n - 1, i + warpBand) {
                var local = 0.0
                for axis in 0..<6 {
                    let d = a[start + axis * n + i] - b[start + axis * n + j]
                    local += d * d
                }
                var best = Double.infinity
                if i == 0 && j == 0 { best = 0.0 }
                if i > 0 && cost[(i - 1) * n + j] < best { best = cost[(i - 1) * n + j] }
                if j > 0 && cost[i * n + j - 1] < best { best = cost[i * n + j - 1] }
                if i > 0 && j > 0 && cost[(i - 1) * n + j - 1] < best { best = cost[(i - 1) * n + j - 1] }
                cost[i * n + j] = local + best
            }
        }
        return cost[n * n - 1]
    }

    /// Every named exercise with its closest example's distance, closest first; ties by id.
    /// Twin of Kotlin `ExerciseMatcher.ranked`.
    public static func ranked(_ vector: [Double], library: [Example]) -> [(exerciseId: String, distance: Double)] {
        var best: [String: Double] = [:]
        for example in library {
            let d = distance(vector, example.vector)
            if let current = best[example.exerciseId], current <= d { continue }
            best[example.exerciseId] = d
        }
        return best.map { (exerciseId: $0.key, distance: $0.value) }
            .sorted { $0.distance != $1.distance ? $0.distance < $1.distance : $0.exerciseId < $1.exerciseId }
    }

    /// How big a set's movement is: the length of its rep-shape and spread parts, which grow with the swing.
    /// Gravity and tempo are left out because they say where the arm is and how fast, not how far it moves.
    /// A vector of any other length is measured whole. Twin of Kotlin `ExerciseMatcher.size`.
    public static func size(_ vector: [Double]) -> Double {
        let parts = vector.count == vectorLength ? vector[3..<(vectorLength - 1)] : vector[...]
        return parts.reduce(0.0) { $0 + $1 * $1 }.squareRoot()
    }

    /// The best match for a set, or nil when nothing has been named yet.
    /// Twin of Kotlin `ExerciseMatcher.match`.
    public static func match(_ vector: [Double], library: [Example]) -> Match? {
        let ranking = ranked(vector, library: library)
        guard let top = ranking.first, top.distance.isFinite else { return nil }
        let runnerUp = ranking.count > 1 ? ranking[1].distance : nil
        let cutoff = runnerUp == nil ? singleExerciseDistance : confidentDistance
        var confident = top.distance <= cutoff * size(vector)
        if confident, let other = runnerUp {
            confident = other > 0 && (other - top.distance) / other >= confidentMargin
        }
        return Match(exerciseId: top.exerciseId, distance: top.distance,
                     runnerUpDistance: runnerUp, confident: confident)
    }

    /// Name every example from all the others and count how often that gives back its own name.
    /// Twin of Kotlin `ExerciseMatcher.leaveOneOut`.
    public static func leaveOneOut(_ library: [Example]) -> Accuracy {
        var total = 0, correct = 0, confident = 0, confidentCorrect = 0
        for i in 0..<library.count {
            var rest = library
            rest.remove(at: i)
            guard let m = match(library[i].vector, library: rest) else { continue }
            total += 1
            let right = m.exerciseId == library[i].exerciseId
            if right { correct += 1 }
            if m.confident {
                confident += 1
                if right { confidentCorrect += 1 }
            }
        }
        return Accuracy(total: total, correct: correct, confident: confident, confidentCorrect: confidentCorrect)
    }

    /// Linear interpolation of one axis at `t` over points sorted by time, held flat past either end.
    /// Twin of Kotlin `ExerciseMatcher.valueAt`.
    private static func valueAt(_ t: Int64, axis: Int, in points: [Point]) -> Double {
        guard let j = points.firstIndex(where: { $0.atMs >= t }) else { return points[points.count - 1].values[axis] }
        if j == 0 || points[j].atMs == t { return points[j].values[axis] }
        let p = points[j - 1], q = points[j]
        let f = Double(t - p.atMs) / Double(q.atMs - p.atMs)
        return p.values[axis] + (q.values[axis] - p.values[axis]) * f
    }
}
