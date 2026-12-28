import XCTest
@testable import StrandAnalytics

/// Pins the library's edits (adding, naming, capping, recent order) and its file format. The trace is
/// this file's own output and `ExerciseLibraryTest.kt` checks the Kotlin twin against the same literal;
/// each side also reads a file the other side wrote.
final class ExerciseLibraryTests: XCTestCase {
    private func entry(_ id: String, _ at: Int64) -> ExerciseLibrary.Entry {
        .init(id: id, exerciseId: nil, createdAt: at, namedAt: nil, sessionId: "s1", startMs: at * 1000,
              endMs: at * 1000 + 30_000, reps: 10, vector: [0.5, -0.25, 1e-5])
    }

    /// The sets that still have a fingerprint.
    private func whole(_ lib: [ExerciseLibrary.Entry]) -> [ExerciseLibrary.Entry] { lib.filter { !$0.vector.isEmpty } }

    func testEditsMatchTheOracleTrace() {
        var lines: [String] = []
        var lib: [ExerciseLibrary.Entry] = []
        for i in 0..<210 { lib = ExerciseLibrary.adding(entry(String(format: "p%03d", i), Int64(1000 + i)), to: lib) }
        lines.append("pending \(whole(lib).count) first \(whole(lib).first!.id)")
        for i in 0..<105 {
            lib = ExerciseLibrary.naming(String(format: "p%03d", 100 + i), as: "barbell-curl", at: Int64(5000 + i), in: lib)
        }
        lib = ExerciseLibrary.naming("p010", as: "pushups", at: 9000, in: lib)
        lib = ExerciseLibrary.naming("p011", as: "squat", at: 8000, in: lib)
        lib = ExerciseLibrary.naming("p012", as: "pushups", at: 7000, in: lib)
        let named = whole(lib).filter { $0.exerciseId == "barbell-curl" }
        lines.append("curl \(named.count) oldest \(named.map(\.id).min()!)")
        lines.append("total \(whole(lib).count) examples \(ExerciseLibrary.examples(lib).count)")
        lines.append("recent " + ExerciseLibrary.recentExerciseIds(lib).joined(separator: ","))
        lib = ExerciseLibrary.naming("p010", as: nil, at: 9100, in: lib)
        lib = ExerciseLibrary.removing("p011", from: lib)
        lines.append("after " + ExerciseLibrary.recentExerciseIds(lib).joined(separator: ",") + " total \(whole(lib).count)")
        XCTAssertEqual(lib.count, 209, "only the removed set is gone")
        XCTAssertEqual(lines.joined(separator: "\n"), Self.expected)
    }

    func testAGuessedNameIsKeptButTeachesNothing() {
        var guess = entry("g", 1000)
        guess.exerciseId = "squat"
        var lib = ExerciseLibrary.adding(guess, to: [])
        XCTAssertEqual(lib.first?.exerciseId, "squat")
        XCTAssertEqual(ExerciseLibrary.decode(ExerciseLibrary.encode(lib)), lib)
        XCTAssertTrue(ExerciseLibrary.examples(lib).isEmpty)
        XCTAssertTrue(ExerciseLibrary.recentExerciseIds(lib).isEmpty)

        lib = ExerciseLibrary.naming("g", as: "squat", at: 1100, in: lib)
        XCTAssertEqual(ExerciseLibrary.examples(lib).map(\.exerciseId), ["squat"])
    }

    func testGuessesNeverPushOutSetsTheUserNamed() {
        var lib = ExerciseLibrary.naming("mine", as: "squat", at: 1, in: ExerciseLibrary.adding(entry("mine", 1), to: []))
        for i in 0..<210 {
            var guess = entry(String(format: "g%03d", i), Int64(1000 + i))
            guess.exerciseId = "squat"
            lib = ExerciseLibrary.adding(guess, to: lib)
        }
        XCTAssertEqual(lib.count, 211)
        XCTAssertEqual(whole(lib).count, 201)
        XCTAssertEqual(ExerciseLibrary.examples(lib).count, 1)
    }

    func testASetPastTheLimitKeepsItsPlaceInTheLog() {
        var lib: [ExerciseLibrary.Entry] = []
        for i in 0..<201 { lib = ExerciseLibrary.adding(entry(String(format: "p%03d", i), Int64(1000 + i)), to: lib) }
        XCTAssertTrue(lib[0].vector.isEmpty)
        XCTAssertEqual(lib[0].reps, 10)
        XCTAssertEqual(ExerciseLibrary.decode(ExerciseLibrary.encode(lib)), lib)
        lib = ExerciseLibrary.naming("p000", as: "squat", at: 5000, in: lib)
        XCTAssertEqual(lib[0].exerciseId, "squat")
        XCTAssertTrue(ExerciseLibrary.examples(lib).isEmpty)
    }

    func testDuringTakesOnlyTheWorkoutsSetsEarliestFirst() {
        // Each set lasts 30 seconds from its start.
        let lib = [entry("late", 200), entry("early", 100), entry("before", 60), entry("after", 300), entry("edge", 80)]
        XCTAssertEqual(ExerciseLibrary.during(startMs: 90_000, endMs: 300_000, in: lib).map(\.id), ["edge", "early", "late"])
    }

    func testReadsWhatAndroidWrites() {
        let read = ExerciseLibrary.decode(Data(Self.androidFile.utf8))
        XCTAssertEqual(read, [.init(id: "a", exerciseId: "pushups", createdAt: 10, namedAt: 11, sessionId: "s",
                                    startMs: 1, endMs: 2, reps: 3, vector: [0.1, -2.5, 1e-5])])
        XCTAssertEqual(ExerciseLibrary.decode(ExerciseLibrary.encode(read)), read)
    }

    func testDamagedFileIsEmpty() {
        XCTAssertTrue(ExerciseLibrary.decode(Data("not json".utf8)).isEmpty)
    }

    static let androidFile = #"{"version":1,"sets":[{"id":"a","exerciseId":"pushups","createdAt":10,"namedAt":11,"sessionId":"s","startMs":1,"endMs":2,"reps":3,"vector":[0.1,-2.5,1.0E-5]}]}"#

    static let expected = """
pending 200 first p010
curl 100 oldest p105
total 195 examples 103
recent pushups,squat,barbell-curl
after pushups,barbell-curl total 194
"""
}
