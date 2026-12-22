import XCTest
import StrandAnalytics
@testable import Strand

/// Labels persist across a reload, ride the export, and go with the workout they belong to.
@MainActor
final class ExerciseLibraryStoreLabelsTests: XCTestCase {
    func testLabelsPersistExportAndGoWithTheirWorkout() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ExerciseLibraryStore(directory: dir)
        store.label(sessionId: "s1", startMs: 1_000, endMs: 9_000, exerciseId: "pushups", reps: 10)
        store.label(sessionId: "s1", startMs: 20_000, endMs: 25_000, exerciseId: nil, reps: 4)
        store.label(sessionId: "s2", startMs: 1_000, endMs: 2_000, exerciseId: "squat", reps: 8)

        let reloaded = ExerciseLibraryStore(directory: dir)
        let s1 = reloaded.labels(in: "s1")
        XCTAssertEqual(s1.map(\.exerciseId), ["pushups", nil])
        XCTAssertEqual(s1.map(\.reps), [10, 0])
        XCTAssertEqual(WorkoutLabels.decode(reloaded.labelsExport("s1")), s1)

        reloaded.removeSession("s1")
        XCTAssertTrue(ExerciseLibraryStore(directory: dir).labels(in: "s1").isEmpty)
        XCTAssertEqual(ExerciseLibraryStore(directory: dir).labels(in: "s2").count, 1)

        reloaded.removeLabel(try XCTUnwrap(reloaded.labels(in: "s2").first).id)
        XCTAssertTrue(ExerciseLibraryStore(directory: dir).labels(in: "s2").isEmpty)
    }
}
