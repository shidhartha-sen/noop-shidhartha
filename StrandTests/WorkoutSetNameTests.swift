import XCTest
@testable import Strand

/// Pins what a detected set is called: once a name has been on screen, the set keeps one.
/// Twin of the naming tests in Kotlin `WorkoutMotionRecorderTest`.
final class WorkoutSetNameTests: XCTestCase {
    private let set = WorkoutMotionRecorder.TrackedSet(number: 1, reps: 3, startMs: 0, endMs: nil)

    func testNameStaysWhenTheGuessFades() {
        let faded = set.withGuess("jumping-jacks").withGuess(nil).withGuess(nil)
        XCTAssertNil(faded.modelGuess)
        XCTAssertEqual(faded.exerciseId, "jumping-jacks")
    }

    func testANewerGuessReplacesTheOldOne() {
        XCTAssertEqual(set.withGuess("jumping-jacks").withGuess(nil).withGuess("pushups").exerciseId, "pushups")
    }

    func testTheUsersPickWins() {
        var picked = set.withGuess("jumping-jacks")
        picked.chosenId = "burpees"
        XCTAssertEqual(picked.withGuess("pushups").withGuess(nil).exerciseId, "burpees")
    }

    func testASetThatNeverShowedANameHasNone() {
        XCTAssertNil(set.withGuess(nil).exerciseId)
    }
}
