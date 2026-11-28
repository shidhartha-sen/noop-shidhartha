import XCTest
import SwiftUI
@testable import StrandDesign

/// Twin of android RangeStatusPillTest.kt: the pill's icon colour mapping.
final class RangeStatusPillTests: XCTestCase {
    private func same(_ a: Color, _ b: Color) -> Bool {
        let x = a.rgbaComponents, y = b.rgbaComponents
        return abs(x.r - y.r) < 0.01 && abs(x.g - y.g) < 0.01 && abs(x.b - y.b) < 0.01
    }
    func testWithinIsGreen() { XCTAssertTrue(same(RangeStatus.within.iconTint, StrandPalette.statusPositive)) }
    func testElevatedIsAmber() { XCTAssertTrue(same(RangeStatus.elevated.iconTint, StrandPalette.statusWarning)) }
    func testLowIsAmber() { XCTAssertTrue(same(RangeStatus.low.iconTint, StrandPalette.statusWarning)) }
    func testSymbols() {
        XCTAssertEqual(RangeStatus.within.symbol, "checkmark")
        XCTAssertEqual(RangeStatus.elevated.symbol, "exclamationmark.triangle.fill")
    }
}
