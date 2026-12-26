// ExerciseNet.swift — a small general exercise classifier over the WHOOP 5/MG raw IMU.
//
// `ExerciseMatcher` only knows exercises the user has already named. This model knows a fixed list of
// gym exercises before the user names anything: a 1D convolutional network over 5-second windows of
// accelerometer and gyroscope, trained offline on the Microsoft "Exercise Recognition from Wearable
// Sensors" dataset (94 people, forearm IMU, CDLA-Permissive-2.0, which places no restriction on a
// trained model). Training tilted every window to a random orientation, because the study's armband and
// a WHOOP strap do not share axes; the model therefore reads the movement, not which way gravity points.
//
// SHIP STATUS: a default-off Experimental guess. On people the model never saw, in the study's own data,
// it names the right exercise for about 8 in 10 five-second windows. On a WHOOP strap it has been checked
// only on a handful of one user's recordings. A set is saved under its guess, which the user can
// change with a tap; it must not feed any score.
//
// The weights ship as a file (`ExerciseNet.bin`) that this type parses. Layout: the 8 ASCII bytes
// "NOOPXNET", a little-endian UInt32 header length, a UTF-8 JSON header (window, classes, conv shapes),
// then little-endian Float32 weights: for each conv layer its [out][in][kernel] weights and [out] biases
// (batch norm already folded in), then the [classes][features] head and its [classes] biases.
//
// Forward pass, per window of 250 samples at 50 Hz with 6 channels: four blocks of
// conv (kernel 7, zero padding 3) → ReLU → max-pool 2, then the mean over time, then a linear head.
// Logits use only +, * and max in the same order as the Kotlin twin, `com.noop.analytics.ExerciseNet`.

import Foundation

/// The general exercise classifier. Twin of Kotlin `ExerciseNet`.
public struct ExerciseNet: Sendable {
    /// One class the model knows: its name in the training data and the bundled catalog id it maps to,
    /// nil when the catalog has no fitting entry (those are never suggested).
    public struct Label: Equatable, Sendable {
        public let name: String
        public let catalogId: String?
    }

    /// The model's best guess over a stretch of motion.
    public struct Guess: Equatable, Sendable {
        public let classIndex: Int
        public let label: Label
        /// Softmax of the window-averaged logits, 0…1.
        public let probability: Double
        public let windows: Int

        /// The catalog id to show as "likely", or nil when the model is not sure enough, the guess is
        /// "not an exercise", or the catalog has no entry for it. Twin of Kotlin `ExerciseNet.Guess.suggestedId`.
        public var suggestedId: String? {
            probability >= ExerciseNet.suggestProbability ? label.catalogId : nil
        }
    }

    struct Conv: Sendable {
        let out: Int, inputs: Int, kernel: Int
        let weights: [Double]   // [out][in][kernel]
        let bias: [Double]
    }

    public let labels: [Label]
    public let window: Int
    public let hop: Int
    let convs: [Conv]
    let head: [Double]          // [classes][features]
    let headBias: [Double]

    /// Samples per second the model reads. The strap records at 100 Hz; `samples(columns:)` halves it.
    public static let sampleRateHz = 50
    /// Gyro is fed in hundreds of °/s so it sits on the same scale as accel in g.
    public static let gyroDivisor = 100.0
    /// The class meaning "not an exercise": rest, walking about, adjusting the strap.
    public static let restLabel = "Not exercise"
    /// The least probability at which a guess is shown. A starting value, not tuned on a strap.
    public static let suggestProbability = 0.5

