import XCTest
@testable import StrandAnalytics

/// Twin of Kotlin `HRZoneSplitTest`: the same probe, the same expected buckets and split.
final class HRZoneSplitTests: XCTestCase {
    /// bpm values straddling every Edwards threshold from both sides (the EffortScoreFunnelTests probe).
    private static let zoneProbe: [Int] = [60, 60, 60, 119, 120, 131, 132, 143, 144, 155, 156, 167, 168]

    /// The probe twice over, one minute apart: 26 readings spanning 25 minutes, past the sparse-stream gate.
    private func dayOfProbe() -> [HRSample] {
        (Self.zoneProbe + Self.zoneProbe).enumerated().map {
            HRSample(ts: 1_700_000_000 + $0.offset * 60, bpm: $0.element)
        }
    }

    func testDayZoneMinutesBucketAScorableDay() {
        XCTAssertEqual(StrainScorer.dayZoneMinutes(dayOfProbe(), maxHR: 180, restingHR: 60),
                       [8.0, 4.0, 4.0, 4.0, 4.0, 2.0])
    }

    func testDayZoneMinutesRefuseWhatTheStrainScoreRefuses() {
        let thin = Array(dayOfProbe().prefix(10))
        XCTAssertNil(StrainScorer.dayZoneMinutes(thin, maxHR: 180, restingHR: 60))
        XCTAssertNil(StrainScorer.strain(thin, maxHR: 180, restingHR: 60))
        XCTAssertNil(StrainScorer.dayZoneMinutes(dayOfProbe(), maxHR: 60, restingHR: 60))
    }

    func testSplitFoldsZonesOneToThreeAndFourToFive() {
        let pair = HRZoneSplit.split([8.0, 4.0, 4.0, 4.0, 4.0, 2.0])
        XCTAssertEqual(pair?.low, 12.0)
        XCTAssertEqual(pair?.high, 6.0)
        XCTAssertNil(HRZoneSplit.split(nil))
        XCTAssertNil(HRZoneSplit.split([1.0, 2.0]))
    }
}
