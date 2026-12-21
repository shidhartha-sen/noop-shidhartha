import XCTest
@testable import StrandAnalytics

/// Pins `ExerciseMatcher` on synthetic motion: four exercises named four times each at different tempos,
/// swings and rep counts, a fifth set of each recognised, and an exercise never named coming back "not
/// sure". The expected trace is this file's own output, and `ExerciseMatcherTest.kt` checks the Kotlin
/// twin against the same literal bit for bit.
final class ExerciseMatcherTests: XCTestCase {
    func testMatchesTheOracleTrace() {
        XCTAssertEqual(MatchGen.trace(), Self.expected)
    }

    func testFingerprintNeedsThreeReps() {
        XCTAssertNil(ExerciseMatcher.fingerprint(points: [], repMs: [1, 2]))
    }

    func testIgnoresBuffersOfTheWrongSize() {
        XCTAssertTrue(ExerciseMatcher.points(baseTs: 0, columns: [Int16](repeating: 0, count: 599)).isEmpty)
    }

    func testDistanceOfDifferentLengthsIsInfinite() {
        XCTAssertEqual(ExerciseMatcher.distance([1], [1, 2]), .infinity)
    }

    /// A rep whose peak comes two steps later is the same movement at a different pace: warping lines the
    /// peaks up at no cost, where a point-by-point comparison would not. A shift past the band still costs.
    func testWarpingForgivesAChangeOfPaceInsideTheRep() {
        func bump(at step: Int) -> [Double] {
            var v = [Double](repeating: 0, count: ExerciseMatcher.vectorLength)
            v[3 + step] = 1
            return v
        }
        XCTAssertEqual(ExerciseMatcher.distance(bump(at: 5), bump(at: 7)), 0)
        XCTAssertEqual(ExerciseMatcher.distance(bump(at: 5), bump(at: 10)), 2.0.squareRoot())
    }

    /// The cut-off is relative to how big the movement is: the same difference is "not sure" for a small
    /// movement and confident for one ten times bigger, which is what lets jumping jacks match each other.
    func testConfidenceIsRelativeToTheSizeOfTheMovement() {
        func set(_ swing: Double, tempo: Double) -> [Double] {
            var v = [Double](repeating: 0, count: ExerciseMatcher.vectorLength)
            for i in 3..<(ExerciseMatcher.vectorLength - 1) { v[i] = swing }
            v[ExerciseMatcher.vectorLength - 1] = tempo
            return v
        }
        let small = [ExerciseMatcher.Example(exerciseId: "curl", vector: set(0.1, tempo: 0))]
        XCTAssertEqual(ExerciseMatcher.match(set(0.1, tempo: 0.3), library: small)?.confident, true)
        XCTAssertEqual(ExerciseMatcher.match(set(0.1, tempo: 0.7), library: small)?.confident, false)
        let big = [ExerciseMatcher.Example(exerciseId: "jacks", vector: set(1.0, tempo: 0))]
        XCTAssertEqual(ExerciseMatcher.match(set(1.0, tempo: 0.7), library: big)?.confident, true)
        XCTAssertEqual(ExerciseMatcher.size([3, 4]), 5)
    }

