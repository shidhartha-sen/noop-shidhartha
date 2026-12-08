import XCTest
@testable import Strand

/// The body clock dial's radial bands may not overlap (#2350), and the card keeps to its two standing
/// rules: times follow the app's Clock format setting, and the drawing stays flat (no gradient or glow).
///
/// What a test can honestly own here is arithmetic and source shape: given the named offsets in
/// `BodyClockDialCard.DialGeometry`, no two bands may share space at any card width. Whether the result
/// READS well still needs eyes on a device.
///
/// Twin of the Kotlin `BodyClockDialLayoutTest`, same numbers, since the two dials are drawn to one spec.
final class BodyClockDialLayoutTests: XCTestCase {

    private typealias G = BodyClockDialCard.DialGeometry

    /// A band is the radial span a drawn element occupies, from the dial centre outwards.
    private struct Band {
        let name: String
        let from: Double
        let to: Double
    }

    /// Outermost first.
    private func bands(rim: Double) -> [Band] {
        let k = rim / Double(G.tunedRim)
        return [
            Band(name: "numerals", from: rim - Double(G.numeralBand) * k, to: rim),
            Band(name: "ticks", from: rim - Double(G.tickOuterOffset + G.sixHourTick) * k,
                 to: rim - Double(G.tickOuterOffset) * k),
            Band(name: "lane", from: rim - Double(G.laneInnerOffset) * k, to: rim - Double(G.laneOuterOffset) * k),
            Band(name: "centre disc", from: 0, to: rim - Double(G.discOffset) * k),
        ]
    }

    /// Rims a real card can actually be handed, from a narrow split pane up to the tuned size.
    private let rimsToCheck = [40.0, 70.0, 100.0, 120.0, 140.0]

    func testNoTwoBandsOverlapAtAnySize() {
        for rim in rimsToCheck {
            let ordered = bands(rim: rim)
            for (outerBand, innerBand) in zip(ordered, ordered.dropFirst()) {
                let gap = outerBand.from - innerBand.to
                XCTAssertGreaterThan(gap, 0, "at rim \(rim), \(innerBand.name) runs into \(outerBand.name): gap is \(gap)")
            }
        }
    }

    /// The tick ring all but touches the lane: the longest ticks end no more than 2 pt (at the tuned size)
    /// outside it, so the two read as one ring.
    func testTheTickRingAlmostTouchesTheLane() {
        let gap = G.laneOuterOffset - (G.tickOuterOffset + G.sixHourTick)
        XCTAssertGreaterThan(gap, 0)
        XCTAssertLessThanOrEqual(gap, 2)
    }

    /// The centre disc must keep a positive radius at every size, or the readout has nowhere to sit.
    func testTheCentreDiscStaysOpenAtAnySize() {
        for rim in rimsToCheck {
            XCTAssertGreaterThan(bands(rim: rim).last!.to, 0, "at rim \(rim) the centre disc collapses")
        }
    }

    /// The night arc runs down the middle of the lane, so it must be narrower than the lane the window
    /// band fills, or the band would vanish under it.
    func testTheNightArcIsNarrowerThanTheLane() {
        XCTAssertLessThan(G.nightWidth, G.laneInnerOffset - G.laneOuterOffset)
    }

    /// Numerals use a FIXED point size: the radii do not scale with Dynamic Type, so a text style would
    /// grow them into the ticks at accessibility sizes.
    func testTheHourNumeralsDoNotScaleWithDynamicType() throws {
        let code = Self.codeLines(of: try Self.cardSource())
        XCTAssertTrue(code.contains { $0.contains(".font(.system(size: major ? 11 : 10") },
                      "dial numerals need a fixed point size, not a Dynamic Type text style")
        XCTAssertFalse(code.contains { $0.contains(".font(StrandFont.caption)") })
    }

    /// Every time on the card follows the app's Clock format setting, not the device switch alone (#1821).
    func testTimesFollowTheAppClockSetting() throws {
        let code = Self.codeLines(of: try Self.cardSource())
        XCTAssertTrue(code.contains { $0.contains("AppClock.uses24Hour") })
        XCTAssertTrue(code.contains { $0.contains("AppClock.hourMinute(") })
        XCTAssertFalse(code.contains { $0.contains("systemUses24Hour") },
                       "the dial must not read the device clock format directly")
    }

    /// The dial is drawn flat: no gradient fills, no shadow or blur glow.
    func testTheDialIsDrawnFlat() throws {
        let code = Self.codeLines(of: try Self.cardSource())
        for banned in ["Gradient", ".shadow(", ".blur(", "tint:"] {
            XCTAssertFalse(code.contains { $0.contains(banned) }, "\(banned) adds a glow to a flat dial")
        }
    }

    /// Source lines with comment-only lines dropped, so prose about a rule cannot trip the rule.
    private static func codeLines(of src: String) -> [String] {
        src.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter {
                let t = $0.trimmingCharacters(in: .whitespaces)
                return !t.hasPrefix("//")
            }
    }

    private struct SourceNotReachable: Error, CustomStringConvertible {
        let path: String
        var description: String { "BodyClockDialCard.swift not reachable from \(path)" }
    }

    private static func cardSource(file: StaticString = #filePath) throws -> String {
        var dir = URL(fileURLWithPath: "\(file)").deletingLastPathComponent()
        for _ in 0..<4 {
            let candidate = dir.appendingPathComponent("Strand/Screens/BodyClockDialCard.swift")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return try String(contentsOf: candidate, encoding: .utf8)
            }
            dir = dir.deletingLastPathComponent()
        }
        throw SourceNotReachable(path: "\(file)")
    }
}
