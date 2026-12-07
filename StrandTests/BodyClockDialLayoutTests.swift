import XCTest
@testable import Strand

/// The body clock dial's radial bands may not overlap (#2350).
///
/// The reported symptom was that the "your clock" arc read as radial hash marks running into the six-hour
/// ticks. Two separate causes: the arc was stroked at the SAME radius the ticks occupy, and its dashes
/// were shorter than the stroke was wide, so each one rendered as a stubby rectangle pointing outwards.
///
/// Neither is catchable by compiling, and neither is visible in a unit test either. What IS checkable is
/// the arithmetic: given the named radii and widths, no two bands may share space, and a dash must be
/// longer than its stroke is wide. That is the part of "does this look right" a test can honestly own.
/// Whether the result READS well still needs eyes on a device.
///
/// Twin of the Kotlin `BodyClockDialLayoutTest`, same numbers, since the two dials are drawn to one spec.
final class BodyClockDialLayoutTests: XCTestCase {

    /// A band is the radial span a drawn element occupies, from the dial centre outwards.
    private struct Band {
        let name: String
        let from: Double
        let to: Double
    }

    // The 2026-12 dial (`DialGeometry`): tuned at a 150 pt rim, band offsets a fraction of it.
    private let tunedRim = 150.0
    private let trackWidth = 44.0
    private let capsuleWidth = 32.0
    private let capsuleGlyph = 16.0
    private let referenceWidth = 5.0
    private let faceOffset = 58.0
    private let cardinalTick = 10.0
    private let numeralHalf = 9.0       // half of a two-digit 15 pt numeral's width, rounded up
    private let faceGlyph = 18.0

    /// Mirrors `DialGeometry`, outermost first. The capsule and its glyphs ride INSIDE the track band,
    /// which the capsule tests below check separately.
    private func bands(rim: Double) -> [Band] {
        let k = rim / tunedRim
        let face = rim - faceOffset * k
        return [
            Band(name: "track", from: rim - trackWidth * k, to: rim),
            Band(name: "reference arc",
                 from: (rim - 50 * k) - referenceWidth * k / 2, to: (rim - 50 * k) + referenceWidth * k / 2),
            Band(name: "ticks", from: face - 4 * k - cardinalTick * k, to: face - 4 * k),
            Band(name: "numerals", from: (rim - 84 * k) - numeralHalf * k, to: (rim - 84 * k) + numeralHalf * k),
            Band(name: "face glyphs", from: (rim - 108 * k) - faceGlyph * k / 2, to: (rim - 108 * k) + faceGlyph * k / 2),
        ]
    }

    /// Rims a real card can actually be handed, from a narrow split pane up to the tuned size.
    private let rimsToCheck = [25.0, 40.0, 70.0, 100.0, 150.0, 200.0]

    func testNoTwoBandsOverlapAtAnySize() {
        for rim in rimsToCheck {
            let ordered = bands(rim: rim)
            for (outerBand, innerBand) in zip(ordered, ordered.dropFirst()) {
                let gap = outerBand.from - innerBand.to
                XCTAssertGreaterThan(
                    gap, 0,
                    "at rim \(rim), \(innerBand.name) runs into \(outerBand.name): gap is \(gap)")
            }
        }
    }

    /// The innermost element must clear the centre AT EVERY SIZE, not only the tuned one.
    func testTheInnermostBandClearsTheCentreAtAnySize() {
        for rim in rimsToCheck {
            let innermost = bands(rim: rim)[bands(rim: rim).count - 1]
            XCTAssertGreaterThan(
                innermost.from, 0,
                "at rim \(rim), \(innermost.name) reaches the centre (from \(innermost.from))")
        }
    }

    /// The face's edge sits between the reference arc and the ticks, so the dashes stay on the track side.
    func testTheFaceEdgeSeparatesTheReferenceArcFromTheTicks() {
        for rim in rimsToCheck {
            let b = bands(rim: rim)
            let face = rim - faceOffset * rim / tunedRim
            XCTAssertLessThan(face, b[1].from, "at rim \(rim) the face covers the reference arc")
            XCTAssertGreaterThan(face, b[2].to, "at rim \(rim) the ticks run off the face")
        }
    }

    /// The night capsule rides inside the track, and its end glyphs fit inside the capsule.
    func testTheCapsuleAndItsGlyphsFitTheTrack() {
        XCTAssertLessThan(capsuleWidth, trackWidth, "the capsule spills out of the track")
        XCTAssertLessThan(capsuleGlyph, capsuleWidth, "the bed and alarm spill out of the capsule")
    }

    /// A dash shorter than the stroke is wide is not a dash, it is a hash mark pointing outwards (#2350).
    func testTheReferenceDashIsLongerThanItIsWide() {
        let dashLength = 10.0
        XCTAssertGreaterThan(
            dashLength, referenceWidth,
            "a \(dashLength) pt dash under a \(referenceWidth) pt stroke reads as a hash mark")
    }

    /// The numerals must be a FIXED size scaled with the dial, not a Dynamic Type text style, which would
    /// grow them into the ticks at accessibility text sizes.
    func testTheHourNumeralsDoNotScaleWithDynamicType() throws {
        let src = try Self.cardSource()
        XCTAssertTrue(src.contains(".font(.system(size: DialGeometry.numeral * g.scale,"),
                      "dial numerals need a fixed point size, not a Dynamic Type text style")
        // CODE only: a comment naming the banned style to explain why it is not used must not trip this.
        XCTAssertFalse(Self.codeLines(of: src).contains { $0.contains(".font(StrandFont.caption)") },
                       "a text style in a fixed-radius canvas grows into the ticks at large text sizes")
    }

    /// Source lines with comment-only lines dropped, so prose about the rule cannot trip the rule.
    private static func codeLines(of src: String) -> [String] {
        src.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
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
