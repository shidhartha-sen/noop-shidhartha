import XCTest
import SwiftUI
@testable import StrandDesign

/// Pins the 2026-11-28 UI refresh: the teal/mint green is retired from the default (Titanium) palette.
/// Charge, the recovery ramp and the mint accent world take the Effort blue; the range-pill check takes
/// a true green. Twin of android PaletteBlueChargeTest.kt.
final class PaletteBlueChargeTests: XCTestCase {

    private func assertSame(_ a: Color, _ b: Color, file: StaticString = #filePath, line: UInt = #line) {
        let x = a.rgbaComponents, y = b.rgbaComponents
        XCTAssertEqual(x.r, y.r, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(x.g, y.g, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(x.b, y.b, accuracy: 0.01, file: file, line: line)
    }

    override func setUp() { StrandPalette.chartStyle = .titanium }

    func testChargeIsEffortBlue() {
        assertSame(StrandPalette.chargeColor, StrandPalette.effortColor)
        assertSame(StrandPalette.chargeDeep, StrandPalette.effortDeep)
        assertSame(StrandPalette.chargeBright, StrandPalette.effortBright)
        assertSame(StrandPalette.chargeGlow, StrandPalette.effortGlow)
    }

    func testRecoveryRampIsBlue() {
        assertSame(StrandPalette.recovery000, StrandPalette.chargeDeep)
        assertSame(StrandPalette.recovery055, StrandPalette.chargeColor)
        assertSame(StrandPalette.recovery100, StrandPalette.chargeBright)
    }

    func testStatusPositiveIsTrueGreen() {
        assertSame(StrandPalette.statusPositive, Color(light: "#248A3D", dark: "#30D158"))
    }

    /// The accent is the brand-blue ramp step that carries text at >= 4.5:1 on its mode's cards (twin of
    /// Kotlin `mintAccentWorldIsBrandBlue`).
    func testMintAccentWorldIsBrandBlue() {
        assertSame(NoopVisualStyle.mint, Color(light: "#166EBC", dark: "#4897E7"))
        assertSame(NoopVisualStyle.mintMuted, Color(light: "#E6EFFA", dark: "#1A2D42"))
    }

    func testCardIsLitGlass() {
        assertSame(StrandPalette.cardFlat, Color(light: "#FFFFFF", dark: "#33353C"))
        assertSame(NoopVisualStyle.cardTop, Color(light: "#FFFFFF", dark: "#373940"))
        assertSame(NoopVisualStyle.cardBottom, Color(light: "#FFFFFF", dark: "#303238"))
        assertSame(NoopVisualStyle.inset, Color(light: "#E8E9ED", dark: "#2E3037"))
        assertSame(NoopVisualStyle.cardEdge, Color(light: "#0000000F", dark: "#FFFFFF14"))
        assertSame(NoopVisualStyle.pillFill, Color(light: "#0000000F", dark: "#FFFFFF1A"))
    }

    func testDarkCanvasIsCharcoal() {
        assertSame(NoopVisualStyle.canvas, Color(light: "#F3F4F6", dark: "#1F2023"))
        assertSame(StrandPalette.surfaceBase, NoopVisualStyle.canvas)
    }

    /// Classic keeps its red-to-green readiness RAMP, but Recovery's identity colour (tile icon, bar,
    /// chart line) is the same blue as the default palette.
    func testClassicChargeIdentityIsBlue() {
        StrandPalette.chartStyle = .classic
        defer { StrandPalette.chartStyle = .titanium }
        assertSame(StrandPalette.chargeColor, Color(light: "#2A78C8", dark: "#4090E0"))
        assertSame(StrandPalette.chargeDeep, Color(light: "#1E5B96", dark: "#2A6FB0"))
        assertSame(StrandPalette.chargeBright, Color(light: "#5AA0E0", dark: "#74B6F0"))
    }
}
