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

    func testMintAccentWorldIsBlue() {
        assertSame(NoopVisualStyle.mint, StrandPalette.effortColor)
    }

    func testCardIsLitGlass() {
        assertSame(StrandPalette.cardFlat, Color(light: "#FFFFFF", dark: "#33353C"))
        assertSame(NoopVisualStyle.cardTop, Color(light: "#FFFFFF", dark: "#373940"))
        assertSame(NoopVisualStyle.cardBottom, Color(light: "#FFFFFF", dark: "#303238"))
        assertSame(NoopVisualStyle.inset, Color(light: "#E8E9ED", dark: "#2E3037"))
        assertSame(NoopVisualStyle.cardEdge, Color(light: "#0000001A", dark: "#FFFFFF14"))
        assertSame(NoopVisualStyle.pillFill, Color(light: "#0000000F", dark: "#FFFFFF1A"))
    }

    func testDarkCanvasIsCharcoal() {
        assertSame(NoopVisualStyle.canvas, Color(light: "#F3F4F6", dark: "#1F2023"))
        assertSame(StrandPalette.surfaceBase, NoopVisualStyle.canvas)
    }

    func testClassicKeepsItsOwnGreen() {
        StrandPalette.chartStyle = .classic
        defer { StrandPalette.chartStyle = .titanium }
        assertSame(StrandPalette.chargeColor, Color(light: "#2E9E4F", dark: "#46B45A"))
    }
}
