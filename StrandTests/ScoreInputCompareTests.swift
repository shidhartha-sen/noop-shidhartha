import XCTest
@testable import Strand

/// Twin of the Android `ScoreInputCompareTest`: today against the mean of the 30 days before it.
final class ScoreInputCompareTests: XCTestCase {
    func testDayMinusCrossesMonthAndYear() {
        XCTAssertEqual(ScoreInputCompare.day("2026-01-01", minus: 1), "2025-12-31")
        XCTAssertEqual(ScoreInputCompare.day("2026-03-30", minus: 30), "2026-02-28")
        XCTAssertNil(ScoreInputCompare.day("not-a-day", minus: 1))
    }

    func testPriorMeanUsesOnlyTheThirtyDaysBefore() {
        let byDay: [String: Double] = [
            "2026-03-31": 999, // today: excluded
            "2026-03-30": 10,
            "2026-03-01": 20,  // 30 days before: included
            "2026-02-28": 999, // 31 days before: excluded
        ]
        XCTAssertEqual(ScoreInputCompare.priorMean(byDay, day: "2026-03-31")!, 15, accuracy: 1e-9)
        XCTAssertNil(ScoreInputCompare.priorMean([:], day: "2026-03-31"))
    }

    func testDirectionHasAOnePercentDeadBand() {
        XCTAssertEqual(ScoreInputCompare.direction(today: 102, mean: 100), 1)
        XCTAssertEqual(ScoreInputCompare.direction(today: 98, mean: 100), -1)
        XCTAssertEqual(ScoreInputCompare.direction(today: 100.5, mean: 100), 0)
        XCTAssertEqual(ScoreInputCompare.direction(today: nil, mean: 100), 0)
        XCTAssertEqual(ScoreInputCompare.direction(today: 5, mean: nil), 0)
    }

    func testStrengthSportsMatchCaseInsensitively() {
        XCTAssertTrue(StrengthSports.isStrength("Weightlifting"))
        XCTAssertTrue(StrengthSports.isStrength(" Traditional Strength Training "))
        XCTAssertFalse(StrengthSports.isStrength("Running"))
    }
}
