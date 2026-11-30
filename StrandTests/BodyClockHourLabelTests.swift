import XCTest
@testable import Strand

/// The body-clock dial numerals follow the system clock format. Twin of the Kotlin `BodyClockHourLabelTest`.
final class BodyClockHourLabelTests: XCTestCase {
    func test24HourReadsTwoDigits() {
        XCTAssertEqual([0, 6, 12, 18].map { bodyClockHourLabel($0, uses24Hour: true, amSymbol: "AM", pmSymbol: "PM") },
                       ["00", "06", "12", "18"])
    }

    func test12HourReadsWithAmPm() {
        XCTAssertEqual([0, 6, 12, 18].map { bodyClockHourLabel($0, uses24Hour: false, amSymbol: "AM", pmSymbol: "PM") },
                       ["12 AM", "6 AM", "12 PM", "6 PM"])
    }
}
