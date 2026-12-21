import XCTest
import SwiftUI
@testable import StrandDesign

/// Pins the surface baseline in docs/DESIGN_RULES.md (rules 9-12): the page canvas, the one resting card
/// fill, the inset fill for controls inside a card, the hairline, and the card radius and padding. Twin of
/// android SurfaceTokensTest.kt, which pins the same values for both themes.
final class SurfaceTokensTests: XCTestCase {

    private func assertSame(_ a: Color, _ b: Color, file: StaticString = #filePath, line: UInt = #line) {
        let x = a.rgbaComponents, y = b.rgbaComponents
        XCTAssertEqual(x.r, y.r, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(x.g, y.g, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(x.b, y.b, accuracy: 0.01, file: file, line: line)
    }

    func testReadingHierarchy() {
        XCTAssertEqual(NoopMetrics.rowMinHeight, 64)
        XCTAssertEqual(NoopMetrics.rowPadding, 12)
        XCTAssertEqual(NoopMetrics.settingsRowMinHeight, NoopMetrics.rowMinHeight)
        XCTAssertEqual(NoopMetrics.gap, 12)
        XCTAssertEqual(NoopMetrics.statPadding, 14)
        XCTAssertEqual(NoopMetrics.labelGap, 4)
        XCTAssertEqual(NoopMetrics.unitGap, 4)
        XCTAssertEqual(StrandFont.overlineTracking, 0.45)
    }

    func testSurfaceColours() {
        assertSame(StrandPalette.surfaceBase, Color(light: "#F3F4F6", dark: "#1F2023"))
        assertSame(StrandPalette.cardFlat, Color(light: "#FFFFFF", dark: "#33353C"))
        assertSame(StrandPalette.surfaceInset, Color(light: "#E8E9ED", dark: "#2E3037"))
        assertSame(StrandPalette.hairline, Color(light: "#D8DAE0", dark: "#373A44"))
    }

    func testCardGeometry() {
        XCTAssertEqual(NoopMetrics.cardRadius, 28)
        XCTAssertEqual(NoopMetrics.cardPadding, 16)
    }
}
