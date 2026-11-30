import XCTest
@testable import StrandAnalytics

/// Byte-identity pin for the coach's "current time" line. `expected` is the stdout of this Swift source
/// compiled standalone; the Android twin `com.noop.analytics.CoachClockTest` runs the same cases and pins
/// the same text.
final class CoachClockTests: XCTestCase {

    func testTranscriptMatchesPinnedOracle() {
        XCTAssertEqual(Self.transcript(), Self.expected)
    }

    func testInstantBeforeEpochLandsOnThePreviousDay() {
        XCTAssertTrue(CoachClock.nowLine(epochSeconds: -1, zoneId: "UTC", offsetSeconds: 0)
            .hasPrefix("Current time: Wednesday, 31 December 1969, 23:59"))
    }

    static func transcript() -> String {
        var out: [String] = []
        let cases: [(Int, String, Int)] = [
            (1796066640, "America/Chicago", -21600),   // 2026-11-30 13:24 CST
            (0, "UTC", 0),
            (-1, "UTC", 0),
            (951782400, "Asia/Kolkata", 19800),        // 2000-02-29 leap day
            (1709164800, "Europe/Lisbon", 0),          // 2024-02-29
            (4102444799, "Pacific/Kiritimati", 50400), // crosses into 2100-01-01
            (-86400 * 365, "America/St_Johns", -12600),
            (1700000000, "", 3600),
            (253402300799, "UTC", 0),                  // 9999-12-31 23:59:59
        ]
        for (e, z, o) in cases { out.append(CoachClock.nowLine(epochSeconds: e, zoneId: z, offsetSeconds: o)) }
        for o in [0, 19800, -12600, 50400, -3600, 345] { out.append(CoachClock.utcOffset(o)) }
        for d in [-719468, -1, 0, 59, 10957, 20787, 2932896] {
            let c = CoachClock.civil(fromDays: d); out.append("\(d)=\(c.year)-\(c.month)-\(c.day)")
        }
        return out.joined(separator: "\n")
    }

    static let expected = """
Current time: Monday, 30 November 2026, 13:24 (America/Chicago, UTC-06:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Thursday, 1 January 1970, 00:00 (UTC, UTC+00:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Wednesday, 31 December 1969, 23:59 (UTC, UTC+00:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Tuesday, 29 February 2000, 05:30 (Asia/Kolkata, UTC+05:30). Use this for today, tonight, last night and how long ago things happened.
Current time: Thursday, 29 February 2024, 00:00 (Europe/Lisbon, UTC+00:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Friday, 1 January 2100, 13:59 (Pacific/Kiritimati, UTC+14:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Tuesday, 31 December 1968, 20:30 (America/St_Johns, UTC-03:30). Use this for today, tonight, last night and how long ago things happened.
Current time: Tuesday, 14 November 2023, 23:13 (UTC+01:00). Use this for today, tonight, last night and how long ago things happened.
Current time: Friday, 31 December 9999, 23:59 (UTC, UTC+00:00). Use this for today, tonight, last night and how long ago things happened.
UTC+00:00
UTC+05:30
UTC-03:30
UTC+14:00
UTC-01:00
UTC+00:05
-719468=0-3-1
-1=1969-12-31
0=1970-1-1
59=1970-3-1
10957=2000-1-1
20787=2026-11-30
2932896=9999-12-31
"""
}
