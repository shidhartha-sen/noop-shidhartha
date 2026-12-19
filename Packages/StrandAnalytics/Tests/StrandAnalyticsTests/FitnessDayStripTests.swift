import XCTest
@testable import StrandAnalytics

/// The Swift half of the `FitnessDayStrip` parity pair. The Kotlin `FitnessDayStripTest` pins this
/// file's standalone stdout; these pin the same values from this side, so a Swift drift fails here too.
final class FitnessDayStripTests: XCTestCase {
    func testStripIsCentredOnTheSelectedDay() throws {
        let days = try XCTUnwrap(FitnessDayStrip.days(centeredOn: "2026-12-21", today: "2026-12-21",
                                                      activeDays: ["2026-12-19"]))
        XCTAssertEqual(days.map(\.key), ["2026-12-18", "2026-12-19", "2026-12-20", "2026-12-21",
                                         "2026-12-22", "2026-12-23", "2026-12-24"])
        XCTAssertEqual(days.map(\.weekday), [5, 6, 0, 1, 2, 3, 4])
        XCTAssertEqual(days.map(\.isActive), [false, true, false, false, false, false, false])
        XCTAssertEqual(days.map(\.isSelected), [false, false, false, true, false, false, false])
        XCTAssertEqual(days.map(\.isFuture), [false, false, false, false, true, true, true])
    }

    func testLeapDaysAndCenturyRules() throws {
        let days = try XCTUnwrap(FitnessDayStrip.days(centeredOn: "2100-02-28", today: "2100-03-01",
                                                      activeDays: []))
        XCTAssertEqual(days[4].key, "2100-03-01", "2100 is not a leap year")
        XCTAssertEqual(FitnessDayStrip.shift("2024-02-29", by: 1), "2024-03-01")
        XCTAssertEqual(FitnessDayStrip.shift("2024-03-01", by: -1), "2024-02-29")
        XCTAssertEqual(FitnessDayStrip.shift("1970-01-01", by: -1), "1969-12-31")
        XCTAssertEqual(FitnessDayStrip.shift("2026-12-21", by: -400), "2025-11-16")
        XCTAssertEqual(FitnessDayStrip.shift("2026-12-21", by: 3650), "2036-12-18")
        XCTAssertEqual(FitnessDayStrip.distance(from: "2025-12-21", to: "2026-12-21"), 365)
    }

    func testMalformedKeysAreRejected() {
        for bad in ["2023-02-29", "2026-13-01", "2026-1-01", "20261201", "", "2026-12-32", "abcd-ef-gh", "2026-00-10"] {
            XCTAssertNil(FitnessDayStrip.shift(bad, by: 0), bad)
        }
    }

    func testSummaryAddsOnlyWhatIsThere() {
        let acts = [FitnessDayStrip.Activity(dayKey: "2026-12-21", durationS: 1800, strain: 8.5, energyKcal: 250),
                    FitnessDayStrip.Activity(dayKey: "2026-12-21", durationS: -60, strain: 12.25, energyKcal: nil),
                    FitnessDayStrip.Activity(dayKey: "2026-12-21", durationS: 600, strain: nil, energyKcal: 80.5),
                    FitnessDayStrip.Activity(dayKey: "2026-12-20", durationS: 999, strain: 20, energyKcal: 999)]
        let s = FitnessDayStrip.summarize(acts, on: "2026-12-21")
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s.totalDurationS, 2400)
        XCTAssertEqual(s.totalEnergyKcal, 330.5)
        XCTAssertEqual(s.peakStrain, 12.25)
        let empty = FitnessDayStrip.summarize(acts, on: "2026-12-19")
        XCTAssertTrue(empty.isEmpty)
        XCTAssertNil(empty.totalEnergyKcal)
        XCTAssertNil(empty.peakStrain)
    }
}
