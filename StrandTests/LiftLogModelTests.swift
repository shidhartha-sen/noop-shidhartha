import XCTest
import WhoopStore
@testable import Strand

/// A template from the editor through a session to what is filed, with the real database. Kotlin twin:
/// `LiftLogModelTest`.
@MainActor
final class LiftLogModelTests: XCTestCase {
    private var workouts: [WorkoutRow] = []

    override func setUp() async throws { LiftSessionPersistence.clear() }
    override func tearDown() async throws { LiftSessionPersistence.clear() }

    private func makeModel() async throws -> LiftLogModel {
        let store = try await WhoopStore.inMemory()
        workouts = []
        return LiftLogModel(session: LiftSessionController(buzz: { _ in }, setStrapHandler: { _ in }),
                            store: { store }, deviceId: { "d" },
                            saveWorkout: { self.workouts.append($0) },
                            deleteWorkout: { row in self.workouts.removeAll { $0 == row } })
    }

    private let lines = [
        LiftDraftLine(id: "a", exercise: "Leg Press", sets: [LiftSetTarget(weightKg: 40, reps: 8, restSec: 300),
                                                            LiftSetTarget(weightKg: 45, reps: 8, restSec: 180)]),
        LiftDraftLine(id: "b", exercise: "Plank", restTimer: false),
    ]

    private func started(_ model: LiftLogModel) async throws -> LiftTemplate {
        let id = await model.save(nil, name: "Legs", lines: lines)
        await model.remember(LiftKnownExercise(name: "Leg Press", primary: .quads, secondary: [.glutes]))
        let saved = await model.template(id)
        let template = try XCTUnwrap(saved)
        await model.start(template)
        return template
    }

    func testAForgottenExerciseIsNoLongerOffered() async throws {
        let model = try await makeModel()
        _ = await model.remember(LiftKnownExercise(name: "Leg Press", primary: .quads))
        _ = await model.remember(LiftKnownExercise(name: "Hip Thrust", primary: .glutes))
        await model.forget(LiftKnownExercise(name: "Leg Press"))
        let left = await model.knownExercises().map { $0.name }
        XCTAssertEqual(left, ["Hip Thrust"])
    }

    func testWhatTheEditorSavesIsWhatItOpensWith() async throws {
        let model = try await makeModel()
        let id = await model.save(nil, name: "Legs", lines: lines)
        let saved = await model.template(id)
        let template = try XCTUnwrap(saved)
        XCTAssertEqual(template.setCount, 3)
        XCTAssertEqual(LiftTemplateDraft.lines(template.items), lines)
        await model.duplicate(template, name: "Copy")
        let both = await model.templates()
        XCTAssertEqual(Set(both.map(\.program.name)), ["Legs", "Copy"])
        await model.delete(template)
        let left = await model.templates()
        XCTAssertEqual(left.map(\.program.name), ["Copy"])
        XCTAssertEqual(left.first?.items.count, 2)
    }

    func testAFinishedSessionIsFiledWithItsWorkoutAndCanBeDeleted() async throws {
        let model = try await makeModel()
        _ = try await started(model)
        XCTAssertTrue(model.session.isPresented)
        model.session.advance()
        model.session.advance()
        model.session.togglePause()
        let paused = try XCTUnwrap(model.session.engine?.pausedAt)
        let result = await model.finish(effort: 5, completingUnfinished: false)
        let summary = try XCTUnwrap(result)
        XCTAssertNil(model.session.engine)
        XCTAssertEqual(summary.session.endTs, paused, "a session ended from a pause ended when the pause began")
        XCTAssertEqual(summary.exercises.map(\.name), ["Leg Press"])
        XCTAssertEqual(summary.totalReps, 8)
        XCTAssertEqual(summary.totalKg, 320)
        XCTAssertEqual(summary.sets.first?.primaryMuscle, .quads)
        XCTAssertEqual(workouts.count, 1)
        XCTAssertNil(workouts.first?.strain, "strain only ever comes from heart rate")
        let last = await model.lastTime("Leg Press"), plank = await model.lastTime("Plank")
        XCTAssertEqual(last?.startTs, summary.session.startTs)
        XCTAssertNil(plank)
        let history = await model.history("Leg Press")
        XCTAssertEqual(history.count, 1)
        await model.delete(summary)
        XCTAssertEqual(workouts, [])
        let gone = await model.lastTime("Leg Press")
        XCTAssertNil(gone)
    }

    func testNothingIsFiledWhenNoSetWasDone() async throws {
        let model = try await makeModel()
        _ = try await started(model)
        let summary = await model.finish(effort: 5, completingUnfinished: false)
        XCTAssertNil(summary)
        XCTAssertEqual(workouts, [])
        XCTAssertFalse(model.session.isActive)
    }

    func testTheTemplateKeepsItsShapeUntilItIsUpdated() async throws {
        let model = try await makeModel()
        let template = try await started(model)
        let session = model.session
        session.updateSet(LiftSlot(exerciseIndex: 0, setIndex: 1), weightKg: 50, reps: 6, rpe: nil, isWarmup: false)
        session.addExercise("Squat", primaryMuscle: .quads, secondaryMuscles: [])
        session.moveExercise(from: 2, to: 0)
        session.start(LiftSlot(exerciseIndex: 0, setIndex: 1)); session.advance()
        session.start(LiftSlot(exerciseIndex: 1, setIndex: 1)); session.advance()
        let result = await model.finish(effort: nil, completingUnfinished: false)
        let summary = try XCTUnwrap(result)
        let kept = await model.template(template.id)
        XCTAssertEqual(kept?.items.map(\.exercise), ["Leg Press", "Plank"])
        XCTAssertEqual(kept?.items.first?.targets.first?.weightKg, 50, "done numbers are always learned")
        let can = await model.canUpdateTemplate(summary)
        XCTAssertTrue(can)
        await model.updateTemplate(summary)
        let updated = await model.template(template.id)
        XCTAssertEqual(updated?.items.map(\.exercise), ["Squat", "Leg Press", "Plank"])
        let again = await model.canUpdateTemplate(summary)
        XCTAssertFalse(again)
    }

    func testASecondStartShowsTheSessionAlreadyRunning() async throws {
        let model = try await makeModel()
        let template = try await started(model)
        let first = model.session.engine
        model.session.isPresented = false
        await model.start(template)
        XCTAssertEqual(model.session.engine, first)
        XCTAssertTrue(model.session.isPresented)
    }
}
