import XCTest
@testable import Strand

/// The body-clock dial numerals follow the app's clock format. Twin of the Kotlin `BodyClockHourLabelTest`.
final class BodyClockHourLabelTests: XCTestCase {
    func test24HourReadsTwoDigits() {
        XCTAssertEqual([0, 6, 12, 18].map { bodyClockHourLabel($0, uses24Hour: true, amSymbol: "AM", pmSymbol: "PM") },
                       ["00", "06", "12", "18"])
    }

    func test12HourReadsWithAmPm() {
        XCTAssertEqual([0, 6, 12, 18].map { bodyClockHourLabel($0, uses24Hour: false, amSymbol: "AM", pmSymbol: "PM") },
                       ["12 AM", "6 AM", "12 PM", "6 PM"])
    }

    /// On a 12-hour clock the three-hour numerals drop AM/PM so the widest label clears the lane.
    func test12HourThreeHourMarksAreBare() {
        XCTAssertEqual([3, 9, 15, 21].map { bodyClockHourLabel($0, uses24Hour: false, withPeriod: false, amSymbol: "AM", pmSymbol: "PM") },
                       ["3", "9", "3", "9"])
        XCTAssertEqual(bodyClockHourLabel(15, uses24Hour: true, withPeriod: false, amSymbol: "AM", pmSymbol: "PM"), "15")
    }
}
