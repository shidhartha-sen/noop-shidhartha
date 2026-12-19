import XCTest
@testable import StrandDesign

/// Pins the metric tile to the size that holds its 34pt value, now that numbers render at the size asked
/// for. Twin of android TypeScaleTest.kt, which also pins the shared type sizes (Apple's text styles carry
/// them here, so there is no number to read back on this side).
final class TypeScaleTests: XCTestCase {
    func testTileHoldsTheValue() {
        XCTAssertEqual(NoopMetrics.tileHeight, 112)
        XCTAssertEqual(NoopMetrics.keyMetricTileHeight, 130)
    }
}
