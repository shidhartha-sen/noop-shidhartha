import XCTest
import SwiftUI
@testable import Strand

/// Settings renders its text one Dynamic Type step above the wearer's own size. These pin that the
/// step is exactly one, and that the largest size does not wrap or run past the end.
final class SettingsTextScaleTests: XCTestCase {
    func testDefaultSizeStepsUpOne() {
        XCTAssertEqual(SettingsTextScale.oneStepUp(from: .large), .xLarge)
    }

    func testSmallestSizeStepsUpOne() {
        XCTAssertEqual(SettingsTextScale.oneStepUp(from: .xSmall), .small)
    }

    func testLargestSizeStaysPut() {
        XCTAssertEqual(SettingsTextScale.oneStepUp(from: .accessibility5), .accessibility5)
    }
}
