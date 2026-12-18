import XCTest
@testable import StrandDesign

/// Pins the 2026-11-28 type scale-up. Twin of android TypeScaleTest.kt.
final class TypeScaleTests: XCTestCase {
    func testNumberScale() { XCTAssertEqual(StrandFont.numberScale, 1.3, accuracy: 0.0001) }
    func testTileHoldsTheLargerValue() { XCTAssertEqual(NoopMetrics.tileHeight, 132) }
}
