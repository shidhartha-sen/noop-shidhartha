import XCTest
@testable import StrandAnalytics

/// `RepDetector` on synthetic workouts. Per the derived-signal rule this proves the detector TRACKS a
/// varying input, not one lucky match: different rep counts (5, 6, 8, 10, 12, 20), tempos (1 to 4 s a
/// rep), axes (a curl-like swing, a jumping-jack-like swing, a squat-like vertical move) and two sets in
/// one session all come back exact, while stillness, two stray reps, sub-threshold jiggle, uneven fidgeting
/// and walking (a 0.6 g arm swing with a footstep jolt every 500 ms) open no set, and jumping jacks that land
/// hard on every rep still count.
/// Real-strap validation is still to come.
final class RepDetectorTests: XCTestCase {
    private let cases: [(String, [RepGen.Seg])] = [
        ("still", [.rest(ms: 20_000)]),
        ("twoReps", [.rest(ms: 3_000), .reps(count: 2, periodMs: 1_500, amp: 2_000, axis: 0), .rest(ms: 8_000)]),
        ("curls10", [.rest(ms: 3_000), .reps(count: 10, periodMs: 2_000, amp: 2_500, axis: 0), .rest(ms: 8_000)]),
        ("jacks20", [.rest(ms: 3_000), .reps(count: 20, periodMs: 1_000, amp: 3_000, axis: 1), .rest(ms: 8_000)]),
        ("squats6slow", [.rest(ms: 3_000), .reps(count: 6, periodMs: 4_000, amp: 1_600, axis: 2), .rest(ms: 8_000)]),
        ("twoSets", [.rest(ms: 3_000), .reps(count: 8, periodMs: 1_500, amp: 2_000, axis: 0), .rest(ms: 30_000),
                     .reps(count: 12, periodMs: 1_200, amp: 2_000, axis: 1), .rest(ms: 8_000)]),
        ("tiny", [.rest(ms: 3_000), .reps(count: 10, periodMs: 1_000, amp: 300, axis: 0), .rest(ms: 8_000)]),
        ("openAtEnd", [.rest(ms: 3_000), .reps(count: 5, periodMs: 1_000, amp: 2_000, axis: 0)]),
        // An arm swinging 0.6 g at a steady 1 s while a footstep jolts the wrist every 500 ms: walking.
        ("walking", [.rest(ms: 3_000), .spiky(count: 20, periodMs: 1_000, amp: 1_200, axis: 0, spikeEveryMs: 500),
                     .rest(ms: 8_000)]),
        // Jumping jacks land once a rep too, but swing 2 g, so they count.
        ("jacksLanding", [.rest(ms: 3_000), .spiky(count: 10, periodMs: 1_000, amp: 4_000, axis: 1, spikeEveryMs: 1_000),
                          .rest(ms: 8_000)]),
        // Uneven fidgeting: big enough swings, but no two gaps alike.
        ("fidget", [.rest(ms: 3_000), .irregular(periodsMs: [700, 2_500, 800, 3_000, 900, 2_800], amp: 1_500, axis: 0),
                    .rest(ms: 8_000)]),
        // Curls, then walking away: the walk adds no reps and the set ends on its own.
        ("curlsThenWalk", [.rest(ms: 3_000), .reps(count: 6, periodMs: 1_500, amp: 2_500, axis: 0),
                           .spiky(count: 10, periodMs: 1_000, amp: 1_200, axis: 0, spikeEveryMs: 500), .rest(ms: 8_000)]),
    ]
    /// The detector's full event trace per case. The Kotlin twin's test carries the same strings.
    private let expected: [String: String] = [
        "still": "",
        "twoReps": "",
        "curls10": "setStart#1/0@3400 rep#1/1@4700 rep#1/2@6700 rep#1/3@8700 rep#1/4@10700 rep#1/5@12700 rep#1/6@14700 rep#1/7@16700 rep#1/8@18700 rep#1/9@20700 rep#1/10@22700 setEnd#1/10@22700",
        "jacks20": "setStart#1/0@3200 rep#1/1@3900 rep#1/2@4900 rep#1/3@5900 rep#1/4@6900 rep#1/5@7900 rep#1/6@8900 rep#1/7@9900 rep#1/8@10900 rep#1/9@11900 rep#1/10@12900 rep#1/11@13900 rep#1/12@14900 rep#1/13@15900 rep#1/14@16900 rep#1/15@17900 rep#1/16@18900 rep#1/17@19900 rep#1/18@20900 rep#1/19@21900 rep#1/20@22900 setEnd#1/20@22900",
        "squats6slow": "setStart#1/0@3800 rep#1/1@6500 rep#1/2@10500 rep#1/3@14500 rep#1/4@18500 rep#1/5@22500 rep#1/6@26500 setEnd#1/6@26500",
        "twoSets": "setStart#1/0@3300 rep#1/1@4300 rep#1/2@5800 rep#1/3@7300 rep#1/4@8800 rep#1/5@10300 rep#1/6@11800 rep#1/7@13300 rep#1/8@14800 setEnd#1/8@14800 setStart#2/0@45200 rep#2/1@46000 rep#2/2@47200 rep#2/3@48400 rep#2/4@49600 rep#2/5@50800 rep#2/6@52000 rep#2/7@53200 rep#2/8@54400 rep#2/9@55600 rep#2/10@56800 rep#2/11@58000 rep#2/12@59200 setEnd#2/12@59200",
        "tiny": "",
        "openAtEnd": "setStart#1/0@3200 rep#1/1@3900 rep#1/2@4900 rep#1/3@5900 rep#1/4@6900 rep#1/5@7900 setEnd#1/5@7900",
        "walking": "",
        "jacksLanding": "setStart#1/0@3200 rep#1/1@3900 rep#1/2@4900 rep#1/3@5900 rep#1/4@6900 rep#1/5@7900 rep#1/6@8900 rep#1/7@9900 rep#1/8@10900 rep#1/9@11900 rep#1/10@12900 setEnd#1/10@12900",
        "fidget": "",
        "curlsThenWalk": "setStart#1/0@3300 rep#1/1@4300 rep#1/2@5800 rep#1/3@7300 rep#1/4@8800 rep#1/5@10300 rep#1/6@11800 setEnd#1/6@11800",
    ]

