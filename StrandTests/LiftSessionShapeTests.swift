import XCTest
@testable import Strand
import WhoopStore

/// Supersets, a plan for each set, pausing, and changing the order of a running session.
/// Same cases as Kotlin `LiftSessionShapeTest`.
@MainActor
final class LiftSessionShapeTests: XCTestCase {
    private func slot(_ e: Int, _ s: Int) -> LiftSlot { LiftSlot(exerciseIndex: e, setIndex: s) }

    private func line(_ name: String, sets: Int = 2, rest: Int = 60, linked: Bool = false,
                      plan: [LiftSetTarget] = []) -> LiftPlanItem {
        LiftPlanItem(exercise: name, targetSets: sets, restSec: rest, programItemId: name,
                     setPlan: plan, linkedToNext: linked)
    }

    private func engine(_ plan: [LiftPlanItem]) -> LiftSessionEngine { LiftSessionEngine(plan: plan, startTs: 1000) }

    // MARK: Supersets

    func testASupersetGoesRoundItsLinesAndRestsOncePerRound() {
        var e = engine([line("A", linked: true), line("B"), line("C", sets: 1)])
        var order: [LiftSlot] = [], rests: [Int] = []
        e.advance(now: 1000)
        for t in 1...5 {
            order.append(e.currentSlot!)
            e.advance(now: 1000 + t * 100)
            rests.append(e.restRemaining(now: 1000 + t * 100)!)
            e.advance(now: 1000 + t * 100 + 10)
        }
        XCTAssertEqual(order, [slot(0, 1), slot(1, 1), slot(0, 2), slot(1, 2), slot(2, 1)])
        XCTAssertEqual(rests, [0, 60, 0, 60, 60])
    }

    func testALineWithSetsLeftWhenItsPartnerIsDoneRestsAsPlanned() {
        var e = engine([line("A", sets: 2, linked: true), line("B", sets: 1)])
        for t in 0..<5 { e.advance(now: 1000 + t) }
        XCTAssertEqual(e.stage, .working(slot(0, 2)))
        e.advance(now: 1100)
        XCTAssertEqual(e.restRemaining(now: 1100), 60)
    }

    // MARK: A plan for each set

    func testEachSetShowsItsOwnPlanAndRestsItsOwnRest() {
        var e = engine([line("A", sets: 3, plan: [LiftSetTarget(weightKg: 40, reps: 8, restSec: 300),
                                                  LiftSetTarget(weightKg: 45, reps: 8, restSec: 180),
                                                  LiftSetTarget(weightKg: 45, reps: 6)])])
        func shown(_ set: Int) -> LiftSetCarry { e.values(of: slot(0, set), lastSession: [1: .init(weightKg: 99, reps: 99)]) }
        XCTAssertEqual((1...3).map(shown), [.init(weightKg: 40, reps: 8), .init(weightKg: 45, reps: 8),
                                            .init(weightKg: 45, reps: 6)])
        e.advance(now: 1000); e.advance(now: 1010)
        XCTAssertEqual(e.restRemaining(now: 1010), 300)
        // Set 1 heavier than planned leaves set 2 as written: the template planned another weight for it.
        e.updateSet(slot(0, 1), weightKg: 50, reps: 8, rpe: nil, isWarmup: false)
        XCTAssertEqual(shown(2).weightKg, 45)
        // Sets 2 and 3 are planned alike, so correcting 2 corrects 3.
        e.advance(now: 1100); e.advance(now: 1110)
        e.updateSet(slot(0, 2), weightKg: 47.5, reps: nil, rpe: nil, isWarmup: false)
        XCTAssertEqual(shown(3), .init(weightKg: 47.5, reps: 6))
        e.advance(now: 1200); e.advance(now: 1210)
        XCTAssertEqual(e.restRemaining(now: 1210), 60, "a set with no rest of its own takes the line's")
    }

    func testAnAddedSetIsPlannedLikeTheOneBeforeItAndRemovingItTakesItsPlan() {
        var e = engine([line("A", sets: 1, plan: [LiftSetTarget(weightKg: 40, reps: 8, restSec: 90, isWarmup: true)])])
        e.addSet(toExercise: 0)
        XCTAssertEqual(e.plan[0].setPlan[1], LiftSetTarget(weightKg: 40, reps: 8, restSec: 90))
        e.removeSet(fromExercise: 0)
        XCTAssertEqual(e.plan[0].setPlan.count, 1)
    }

