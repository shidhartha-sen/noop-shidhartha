import XCTest
@testable import Strand

/// The Readings table draws the newest five rows until expanded. Twin of the Kotlin `VisibleReadingRowsTest`.
final class VisibleReadingRowsTests: XCTestCase {
    private func rows(_ n: Int) -> [VitalReadingRow] {
        (1...n).map { VitalReadingRow(time: "d\($0)", value: "\($0)", source: "Whoop") }
    }

    func testCollapsedShowsTheNewestFive() {
        XCTAssertEqual(visibleReadingRows(rows(12), expanded: false), Array(rows(12).prefix(5)))
    }

    func testExpandedShowsEveryRow() {
        XCTAssertEqual(visibleReadingRows(rows(12), expanded: true).count, 12)
    }

    func testShortListsAreUntouched() {
        XCTAssertEqual(visibleReadingRows(rows(3), expanded: false), rows(3))
    }
}
