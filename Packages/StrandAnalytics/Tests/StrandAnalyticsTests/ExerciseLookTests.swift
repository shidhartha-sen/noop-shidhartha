import XCTest
import WhoopStore
@testable import StrandAnalytics

/// Names as people type them, against the real bundled catalog. Same literals as Kotlin `ExerciseLookTest`.
final class ExerciseLookTests: XCTestCase {
    private func catalog() throws -> [ExerciseCatalog.Entry] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return ExerciseCatalog.parse(try Data(contentsOf: root.appendingPathComponent("Strand/Resources/ExerciseCatalog.json")))
    }

    func testTypedNames() throws {
        let entries = try catalog()
        let typed = ["Bench Press", "squat", "Wide Grip Lat Pulldown", "RDL", "pull-ups", "Leg press", "My lift", "", "Dumbbell Bench Press"]
        XCTAssertEqual(typed.map { ExerciseLook.entry(for: $0, in: entries)?.id ?? "-" },
                       ["barbell-bench-press-medium-grip", "barbell-squat", "wide-grip-lat-pulldown", "romanian-deadlift",
                        "pullups", "leg-press", "-", "-", "dumbbell-bench-press"])
        XCTAssertFalse(ExerciseLook.pictured.contains("dumbbell-bench-press"))
    }

    func testEveryNamedIdIsInTheCatalogAndHasAPicture() throws {
        let ids = Set(try catalog().map(\.id))
        XCTAssertTrue(ExerciseLook.pictured.isSubset(of: ids))
        XCTAssertEqual(Set(ExerciseLook.otherNames.values).subtracting(ExerciseLook.pictured), [])
    }

    func testMuscles() throws {
        let counts = Dictionary(grouping: try catalog(), by: { ExerciseLook.muscle(of: $0)?.rawValue ?? "-" }).mapValues(\.count)
        XCTAssertEqual(counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "),
                       "-=121 abductors=2 abs=88 adductors=7 biceps=50 calves=15 chest=80 forearms=23 glutes=17 hamstrings=61 lats=35 lowerBack=15 neck=5 quads=139 traps=15 triceps=69 upperBack=32")
    }
}
