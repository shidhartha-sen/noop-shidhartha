import XCTest
import StrandAnalytics
import StrandDesign
@testable import Strand

/// The Health vital tile's range pill re-presents the reading's own banding (2026-11-28 reference card).
/// Twin of android VitalTilePresentationTest.kt.
final class VitalTilePresentationTests: XCTestCase {
    private func reading(_ key: String, _ band: VitalBands.Band) -> BodyVitalReading {
        BodyVitalReading(key: key, label: key, unit: "", value: band == .noData ? nil : 1, format: { "\($0)" },
                         banding: VitalBands.Result(band: band, basis: .personal, nights: 20),
                         metricColor: .white, day: nil, source: nil, missingCaption: "")
    }
    func testInRangeIsWithin() { XCTAssertEqual(reading("hrv", .inRange).pillStatus, .within) }
    func testOutOfRangeIsElevated() { XCTAssertEqual(reading("rhr", .outOfRange).pillStatus, .elevated) }
    func testNoDataHasNoPill() { XCTAssertNil(reading("hrv", .noData).pillStatus) }
    func testRawSpo2NeverClaimsARange() { XCTAssertNil(reading("spo2raw", .inRange).pillStatus) }
    func testCaveatedInRangeIsAWarning() {
        var r = reading("hrv", .inRange)
        r.caveat = "unverified"
        XCTAssertEqual(r.pillStatus, .elevated)
    }
}
