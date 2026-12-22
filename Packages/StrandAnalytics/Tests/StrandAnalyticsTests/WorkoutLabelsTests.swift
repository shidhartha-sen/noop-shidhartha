import XCTest
@testable import StrandAnalytics

/// Pins the label edits (replacing what a new label overlaps, refusals, covering a detected set) and the
/// file format. The trace is this file's own output and `WorkoutLabelsTest.kt` checks the Kotlin twin
/// against the same literal; each side also reads a file the other side wrote.
final class WorkoutLabelsTests: XCTestCase {
    private func label(_ id: String, _ session: String, _ start: Int64, _ end: Int64, _ exercise: String?,
                       _ reps: Int) -> WorkoutLabels.Label {
        .init(id: id, sessionId: session, startMs: start, endMs: end, exerciseId: exercise, reps: reps, createdAt: 100)
    }

    private func line(_ labels: [WorkoutLabels.Label]) -> String {
        labels.map { "\($0.id):\($0.sessionId):\($0.startMs)-\($0.endMs):\($0.exerciseId ?? "-"):\($0.reps)" }
            .joined(separator: " ")
    }

    private func covering(_ start: Int64, _ end: Int64, _ labels: [WorkoutLabels.Label]) -> String {
        WorkoutLabels.covering(sessionId: "s1", startMs: start, endMs: end, in: labels)?.id ?? "none"
    }

    func testEditsMatchTheOracleTrace() {
        var lines: [String] = []
        var labels: [WorkoutLabels.Label] = []
        labels = WorkoutLabels.adding(label("b", "s1", 20_000, 30_000, "pushups", 10), to: labels)
        labels = WorkoutLabels.adding(label("a", "s1", 0, 10_000, nil, 7), to: labels)
        labels = WorkoutLabels.adding(label("c", "s2", 5_000, 25_000, "squat", 8), to: labels)
        lines.append("three " + line(labels))
        labels = WorkoutLabels.adding(label("d", "s1", 8_000, 22_000, "barbell-curl", 12), to: labels)
        lines.append("overlap " + line(labels))
        labels = WorkoutLabels.adding(label("e", "s1", 30_000, 40_000, "pushups", 9), to: labels)
        lines.append("touching " + line(labels))
        labels = WorkoutLabels.adding(label("f", "s1", 50_000, 50_000, "pushups", 9), to: labels)
        labels = WorkoutLabels.adding(label("g", "s1", 50_000, 60_000, "pushups", 1_000), to: labels)
        lines.append("refused " + line(labels))
        labels = WorkoutLabels.adding(label("e", "s1", 31_000, 39_000, "pushups", 10), to: labels)
        lines.append("replaced " + line(labels))
        lines.append("session " + line(WorkoutLabels.inSession("s1", labels)))
        lines.append("cover " + [covering(8_000, 22_000, labels), covering(20_000, 34_000, labels),
                                 covering(28_000, 40_000, labels), covering(0, 5_000, labels),
                                 covering(36_000, 50_000, labels)].joined(separator: ","))
        labels = WorkoutLabels.removing("d", from: labels)
        lines.append("removed " + line(labels))
        labels = WorkoutLabels.removingSession("s1", from: labels)
        lines.append("dropped " + line(labels))
        XCTAssertEqual(lines.joined(separator: "\n"), Self.expected)
    }

    func testNotAnExerciseCarriesNoReps() {
        XCTAssertEqual(WorkoutLabels.adding(label("x", "s", 0, 1, nil, 12), to: []).map(\.reps), [0])
        XCTAssertEqual(WorkoutLabels.adding(label("x", "s", 0, 1, "pushups", -3), to: []).map(\.reps), [0])
        XCTAssertFalse(label("x", "s", 0, 1, nil, 0).isExercise)
    }

    func testReadsWhatAndroidWritesAndRoundTrips() {
        let read = WorkoutLabels.decode(Data(Self.androidFile.utf8))
        XCTAssertEqual(read, [label("a", "s", 1_000, 2_000, nil, 0), label("b", "s", 3_000, 9_000, "pushups", 10)])
        XCTAssertEqual(String(decoding: WorkoutLabels.encode(read), as: UTF8.self), Self.swiftFile)
        XCTAssertEqual(WorkoutLabels.decode(WorkoutLabels.encode(read)), read)
    }

    func testDamagedFileIsEmpty() {
        XCTAssertTrue(WorkoutLabels.decode(Data("not json".utf8)).isEmpty)
    }

    static let androidFile = #"{"version":1,"labels":[{"id":"b","sessionId":"s","startMs":3000,"endMs":9000,"exerciseId":"pushups","reps":10,"createdAt":100},{"id":"a","sessionId":"s","startMs":1000,"endMs":2000,"reps":0,"createdAt":100},{"id":"z","sessionId":"s","startMs":5,"endMs":5,"reps":0,"createdAt":100}]}"#

    static let swiftFile = #"{"labels":[{"createdAt":100,"endMs":2000,"id":"a","reps":0,"sessionId":"s","startMs":1000},{"createdAt":100,"endMs":9000,"exerciseId":"pushups","id":"b","reps":10,"sessionId":"s","startMs":3000}],"version":1}"#

    static let expected = """
three a:s1:0-10000:-:0 b:s1:20000-30000:pushups:10 c:s2:5000-25000:squat:8
overlap d:s1:8000-22000:barbell-curl:12 c:s2:5000-25000:squat:8
touching d:s1:8000-22000:barbell-curl:12 e:s1:30000-40000:pushups:9 c:s2:5000-25000:squat:8
refused d:s1:8000-22000:barbell-curl:12 e:s1:30000-40000:pushups:9 c:s2:5000-25000:squat:8
replaced d:s1:8000-22000:barbell-curl:12 e:s1:31000-39000:pushups:10 c:s2:5000-25000:squat:8
session d:s1:8000-22000:barbell-curl:12 e:s1:31000-39000:pushups:10
cover d,none,e,none,none
removed e:s1:31000-39000:pushups:10 c:s2:5000-25000:squat:8
dropped c:s2:5000-25000:squat:8
"""
}