    static let expected = """
len 106
fp 3f39d9143feb0306,bffb708fe5ae1926,3ff076c83c1a3e29,bf3327ae147ae148,3f42fb851eb851ec,3f357c28f5c28f5b,bf243ae147ae147b,bf283ae147ae147a,bf11bd70a3d70a3b,3f2f2147ae147ae3,bf18c7ae147ae145,3f272147ae147ae0,bf1119999999999a,3f267d70a3d70a3d,befcb851eb851eb0,bf23bfffffffffff,bf1edc28f5c28f5b,bf0fa3d70a3d70a3,bf3231eb851eb852,bfd994d2e147ae15,bfd29180f5c28f5b,bfc712499999999a,bfb231ef5c28f5c2,3fa4a4ee147ae150,3fc30ccae147ae16,3fd08c6051eb8520,3fd7a44bd70a3d71,3fd9a06051eb8520,3fd2956fae147ae2,3fc723f3d70a3d72,3fb2238147ae147d,bfa46407ae147add,bfc32c7ccccccccc,bfd097e75c28f5c2,bfd7a5be66666665,3fa12fa3d70a3d7a,3fbfb119999999a0,3fcba7e8f5c28f60,3fd3b1f99999999b,3fd55950a3d70a3e,3fceed8cccccccd0,3fc332f333333336,3fadcad70a3d70aa,bfa1005c28f5c286,bfbfdfc7ae147add,bfcb9fb0a3d70a3b,bfd3a90147ae147a,bfd557f70a3d70a2,bfcef0f851eb851d,bfc33587ae147ade,bfadf83333333326,bfe1bd311eb851eb,bfd9ce7bd70a3d70,bfd000b428f5c28f,bfb8ed88f5c28f5d,3fac3a5eb851eb86,3fca8f5000000000,3fd70c93851eb852,3fe06b6b0a3d70a3,3fe1c58733333333,3fd9c88947ae147a,3fcfecc0a3d70a3d,3fb8eb1ae147ae15,bfac1ac000000000,bfcaa10c28f5c290,bfd710623d70a3d8,bfe066f3ae147ae2,bf163851eb851eb3,bf436ae147ae147b,bf3bcb851eb851eb,3ef7c28f5c28f5ce,bf3c9851eb851eb6,3f1df0a3d70a3d73,3f3eecccccccccce,3f40be147ae147ae,bf3e83d70a3d70a3,bee5999999999980,3f35f70a3d70a3d6,3f36866666666666,bf2411eb851eb852,3f20bae147ae147b,3f2587ae147ae146,3f14051eb851eb88,3f416d70a3d70a3e,bf30fc28f5c28f5b,3f428c28f5c28f5c,3f2607ae147ae147,bf34d33333333333,3ecb851eb851ec1a,bf0da3d70a3d70a2,3f1ef0a3d70a3d75,bef4e147ae147ae0,3f1ac7ae147ae148,bf16800000000000,3f1dfae147ae1476,bf33dd70a3d70a3d,bef628f5c28f5c26,bf3e95c28f5c28f3,bf134cccccccccd1,3f4853bd8ce80d43,3fd0163f008a3f3e,3fcacafa91649595,3fd65440a9b951f7,3f4a55ff7d67869a,3f510ed76630c443,3ff0000000000000
curl -> curl 3fc256db2db3b853 400b1a38468513ec true
squat -> squat 3fbbb7e98059aef2 400a3b96293b05fa true
press -> press 3fc1ed960545bb20 3ffda7903fb71e4f true
pushup -> pushup 3fbd1b9ed672e326 3ffcb7f87a0a7663 true
row -> press 4006cb056653af69 40077a986cf9377e false
loo 16 16 16 16
tworeps nil
empty nil
"""
}

/// Synthetic exercise motion for the matcher tests: integer-only so the Kotlin port makes the same input.
private struct MatchGen {
    struct Kind {
        let id: String
        let gravity: [Int]   // ax, ay, az at rest
        let amp: [Int]       // per-axis swing for all six axes
        let shift: [Int]     // per-axis phase shift in quarter periods
    }

    static let curl = Kind(id: "curl", gravity: [0, -3500, 2100], amp: [0, 1800, 1500, 2500, 0, 0], shift: [0, 0, 1, 0, 0, 0])
    static let squat = Kind(id: "squat", gravity: [4000, 0, 800], amp: [1200, 0, 300, 300, 300, 0], shift: [0, 0, 2, 0, 1, 0])
    static let press = Kind(id: "press", gravity: [-3000, 2500, 1000], amp: [900, 900, 0, 0, 1500, 800], shift: [0, 1, 0, 0, 0, 3])
    static let pushup = Kind(id: "pushup", gravity: [-3000, 2400, 1300], amp: [500, 600, 1400, 0, 400, 1800], shift: [0, 0, 1, 0, 2, 0])
    static let kinds = [curl, squat, press, pushup]
    /// Never named, so it must come back "not sure".
    static let row = Kind(id: "row", gravity: [0, 0, 4096], amp: [700, 1500, 0, 0, 0, 2000], shift: [0, 1, 0, 0, 0, 2])