    func testRecoversEveryInjectedRepCount() {
        for (name, segs) in cases {
            XCTAssertEqual(RepGen.run(segs), expected[name], name)
        }
    }

    func testRepsArriveOneAtATimeInsideASet() {
        var detector = RepDetector()
        let frames = RepGen.session([.rest(ms: 3_000), .reps(count: 6, periodMs: 1_000, amp: 2_000, axis: 0)])
        var repCounts: [Int] = []
        for (i, frame) in frames.enumerated() {
            for event in detector.ingest(baseTs: Int64(i), columns: frame) where event.kind == .rep {
                repCounts.append(event.reps)
            }
        }
        XCTAssertEqual(repCounts, [1, 2, 3, 4, 5, 6])
    }

    func testDiscardedSetIsDroppedAndItsNumberReused() {
        var detector = RepDetector()
        let frames = RepGen.session([.rest(ms: 3_000), .reps(count: 6, periodMs: 1_000, amp: 2_000, axis: 0),
                                     .rest(ms: 3_000), .reps(count: 6, periodMs: 1_000, amp: 2_000, axis: 0),
                                     .rest(ms: 8_000)])
        var out: [String] = []
        var discarded = false
        for (i, frame) in frames.enumerated() {
            for e in detector.ingest(baseTs: Int64(i), columns: frame) {
                out.append("\(e.kind.rawValue)#\(e.set)/\(e.reps)")
                if e.kind == .rep, e.reps == 4, !discarded {
                    detector.discardSet()
                    discarded = true
                }
            }
        }
        XCTAssertEqual(out.joined(separator: " "), "setStart#1/0 rep#1/1 rep#1/2 rep#1/3 rep#1/4 setStart#1/0 rep#1/1 rep#1/2 rep#1/3 rep#1/4 rep#1/5 rep#1/6 setEnd#1/6")
    }

