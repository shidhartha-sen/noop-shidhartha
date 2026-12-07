import XCTest
@testable import Strand

/// The body-clock dial numerals and header times follow the system clock format. Twin of the Kotlin
/// `BodyClockHourLabelTest`, same inputs and expected strings. The times avoid half-minute inputs, where
/// the two platforms' rounding conventions are the only thing that could differ.
final class BodyClockHourLabelTests: XCTestCase {
    private let hours = [0, 2, 6, 10, 12, 14, 18, 22]

    func test24HourNumeralsReadTwoDigits() {
        XCTAssertEqual(hours.map { bodyClockHourLabel($0, uses24Hour: true) },
                       ["00", "02", "06", "10", "12", "14", "18", "22"])
    }

    /// No AM/PM on the dial: the sparkles at midnight and the sun at noon carry it.
    func test12HourNumeralsAreBareHours() {
        XCTAssertEqual(hours.map { bodyClockHourLabel($0, uses24Hour: false) },
                       ["12", "2", "6", "10", "12", "2", "6", "10"])
    }

    private let clock = [0.0, 22.0, 6.0, 23.5, 7.25, 12.0, 23.999, 21.76]

    func test24HourTimes() {
        XCTAssertEqual(clock.map { bodyClockTimeLabel($0, uses24Hour: true, amSymbol: "AM", pmSymbol: "PM") },
                       ["00:00", "22:00", "06:00", "23:30", "07:15", "12:00", "00:00", "21:46"])
    }

    func test12HourTimes() {
        XCTAssertEqual(clock.map { bodyClockTimeLabel($0, uses24Hour: false, amSymbol: "AM", pmSymbol: "PM") },
                       ["12:00 AM", "10:00 PM", "6:00 AM", "11:30 PM", "7:15 AM", "12:00 PM", "12:00 AM", "9:46 PM"])
    }
}