    /// A set of `reps` at `periodMs`, swing scaled by `scale`/100, after 2 s of stillness. Returns the raw
    /// 1-second buffers (baseTs, columns) covering it and the rep completion times.
    static func set(_ k: Kind, reps: Int, periodMs: Int, scale: Int, seed: UInt32)
        -> (buffers: [(Int64, [Int16])], repMs: [Int64]) {
        let baseTs: Int64 = 1_700_000_000
        let startMs = 2000
        let endMs = startMs + reps * periodMs
        let seconds = (endMs + 2000) / 1000 + 1
        var rng = seed
        var buffers: [(Int64, [Int16])] = []
        for s in 0..<seconds {
            var columns = [Int16](repeating: 0, count: 600)
            for i in 0..<100 {
                let t = s * 1000 + i * 10
                for axis in 0..<6 {
                    var v = axis < 3 ? k.gravity[axis] : 0
                    if t >= startMs && t < endMs {
                        let phase = (t - startMs + k.shift[axis] * periodMs / 4) % periodMs
                        let tri = phase < periodMs / 2 ? -1000 + 4000 * phase / periodMs : 3000 - 4000 * phase / periodMs
                        v += k.amp[axis] * scale / 100 * tri / 1000
                    }
                    rng = rng &* 1_103_515_245 &+ 12_345
                    v += Int((rng >> 16) % 41) - 20
                    columns[axis * 100 + i] = Int16(v)
                }
            }
            buffers.append((baseTs + Int64(s), columns))
        }
        let repMs = (1...reps).map { baseTs * 1000 + Int64(startMs + $0 * periodMs) }
        return (buffers, repMs)
    }

    static func fingerprint(_ k: Kind, reps: Int, periodMs: Int, scale: Int, seed: UInt32) -> [Double]? {
        let s = set(k, reps: reps, periodMs: periodMs, scale: scale, seed: seed)
        var points: [ExerciseMatcher.Point] = []
        for (ts, columns) in s.buffers { points += ExerciseMatcher.points(baseTs: ts, columns: columns) }
        return ExerciseMatcher.fingerprint(points: points, repMs: s.repMs)
    }

    static func hex(_ v: Double) -> String { String(v.bitPattern, radix: 16) }

    /// The whole trace the Kotlin test compares against.
    static func trace() -> String {
        var lines: [String] = []
        var library: [ExerciseMatcher.Example] = []
        let variants: [(Int, Int, UInt32)] = [(2000, 100, 1), (1700, 85, 2), (2400, 115, 3), (2100, 95, 4)]
        let periods = ["curl": 2000, "squat": 3000, "press": 2500, "pushup": 1800]
        for k in kinds {
            for (n, v) in variants.enumerated() {
                let period = periods[k.id]! * v.0 / 2000
                guard let f = fingerprint(k, reps: 6 + n, periodMs: period, scale: v.1, seed: v.2 &+ UInt32(k.id.count) &* 7) else {
                    lines.append("\(k.id)#\(n) nil"); continue
                }
                library.append(.init(exerciseId: k.id, vector: f))
            }
        }
        if let first = library.first {
            lines.append("len \(first.vector.count)")
            lines.append("fp " + first.vector.map(hex).joined(separator: ","))
        }
        for k in kinds {
            let f = fingerprint(k, reps: 8, periodMs: periods[k.id]! * 2200 / 2000, scale: 105, seed: 99)!
            let m = ExerciseMatcher.match(f, library: library)!
            lines.append("\(k.id) -> \(m.exerciseId) \(hex(m.distance)) \(m.runnerUpDistance.map(hex) ?? "-") \(m.confident)")
        }
        let r = fingerprint(row, reps: 7, periodMs: 2600, scale: 100, seed: 42)!
        let rm = ExerciseMatcher.match(r, library: library)!
        lines.append("row -> \(rm.exerciseId) \(hex(rm.distance)) \(rm.runnerUpDistance.map(hex) ?? "-") \(rm.confident)")
        let acc = ExerciseMatcher.leaveOneOut(library)
        lines.append("loo \(acc.total) \(acc.correct) \(acc.confident) \(acc.confidentCorrect)")
        let still = fingerprint(curl, reps: 2, periodMs: 2000, scale: 100, seed: 5)
        lines.append("tworeps \(still == nil ? "nil" : "some")")
        lines.append("empty \(ExerciseMatcher.match(library[0].vector, library: []) == nil ? "nil" : "some")")
        return lines.joined(separator: "\n")
    }
}