    func testIgnoresBuffersOfTheWrongSize() {
        var detector = RepDetector()
        XCTAssertEqual(detector.ingest(baseTs: 0, columns: [Int16](repeating: 0, count: 599)), [])
    }
}

/// Synthetic session for `RepDetectorTests`: segments of rest or reps. A rep is one triangle cycle on axis `axis`, starting and
/// ending at -amp, peaking at +amp, over `periodMs`. Gravity sits on z. Returns 1-second column buffers.
enum RepGen {
    enum Seg {
        case rest(ms: Int)
        case reps(count: Int, periodMs: Int, amp: Int, axis: Int)
        /// Reps with a 30 ms, 0.75 g jolt on z every `spikeEveryMs`, as a footstep or a landing gives.
        case spiky(count: Int, periodMs: Int, amp: Int, axis: Int, spikeEveryMs: Int)
        /// One rep per period, each a different length.
        case irregular(periodsMs: [Int], amp: Int, axis: Int)
    }
    /// One triangle rep cycle, appended to `samples`.
    private static func cycle(_ samples: inout [(Int, Int, Int)], periodMs: Int, amp: Int, axis: Int) {
        let n = periodMs / 10
        for i in 0..<n {
            let half = n / 2
            let v = i < half ? -amp + (2 * amp * i) / half : amp - (2 * amp * (i - half)) / (n - half)
            var s = (0, 0, 4096)
            if axis == 0 { s.0 = v } else if axis == 1 { s.1 = v } else { s.2 = 4096 + v }
            samples.append(s)
        }
    }
    static func session(_ segs: [Seg]) -> [[Int16]] {
        var samples: [(Int, Int, Int)] = []
        for seg in segs {
            switch seg {
            case .rest(let ms):
                for _ in 0..<(ms / 10) { samples.append((0, 0, 4096)) }
            case .reps(let count, let periodMs, let amp, let axis):
                for _ in 0..<count { cycle(&samples, periodMs: periodMs, amp: amp, axis: axis) }
            case .spiky(let count, let periodMs, let amp, let axis, let spikeEveryMs):
                let start = samples.count
                for _ in 0..<count { cycle(&samples, periodMs: periodMs, amp: amp, axis: axis) }
                for i in start..<samples.count where ((i - start) * 10) % spikeEveryMs < 30 {
                    samples[i].2 += 3_000
                }
            case .irregular(let periodsMs, let amp, let axis):
                for p in periodsMs { cycle(&samples, periodMs: p, amp: amp, axis: axis) }
            }
        }
        while samples.count % 100 != 0 { samples.append((0, 0, 4096)) }
        var frames: [[Int16]] = []
        for f in stride(from: 0, to: samples.count, by: 100) {
            var c = [Int16](repeating: 0, count: 600)
            for i in 0..<100 {
                c[i] = Int16(samples[f + i].0); c[100 + i] = Int16(samples[f + i].1); c[200 + i] = Int16(samples[f + i].2)
            }
            frames.append(c)
        }
        return frames
    }
    static func run(_ segs: [Seg]) -> String {
        var d = RepDetector()
        var out: [String] = []
        let frames = session(segs)
        for (i, f) in frames.enumerated() {
            for e in d.ingest(baseTs: 1_700_000_000 + Int64(i), columns: f) { out.append("\(e.kind.rawValue)#\(e.set)/\(e.reps)@\(e.atMs - 1_700_000_000_000)") }
        }
        for e in d.finish() { out.append("\(e.kind.rawValue)#\(e.set)/\(e.reps)@\(e.atMs - 1_700_000_000_000)") }
        return out.joined(separator: " ")
    }
}
