import XCTest
import SwiftUI
@testable import Strand

/// Settings renders its text two Dynamic Type steps above the wearer's own size. These pin that the
/// step is exactly two, and that the largest sizes clamp instead of running past the end.
final class SettingsTextScaleTests: XCTestCase {
    func testDefaultSizeStepsUpTwo() {
        XCTAssertEqual(SettingsTextScale.stepUp(from: .large), .xxLarge)
    }

    func testSmallestSizeStepsUpTwo() {
        XCTAssertEqual(SettingsTextScale.stepUp(from: .xSmall), .medium)
    }

    func testNearLargestSizeClamps() {
        XCTAssertEqual(SettingsTextScale.stepUp(from: .accessibility4), .accessibility5)
    }

    func testLargestSizeStaysPut() {
        XCTAssertEqual(SettingsTextScale.stepUp(from: .accessibility5), .accessibility5)
    }
}
