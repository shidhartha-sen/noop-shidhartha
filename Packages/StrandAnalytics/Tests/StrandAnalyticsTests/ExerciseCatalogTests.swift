import XCTest
@testable import StrandAnalytics

/// Searches the real bundled catalog. The expected trace is this file's own output, and
/// `ExerciseCatalogTest.kt` checks the Kotlin twin against the same literal.
final class ExerciseCatalogTests: XCTestCase {
    private func catalog() throws -> [ExerciseCatalog.Entry] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Strand/Resources/ExerciseCatalog.json"))
        return ExerciseCatalog.parse(data)
    }

    func testSearchMatchesTheOracleTrace() throws {
        let entries = try catalog()
        var lines = ["count \(entries.count)"]
        for q in ["", "push up", "curl", "Bench Press", "squat", "jumping", "dumbbell row", "zzz", "Pull-Up"] {
            let r = ExerciseCatalog.search(q, in: entries, recentIds: q.isEmpty ? ["burpees", "missing", "pullups"] : [])
            lines.append("[\(q)] \(r.count): " + r.prefix(5).map(\.id).joined(separator: ","))
        }
        XCTAssertEqual(lines.joined(separator: "\n"), Self.expected)
    }

    func testCatalogIsBigEnoughAndUnique() throws {
        let entries = try catalog()
        XCTAssertGreaterThanOrEqual(entries.count, 400)
        XCTAssertEqual(Set(entries.map(\.id)).count, entries.count)
    }

    func testMalformedJSONGivesAnEmptyList() {
        XCTAssertTrue(ExerciseCatalog.parse(Data("{".utf8)).isEmpty)
    }

    static let expected = """
count 774
[] 774: burpees,pullups,3-4-sit-up,ab-crunch-machine,ab-roller
[push up] 21: push-up-to-side-plank,push-up-wide,push-ups-close-triceps-position,push-ups-with-feet-elevated,push-ups-with-feet-on-an-exercise-ball
[curl] 69: alternate-hammer-curl,alternate-incline-dumbbell-curl,ball-leg-curl,barbell-curl,barbell-curls-lying-against-an-incline
[Bench Press] 21: bench-press-powerlifting,bench-press-with-bands,bench-press-with-chains,barbell-bench-press-medium-grip,barbell-guillotine-bench-press
[squat] 56: squat-jerk,squat-with-bands,squat-with-chains,squat-with-plate-movers,squats-with-bands
[jumping] 2: jumping-jacks,rope-jumping
[dumbbell row] 7: bent-over-two-dumbbell-row,bent-over-two-dumbbell-row-with-palms-in,dumbbell-deadlift-row,dumbbell-incline-row,dumbbell-one-arm-upright-row
[zzz] 0: 
[Pull-Up] 8: pullups,band-assisted-pull-up,rocky-pull-ups-pulldowns,scapular-pull-up,seated-two-arm-palms-up-low-pulley-wrist-curl
"""
}
