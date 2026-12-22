import XCTest
@testable import StrandAnalytics

/// Pins the timeline's swing per second and the stretch a tap selects. The trace is this file's own
/// output and `WorkoutTimelineTest.kt` checks the Kotlin twin against the same literal.
final class WorkoutTimelineTests: XCTestCase {
    /// A strip with a gap in the recording: quiet, a 12-second burst with a 2-second lull, quiet, a short
    /// burst, then 20 missing seconds and a burst at the very end.
    private func strip() -> (seconds: [Int64], g: [Double]) {
        var seconds: [Int64] = [], g: [Double] = []
        for t in Int64(1_000)..<1_060 {
            seconds.append(t)
            switch t {
            case 1_010..<1_016, 1_018..<1_024: g.append(0.4)
            case 1_016, 1_017: g.append(0.1)
            case 1_040, 1_041: g.append(0.25)
            default: g.append(0.05)
            }
        }
        for t in Int64(1_080)..<1_084 { seconds.append(t); g.append(t >= 1_082 ? 0.9 : 0.02) }
        return (seconds, g)
    }

    func testTraceMatchesTheOracle() {
        let (seconds, g) = strip()
        var lines: [String] = []
        for tap: Int64 in [1_013, 1_017, 1_026, 1_028, 1_041, 1_044, 1_002, 1_058, 1_070, 1_083, 900, 2_000] {
            let span = WorkoutTimeline.span(around: tap, seconds: seconds, g: g)
            lines.append("tap \(tap) -> \(span.startMs)-\(span.endMs)")
        }
        let empty = WorkoutTimeline.span(around: 50, seconds: [], g: [])
        lines.append("empty -> \(empty.startMs)-\(empty.endMs)")
        var columns = [Int16](repeating: 0, count: 600)
        columns[5] = -2_048; columns[150] = 1_000; columns[160] = -1_000; columns[350] = 30_000
        lines.append("intensity \(WorkoutTimeline.intensity(columns: columns)!) short \(WorkoutTimeline.intensity(columns: [1, 2]) == nil)")
        XCTAssertEqual(lines.joined(separator: "\n"), Self.expected)
    }

    static let expected = """
tap 1013 -> 1010000-1024000
tap 1017 -> 1010000-1024000
tap 1026 -> 1010000-1024000
tap 1028 -> 1018000-1039000
tap 1041 -> 1040000-1042000
tap 1044 -> 1040000-1042000
tap 1002 -> 1000000-1013000
tap 1058 -> 1048000-1069000
tap 1070 -> 1060000-1081000
tap 1083 -> 1082000-1084000
tap 900 -> 1000000-1011000
tap 2000 -> 1073000-1084000
empty -> 40000-61000
intensity 0.5 short true
"""
}