    func testChangingARestMovesTheOneRunning() {
        var e = engine([line("A")])
        e.advance(now: 1000); e.advance(now: 1010)
        e.setRest(200, after: slot(0, 1))
        XCTAssertEqual(e.restRemaining(now: 1020), 190)
        XCTAssertEqual(e.plan[0].plannedRest(set: 2), 60)
        e.setRestTimer(false, forExercise: 0)
        XCTAssertEqual(e.restRemaining(now: 1020), 0)
        XCTAssertEqual(e.plan[0].plannedRest(set: 1), 0)
        e.undo(); e.undo()
        XCTAssertEqual(e.restRemaining(now: 1020), 50)
    }

    // MARK: Pausing

    func testAPauseStopsEveryClockAndCountsInNone() {
        var e = engine([line("A")])
        e.advance(now: 1010); e.advance(now: 1040)                  // set 1: 30 s; resting until 1100
        e.pause(now: 1050)
        XCTAssertEqual(e.elapsed(now: 1300), 50)
        XCTAssertEqual(e.restRemaining(now: 1300), 50)
        XCTAssertEqual(e.stageElapsed(now: 1300), 10)
        e.advance(now: 1300); e.start(slot(0, 2), now: 1300)
        XCTAssertEqual(e.currentSlot, slot(0, 1), "a paused session takes no step")
        e.resume(now: 1350)
        XCTAssertEqual(e.restRemaining(now: 1350), 50)
        XCTAssertEqual(e.elapsed(now: 1360), 60)
        e.advance(now: 1370)
        XCTAssertEqual(e.recordedSet(for: slot(0, 1))?.restSec, 30)
        e.undo()
        XCTAssertEqual(e.restRemaining(now: 1370), 30, "an undone step does not bring the pause back into the rest")
    }

    func testFinishingWhilePausedClosesTheRestWithoutThePause() {
        var e = engine([line("A")])
        e.advance(now: 1000); e.advance(now: 1010)
        e.pause(now: 1030)
        e.finish(now: 2000)
        XCTAssertEqual(e.recordedSet(for: slot(0, 1))?.restSec, 20)
        XCTAssertFalse(e.isPaused)
        XCTAssertEqual(e.elapsed(now: 2000), 30)
    }

    // MARK: Order

    func testMovingALineTakesItsSetsAndTheStageWithIt() {
        var e = engine([line("A"), line("B"), line("C")])
        e.start(slot(1, 1), now: 1000); e.advance(now: 1010)
        XCTAssertEqual(e.moveExercise(from: 1, to: 0), [1: 0, 0: 1, 2: 2])
        XCTAssertEqual(e.plan.map(\.exercise), ["B", "A", "C"])
        XCTAssertEqual(e.sets.map(\.slot), [slot(0, 1)])
        XCTAssertEqual(e.currentSlot, slot(0, 1))
        XCTAssertFalse(e.canUndo)
        XCTAssertNil(e.moveExercise(from: 1, to: 1))
    }

    func testOnlyAnUntouchedLineCanBeTakenOut() {
        var e = engine([line("A"), line("B")])
        e.advance(now: 1000)
        XCTAssertNil(e.removeExercise(0))
        XCTAssertEqual(e.removeExercise(1), [0: 0])
        XCTAssertNil(e.removeExercise(0), "the only line stays")
    }

    func testLinksWhenLinesMove() {
        let links = [true, true, false, false]                       // A+B+C, D
        XCTAssertEqual(LiftPlanOrder.group(of: 1, links: links), 0...2)
        XCTAssertEqual(LiftPlanOrder.group(of: 3, links: links), 3...3)
        XCTAssertEqual(LiftPlanOrder.links(links, moving: 1, to: 3), [true, false, false, false])
        XCTAssertEqual(LiftPlanOrder.links(links, moving: 3, to: 1), [true, true, true, false])
        XCTAssertEqual(LiftPlanOrder.links(links, moving: 2, to: 3), [true, false, false, false])
        XCTAssertEqual(LiftPlanOrder.links(links, removing: 0), [true, false, false])
    }

    // MARK: What a template keeps

    private func row(_ id: String, _ ord: Int, sets: Int = 2, plan: [LiftSetTarget] = []) -> LiftProgramItemRow {
        LiftProgramItemRow(id: id, deviceId: "d", programId: "p", ord: ord, exercise: id, targetSets: sets,
                           targetRepsLow: 8, targetRepsHigh: nil, targetRpe: nil, targetWeightKg: 40,
                           restSec: 60, note: nil, setPlan: plan)
    }

