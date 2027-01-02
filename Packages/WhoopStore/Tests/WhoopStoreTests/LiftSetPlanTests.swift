import XCTest
@testable import WhoopStore

/// The stored text a template's per-set plan is kept in. Same literals as Kotlin `LiftSetPlanTest`.
final class LiftSetPlanTests: XCTestCase {
    private let sets = [LiftSetTarget(weightKg: 20, reps: 10, restSec: 60, isWarmup: true),
                        LiftSetTarget(weightKg: 102.05828, reps: 8, restSec: 300),
                        LiftSetTarget(reps: 12),
                        LiftSetTarget()]
    private let text = "20000:10:60:1|102058:8:300:0|:12::0|:::0"

    func testEncodesTheSharedText() {
        XCTAssertEqual(LiftSetPlan.encode(sets), text)
        XCTAssertNil(LiftSetPlan.encode([]))
    }

    func testDecodesTheSharedText() {
        var rounded = sets
        rounded[1].weightKg = 102.058
        XCTAssertEqual(LiftSetPlan.decode(text), rounded)
        XCTAssertEqual(LiftSetPlan.decode(nil), [])
        XCTAssertEqual(LiftSetPlan.decode(""), [])
    }

    /// A damaged entry is an empty one, and the sets after it keep their places.
    func testDamagedEntriesKeepTheirPlace() {
        XCTAssertEqual(LiftSetPlan.decode("x:-3:99999999999|:5|40000"),
                       [LiftSetTarget(), LiftSetTarget(reps: 5), LiftSetTarget(weightKg: 40)])
    }

    /// A line saved before per-set plans reads back with none, and a new one round-trips.
    func testProgramLineRoundTrip() async throws {
        let store = try await WhoopStore.inMemory()
        func line(_ id: String, _ ord: Int, _ plan: [LiftSetTarget], _ linked: Bool) -> LiftProgramItemRow {
            LiftProgramItemRow(id: id, deviceId: "d", programId: "p", ord: ord, exercise: "Squat", targetSets: 3,
                               targetRepsLow: 8, targetRepsHigh: nil, targetRpe: nil, targetWeightKg: 60,
                               restSec: 120, note: nil, setPlan: plan, linkedToNext: linked)
        }
        let rows = [line("a", 0, [LiftSetTarget(weightKg: 40, reps: 8, restSec: 300)], true), line("b", 1, [], false)]
        _ = try await store.replaceLiftProgramItems(programId: "p", items: rows)
        let back = try await store.liftProgramItems(programId: "p")
        XCTAssertEqual(back, rows)
    }
}