    /// Parse a model file. Anything malformed, truncated or with leftover bytes gives nil.
    /// Twin of Kotlin `ExerciseNet.load`.
    public static func load(_ data: Data) -> ExerciseNet? {
        let bytes = [UInt8](data)
        guard bytes.count >= 12, Array(bytes[0..<8]) == Array("NOOPXNET".utf8) else { return nil }
        let headerLength = Int(u32(bytes, 8))
        guard headerLength > 0, 12 + headerLength <= bytes.count,
              let header = try? JSONSerialization.jsonObject(with: Data(bytes[12..<12 + headerLength])) as? [String: Any],
              let window = header["window"] as? Int, let hop = header["hop"] as? Int, window > 0, hop > 0,
              let convSpecs = header["conv"] as? [[String: Any]], !convSpecs.isEmpty,
              let classSpecs = header["classes"] as? [[String: Any]], !classSpecs.isEmpty else { return nil }
        let payload = bytes.count - 12 - headerLength
        guard payload % 4 == 0 else { return nil }
        var floats = [Double](); floats.reserveCapacity(payload / 4)
        var offset = 12 + headerLength
        while offset < bytes.count {
            floats.append(Double(Float(bitPattern: u32(bytes, offset)))); offset += 4
        }
        var shapes: [(out: Int, inputs: Int, kernel: Int)] = []
        var channels = 6
        for spec in convSpecs {
            guard let out = spec["out"] as? Int, let inputs = spec["in"] as? Int, let kernel = spec["kernel"] as? Int,
                  out > 0, inputs == channels, kernel > 0, kernel % 2 == 1 else { return nil }
            shapes.append((out, inputs, kernel))
            channels = out
        }
        var labels: [Label] = []
        for spec in classSpecs {
            guard let name = spec["name"] as? String else { return nil }
            labels.append(Label(name: name, catalogId: spec["catalogId"] as? String))
        }
        var needed = labels.count * channels + labels.count
        for shape in shapes { needed += shape.out * shape.inputs * shape.kernel + shape.out }
        guard needed == floats.count else { return nil }
        var cursor = 0
        var convs: [Conv] = []
        for shape in shapes {
            let n = shape.out * shape.inputs * shape.kernel
            let w = Array(floats[cursor..<cursor + n]); cursor += n
            let b = Array(floats[cursor..<cursor + shape.out]); cursor += shape.out
            convs.append(Conv(out: shape.out, inputs: shape.inputs, kernel: shape.kernel, weights: w, bias: b))
        }
        let head = Array(floats[cursor..<cursor + labels.count * channels]); cursor += labels.count * channels
        let headBias = Array(floats[cursor..<cursor + labels.count])
        return ExerciseNet(labels: labels, window: window, hop: hop, convs: convs, head: head, headBias: headBias)
    }

    /// One second of stored raw columns ([ax×100, ay×100, az×100, gx×100, gy×100, gz×100], strap units)
    /// as 50 rows of [ax, ay, az, gx, gy, gz] in g and hundreds of °/s, each row the mean of two samples.
    /// Anything but 600 values gives an empty list. Twin of Kotlin `ExerciseNet.samples`.
    public static func samples(columns: [Int16]) -> [[Double]] {
        guard columns.count == 600 else { return [] }
        let accelScale = 1.0 / 4096.0, gyroScale = 2000.0 / 32768.0 / gyroDivisor
        var rows: [[Double]] = []
        rows.reserveCapacity(50)
        for r in 0..<50 {
            var row = [Double](repeating: 0, count: 6)
            for c in 0..<6 {
                let scale = c < 3 ? accelScale : gyroScale
                let a = Double(columns[c * 100 + 2 * r]) * scale
                let b = Double(columns[c * 100 + 2 * r + 1]) * scale
                row[c] = (a + b) * 0.5
            }
            rows.append(row)
        }
        return rows
    }

    /// Raw scores for one window of exactly `window` rows of 6 values; nil for any other shape.
    /// Twin of Kotlin `ExerciseNet.logits`.
    public func logits(_ rows: [[Double]]) -> [Double]? {
        guard rows.count == window, rows.allSatisfy({ $0.count == 6 }) else { return nil }
        // Channel-major: x[c * length + t].
        var length = window
        var x = [Double](repeating: 0, count: 6 * length)
        for t in 0..<length { for c in 0..<6 { x[c * length + t] = rows[t][c] } }
        for conv in convs {
            let pad = conv.kernel / 2
            var y = [Double](repeating: 0, count: conv.out * length)
            for o in 0..<conv.out {
                for t in 0..<length {
                    var acc = conv.bias[o]
                    for i in 0..<conv.inputs {
                        let wBase = (o * conv.inputs + i) * conv.kernel, xBase = i * length
                        for k in 0..<conv.kernel {
                            let s = t + k - pad
                            if s >= 0 && s < length { acc += conv.weights[wBase + k] * x[xBase + s] }
                        }
                    }
                    y[o * length + t] = acc > 0 ? acc : 0
                }
            }
            let half = length / 2
            var pooled = [Double](repeating: 0, count: conv.out * half)
            for o in 0..<conv.out {
                for t in 0..<half {
                    let a = y[o * length + 2 * t], b = y[o * length + 2 * t + 1]
                    pooled[o * half + t] = a > b ? a : b
                }
            }
            x = pooled; length = half
        }
        let features = convs.last!.out
        var mean = [Double](repeating: 0, count: features)
        for f in 0..<features {
            var sum = 0.0
            for t in 0..<length { sum += x[f * length + t] }
            mean[f] = sum / Double(length)
        }
        var out = [Double](repeating: 0, count: labels.count)
        for k in 0..<labels.count {
            var acc = headBias[k]
            for f in 0..<features { acc += head[k * features + f] * mean[f] }
            out[k] = acc
        }
        return out
    }

