import XCTest
import WhoopStore
@testable import Strand

/// Kotlin twin: `LiftTemplateDraftTest`.
final class LiftTemplateDraftTests: XCTestCase {
    private func row(_ id: String, _ ord: Int, sets: Int, low: Int? = nil, high: Int? = nil, rpe: Double? = nil,
                     rest: Int? = nil, note: String? = nil, linked: Bool = false) -> LiftProgramItemRow {
        LiftProgramItemRow(id: id, deviceId: "d", programId: "p", ord: ord, exercise: id.uppercased(), targetSets: sets,
                           targetRepsLow: low, targetRepsHigh: high, targetRpe: rpe, targetWeightKg: nil, restSec: rest,
                           note: note, linkedToNext: linked)
    }
    private var stored: [LiftProgramItemRow] {
        [row("a", 0, sets: 2, low: 8, high: 12, rpe: 8, rest: 90, note: "slow", linked: true),
         row("b", 1, sets: 1, rest: 0), row("c", 2, sets: 1, linked: true)]
    }
    private var lines: [LiftDraftLine] { LiftTemplateDraft.lines(stored) }

    func testOpeningAndSavingKeepsWhatTheEditorDoesNotShow() {
        XCTAssertEqual(lines.map(\.linkedToNext), [true, false, false])
        XCTAssertEqual(lines.map(\.restTimer), [true, false, true])
        let rows = LiftTemplateDraft.items(lines, stored: stored, programId: "p", deviceId: "d")
        XCTAssertEqual(rows[0].note, "slow")
        XCTAssertEqual(rows[0].targetRpe, 8)
        XCTAssertEqual(LiftTemplateDraft.lines(rows), lines)
        XCTAssertEqual(rows.map(\.ord), [0, 1, 2])
    }

    func testSetsAreAddedLikeTheLastAndOneAlwaysStays() {
        let line = LiftDraftLine(id: "x", exercise: "X", sets: [LiftSetTarget(weightKg: 20, reps: 10, restSec: 60, isWarmup: true)])
        XCTAssertEqual(line.removingSet(0), line)
        XCTAssertEqual(line.addingSet().sets[1], LiftSetTarget(weightKg: 20, reps: 10, restSec: 60))
        XCTAssertEqual(line.addingSet().removingSet(1), line)
        XCTAssertEqual((0..<99).reduce(line) { full, _ in full.addingSet() }.sets.count, LiftSessionEngine.maxSetsPerExercise)
        XCTAssertEqual(LiftDraftLine(id: "y", exercise: "Y").rest(0), LiftPlanItem.defaultRestSec)
    }

    func testTheTimerDecidesWhetherRestsAreStored() {
        var line = LiftDraftLine(id: "x", exercise: "X", sets: [LiftSetTarget(weightKg: 20, reps: 10, restSec: 60)])
        XCTAssertEqual(LiftTemplateDraft.items([line], stored: [], programId: "p", deviceId: "d")[0].targets[0].restSec, 60)
        line.restTimer = false
        let off = LiftTemplateDraft.items([line], stored: [], programId: "p", deviceId: "d")[0]
        XCTAssertEqual(off.restSec, 0)
        let reopened = LiftTemplateDraft.lines([off])[0]
        XCTAssertFalse(reopened.restTimer)
        XCTAssertEqual(reopened.rest(0), LiftPlanItem.defaultRestSec, "back on starts from the usual rest")
    }

    func testMovingAndRemovingCarryTheLinks() {
        XCTAssertEqual(LiftTemplateDraft.moving(lines, from: 2, to: 0).map(\.exercise), ["C", "A", "B"])
        XCTAssertEqual(LiftTemplateDraft.removing(lines, at: 0).map(\.exercise), ["B", "C"])
        XCTAssertFalse(LiftTemplateDraft.removing(lines, at: 1).contains { $0.linkedToNext && $0.exercise == "C" })
        XCTAssertEqual(LiftTemplateDraft.moving(lines, from: 0, to: 9), lines)
    }
}