    func testALinePlannedSetBySetTakesEachDoneSet() {
        let items = [row("A", 0, plan: [LiftSetTarget(weightKg: 40, reps: 8), LiftSetTarget(weightKg: 45, reps: 8)])]
        let done = LiftSessionController.FinishedSet(slot: slot(0, 2), weightKg: 50, reps: 6, rpe: nil, isWarmup: false,
                                                     startTs: 1, endTs: 2, restSec: nil)
        let out = LiftSessionController.programAfterSession([done], plan: [line("A")], program: items,
                                                            keepingChanges: false, programId: "p", deviceId: "d")
        XCTAssertEqual(out[0].setPlan, [LiftSetTarget(weightKg: 40, reps: 8), LiftSetTarget(weightKg: 50, reps: 6)])
        XCTAssertEqual(out[0].targetWeightKg, 50)
    }

    func testUpdatingATemplateKeepsOrderSupersetsAndEachSet() {
        let targets = [[LiftSetTarget(weightKg: 20, reps: 10, restSec: 30, isWarmup: true),
                        LiftSetTarget(weightKg: 60, reps: 5, restSec: 180)],
                       [LiftSetTarget(weightKg: 40, reps: 8, restSec: 60)]]
        let out = LiftSessionController.programAfterSession(
            [], plan: [line("B", linked: true), line("A", sets: 1)], program: [row("A", 0), row("X", 1), row("B", 2)],
            keepingChanges: true, programId: "p", deviceId: "d", targets: targets)
        XCTAssertEqual(out.map(\.id), ["B", "A", "X"])
        XCTAssertEqual(out.map(\.ord), [0, 1, 2])
        XCTAssertEqual(out.map(\.linkedToNext), [true, false, false])
        XCTAssertEqual(out[0].targets, targets[0])
        XCTAssertEqual(out[0].targetWeightKg, 60, "the line keeps the heaviest working set")
        XCTAssertEqual(out[1].targetSets, 1)
    }

    // MARK: The same session on both platforms

    /// Two thousand steps drawn from one generator, and one number for everything they left behind. Kotlin
    /// `theSameStepsLeaveTheSameSessionOnBothPlatforms` takes the same steps and expects the same number.
    func testTheSameStepsLeaveTheSameSessionOnBothPlatforms() {
        var seed = 20270102
        func draw(_ n: Int) -> Int { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return (seed >> 8) % n }
        var hash = 2166136261
        func mix(_ text: String) { for c in text.utf16 { hash = ((hash ^ Int(c)) * 16777619) & 0xffffffff } }
        func fresh() -> LiftSessionEngine {
            engine([line("A", sets: 3, linked: true, plan: [LiftSetTarget(weightKg: 40, reps: 8, restSec: 300),
                                                            LiftSetTarget(weightKg: 45, reps: 8, restSec: 180),
                                                            LiftSetTarget(weightKg: 45, reps: 6)]),
                    line("B", linked: true), line("C", sets: 1, rest: 0),
                    line("D", plan: [LiftSetTarget(weightKg: 20, reps: 10, restSec: 30, isWarmup: true)])])
        }
        var e = fresh()
        var now = 1000
        for _ in 0..<2000 {
            now += draw(40)
            let x = draw(e.plan.count)
            let s = slot(x, 1 + draw(e.plan[x].targetSets))
            switch draw(16) {
            case 0...5: e.advance(now: now)
            case 6: e.start(s, now: now)
            case 7:
                let weight = 20 + Double(draw(80))
                let reps: Int? = draw(3) == 0 ? nil : draw(12)
                e.updateSet(s, weightKg: weight, reps: reps, rpe: nil, isWarmup: false)
            case 8: e.addSet(toExercise: x)
            case 9: e.removeSet(fromExercise: x)
            case 10: e.setRest(draw(300), after: s)
            case 11: e.setLinkedToNext(draw(2) == 0, exercise: x)
            case 12: e.moveExercise(from: x, to: draw(e.plan.count))
            case 13: if e.isPaused { e.resume(now: now) } else { e.pause(now: now) }
            case 14: e.undo()
            default:
                switch draw(12) {
                case 0: e.removeExercise(x)
                case 1: e = fresh(); now = 1000
                default: break
                }
            }
            let at = e.currentSlot, next = e.upcomingSlot
            mix("\(at?.exerciseIndex ?? -1).\(at?.setIndex ?? -1)>\(next?.exerciseIndex ?? -1).\(next?.setIndex ?? -1)")
            mix("|\(e.elapsed(now: now)),\(e.stageElapsed(now: now)),\(e.restRemaining(now: now) ?? -1)|")
            for set in e.sets { mix("\(set.exerciseIndex).\(set.setIndex):\(set.endTs - set.startTs):\(set.restSec ?? -1);") }
            for slot in e.allSlots {
                let v = e.values(of: slot, lastSession: [:])
                mix("\(v.weightKg.map { Int($0) } ?? -1)x\(v.reps ?? -1),")
            }
            mix(e.plan.map { $0.exercise + "\($0.targetSets)" + ($0.linkedToNext ? "+" : "-") + (LiftSetPlan.encode($0.setPlan) ?? "") }.joined())
        }
        XCTAssertEqual(hash, 3172097574)
    }