    /// Little-endian UInt32 at `o`. Twin of Kotlin `ExerciseNet.u32`.
    private static func u32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24
    }

    /// Follows one workout's motion and guesses the set in progress. Every raw buffer goes in through
    /// `add`; the last `historyRows` rows are kept so a set can include the seconds before the rep detector
    /// noticed it. Between `startSet` and `endSet` each full window is scored once as it fills, and `guess`
    /// is the softmax of the mean logits so far. Twin of Kotlin `ExerciseNet.Tracker`.
    public struct Tracker: Sendable {
        public let net: ExerciseNet
        /// Ten seconds of 50 Hz rows.
        public static let historyRows = 500
        private var history: [[Double]] = []
        private var historyEndMs: Int64 = 0
        private var pending: [[Double]] = []
        private var inSet = false
        private var sum: [Double]
        private var windows = 0

        public init(net: ExerciseNet) {
            self.net = net
            sum = [Double](repeating: 0, count: net.labels.count)
        }

        /// One second of raw columns stamped `baseTs` (seconds). Other sizes are ignored.
        /// Twin of Kotlin `ExerciseNet.Tracker.add`.
        public mutating func add(baseTs: Int64, columns: [Int16]) {
            let rows = ExerciseNet.samples(columns: columns)
            guard !rows.isEmpty else { return }
            history.append(contentsOf: rows)
            if history.count > Self.historyRows { history.removeFirst(history.count - Self.historyRows) }
            historyEndMs = baseTs * 1_000 + 1_000
            if inSet { feed(rows) }
        }

        /// Begin a set the detector says started at `atMs`, taking in the kept rows from then on.
        /// Twin of Kotlin `ExerciseNet.Tracker.startSet`.
        public mutating func startSet(atMs: Int64) {
            inSet = true
            pending = []
            windows = 0
            for k in 0..<sum.count { sum[k] = 0 }
            let msPerRow = Int64(1_000 / ExerciseNet.sampleRateHz)
            let back = max(0, (historyEndMs - atMs) / msPerRow)
            feed(Array(history.suffix(Int(min(back, Int64(history.count))))))
        }

        /// Stop scoring; the guess stays readable until the next `startSet`. Twin of Kotlin `ExerciseNet.Tracker.endSet`.
        public mutating func endSet() { inSet = false; pending = [] }

        /// The guess for the current or last set, nil until one full window has been scored.
        /// Twin of Kotlin `ExerciseNet.Tracker.guess`.
        public var guess: Guess? {
            guard windows > 0 else { return nil }
            var mean = [Double](repeating: 0, count: sum.count)
            var best = 0
            for k in 0..<sum.count {
                mean[k] = sum[k] / Double(windows)
                if mean[k] > mean[best] { best = k }
            }
            var total = 0.0
            for k in 0..<mean.count { total += exp(mean[k] - mean[best]) }
            return Guess(classIndex: best, label: net.labels[best], probability: 1.0 / total, windows: windows)
        }

        /// Score every window that has filled. Twin of Kotlin `ExerciseNet.Tracker.feed`.
        private mutating func feed(_ rows: [[Double]]) {
            pending.append(contentsOf: rows)
            while pending.count >= net.window {
                if let z = net.logits(Array(pending[0..<net.window])) {
                    for k in 0..<sum.count { sum[k] += z[k] }
                    windows += 1
                }
                pending.removeFirst(net.hop)
            }
        }
    }
}
