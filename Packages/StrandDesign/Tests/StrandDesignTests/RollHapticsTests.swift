import XCTest
@testable import StrandDesign

/// The haptic schedule for a rolling hero number (2026-11-28 reference look). Twin of android RollHapticsTest.kt.
final class RollHapticsTests: XCTestCase {
    func testNineHundredMsRollTicksEverySixtyMs() {
        XCTAssertEqual(RollHaptics.tickTimesMs(durationMs: 900), (1...14).map { $0 * 60 })
    }

    func testShortRollGetsOneTick() {
        XCTAssertEqual(RollHaptics.tickTimesMs(durationMs: 100, intervalMs: 60), [60])
    }

    func testNoDurationNoTicks() {
        XCTAssertEqual(RollHaptics.tickTimesMs(durationMs: 0), [])
        XCTAssertEqual(RollHaptics.tickTimesMs(durationMs: 900, intervalMs: 0), [])
    }

    func testDurationIsTheSharedRollLength() {
        XCTAssertEqual(RollHaptics.rollDurationMs, 900)
    }
}