    // MARK: The crash snapshot

    func testTheSnapshotKeepsThePlanTheLinksAndThePause() {
        var e = engine([line("A", linked: true, plan: [LiftSetTarget(weightKg: 20, reps: 10, restSec: 30, isWarmup: true)]),
                        line("B")])
        e.advance(now: 1000); e.pause(now: 1020); e.resume(now: 1050); e.pause(now: 1060)
        let snapshot = LiftSessionPersistence.snapshot(engine: e, programId: nil, programName: nil,
                                                       pendingValues: [:], pendingWarmups: [])
        let back = LiftSessionPersistence.engine(from: snapshot)
        XCTAssertEqual(back.plan, e.plan)
        XCTAssertEqual(back.pausedAt, 1060)
        XCTAssertEqual(back.pausedSec, 30)
        XCTAssertEqual(back.stage, e.stage)
    }
}

/// The same abilities through the session that the screens and the strap drive.
@MainActor
final class LiftSessionShapeControllerTests: XCTestCase {
    private var logged: [String] = []

    override func tearDown() {
        LiftSessionPersistence.clear()
        super.tearDown()
    }

    private func controller(_ plan: [LiftPlanItem]) -> LiftSessionController {
        let c = LiftSessionController(buzz: { _ in }, setStrapHandler: { _ in }, log: { self.logged.append($0) })
        c.start(plan: plan, programId: "p", programName: "P")
        return c
    }

    func testPlannedWarmupsAreMarkedFromTheStartAndFollowAMove() {
        let c = controller([LiftPlanItem(exercise: "A", targetSets: 2),
                            LiftPlanItem(exercise: "B", targetSets: 1, setPlan: [LiftSetTarget(isWarmup: true)])])
        c.updateSet(LiftSlot(exerciseIndex: 0, setIndex: 2), weightKg: 70, reps: nil, rpe: nil, isWarmup: false)
        XCTAssertTrue(c.isWarmup(LiftSlot(exerciseIndex: 1, setIndex: 1)))
        c.moveExercise(from: 1, to: 0)
        XCTAssertTrue(c.isWarmup(LiftSlot(exerciseIndex: 0, setIndex: 1)))
        XCTAssertEqual(c.enteredValues(for: LiftSlot(exerciseIndex: 1, setIndex: 2)).weightKg, 70)
        c.removeExercise(1)
        XCTAssertTrue(c.pendingValues.isEmpty)
    }

    func testAPausedSessionSaysSoAndIgnoresTheStrap() {
        let c = controller([LiftPlanItem(exercise: "A", targetSets: 2)])
        c.advance()
        c.togglePause()
        XCTAssertEqual(c.presentation(system: .metric)?.status, "Paused")
        XCTAssertNotNil(c.presentation(system: .metric)?.pausedClock)
        c.advance(fromStrap: true)
        XCTAssertEqual(c.engine?.stage, .working(LiftSlot(exerciseIndex: 0, setIndex: 1)))
        XCTAssertEqual(logged.count, 1)
        c.togglePause()
        XCTAssertNil(c.presentation(system: .metric)?.pausedClock)
    }

    func testSetTargetsAreWhatTheSheetShows() {
        let c = controller([LiftPlanItem(exercise: "A", targetSets: 2, restSec: 60, targetRepsLow: 8, targetWeightKg: 40)])
        c.advance(); c.advance()
        c.updateSet(LiftSlot(exerciseIndex: 0, setIndex: 1), weightKg: 42.5, reps: nil, rpe: nil, isWarmup: false)
        c.setRest(90, after: LiftSlot(exerciseIndex: 0, setIndex: 2))
        XCTAssertEqual(c.setTargets, [[LiftSetTarget(weightKg: 42.5, reps: 8, restSec: 60),
                                       LiftSetTarget(weightKg: 42.5, reps: 8, restSec: 90)]])
    }
}
