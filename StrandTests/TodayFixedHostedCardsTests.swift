import XCTest
@testable import Strand

/// Home always shows the stress monitor under the metric tiles. These pin that it is the fixed card and
/// that the Customise editor no longer offers it, so it can never be drawn twice.
final class TodayFixedHostedCardsTests: XCTestCase {
    func testStressMonitorIsFixedOnHome() {
        XCTAssertEqual(HostedCard.todayFixed, [.stressToday])
    }

    func testCustomizeListLeavesOutFixedCards() {
        XCTAssertFalse(HostedCard.customizable.contains(.stressToday))
        XCTAssertEqual(HostedCard.customizable.count, HostedCard.canonicalOrder.count - HostedCard.todayFixed.count)
    }
}
