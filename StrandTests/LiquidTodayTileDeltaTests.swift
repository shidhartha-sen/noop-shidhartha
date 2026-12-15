import XCTest
@testable import Strand

/// Pins the Key Metrics tile "vs N-day avg" delta. The cases and expected values match the Android
/// twin's `KeyTileDeltaTest`, so the two platforms print the same figure for the same inputs.
final class LiquidTodayTileDeltaTests: XCTestCase {

    func testNeedsCurrentAndThreePoints() {
        XCTAssertNil(LiquidTodayView.keyTileDelta(current: nil, window: [1, 2, 3]))
        XCTAssertNil(LiquidTodayView.keyTileDelta(current: 5, window: [1, 2]))
    }

    func testDifferenceFromWindowMean() {
        XCTAssertEqual(LiquidTodayView.keyTileDelta(current: 64, window: [58, 60, 62, 60]), 4)
        XCTAssertEqual(LiquidTodayView.keyTileDelta(current: 49, window: [50, 52, 54]), -3)
    }

    func testRoundsHalfAwayFromZero() {
        XCTAssertEqual(LiquidTodayView.keyTileDelta(current: 1.5, window: [1, 1, 1]), 1)
        XCTAssertEqual(LiquidTodayView.keyTileDelta(current: 0.5, window: [1, 1, 1]), -1)
        XCTAssertEqual(LiquidTodayView.keyTileDelta(current: 15.4, window: [15, 15, 15], decimals: 1)!, 0.4, accuracy: 1e-9)
    }

    func testTinyDifferenceIsZero() {
        XCTAssertEqual(LiquidTodayView.keyTileDelta(current: 60.2, window: [60, 60, 60]), 0)
    }

    func testTextIsUnsignedLocaleMagnitude() {
        let us = Locale(identifier: "en_US"), de = Locale(identifier: "de_DE")
        XCTAssertEqual(LiquidTodayView.keyTileDeltaText(4, locale: us), "4")
        XCTAssertEqual(LiquidTodayView.keyTileDeltaText(-3, locale: us), "3")
        XCTAssertEqual(LiquidTodayView.keyTileDeltaText(1240, locale: us), "1,240")
        XCTAssertEqual(LiquidTodayView.keyTileDeltaText(0.4, decimals: 1, locale: de), "0,4")
    }
}
