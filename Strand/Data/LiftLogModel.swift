import Foundation
import Combine
import WhoopStore

/// A saved template with its lines. Twin of Android's `LiftTemplate`.
struct LiftTemplate: Identifiable, Equatable {
    var program: LiftProgramRow
    var items: [LiftProgramItemRow]
    var id: String { program.id }
    var setCount: Int { items.reduce(0) { $0 + max(1, $1.targetSets ?? 1) } }
}

/// The muscles an exercise was filed under, by name. Twin of Android's `LiftKnownExercise`.
struct LiftKnownExercise: Equatable {
    var name: String
    var primary: LiftMuscle?
    var secondary: [LiftMuscle] = []
}

/// One earlier session of an exercise. Twin of Android's `LiftPast`.
struct LiftPast: Equatable {
    var startTs: Int
    var sets: [LiftSetRow]
}

/// A finished session, for the page shown after it. Twin of Android's `LiftSummary`.
struct LiftSummary: Equatable {
    var session: LiftSessionRow
    var sets: [LiftSetRow]
    /// How long it ran, without pauses.
    var seconds: Int
    var plan: [LiftPlanItem] = []
    var finished: [LiftSessionController.FinishedSet] = []
    var targets: [[LiftSetTarget]] = []

    /// The workout filed with it. Strain and energy stay empty on purpose: the app fills them from the heart
    /// rate the strap measured, never from typed sets.
    var workout: WorkoutRow {
        WorkoutRow(startTs: session.startTs, endTs: session.endTs ?? session.startTs, sport: session.sport, source: "manual",
                   durationS: Double(seconds), energyKcal: nil, avgHr: nil, maxHr: nil, strain: nil, distanceM: nil,
                   zonesJSON: nil, notes: session.programName, steps: nil)
    }

    /// The sets that were done, by exercise, in the order they were first done.
    var exercises: [(name: String, sets: [LiftSetRow])] {
        var order: [String] = []
        var byName: [String: [LiftSetRow]] = [:]
        for set in sets where set.reps != 0 {
            if byName[set.exercise] == nil { order.append(set.exercise) }
            byName[set.exercise, default: []].append(set)
        }
        return order.map { ($0, byName[$0] ?? []) }
    }

    /// Seconds spent inside sets.
    var activeSeconds: Int { sets.reduce(0) { $0 + max(0, ($1.endTs ?? 0) - ($1.startTs ?? $1.endTs ?? 0)) } }

    /// Warm-ups count in neither, as in every other strength figure.
    var totalReps: Int { sets.filter { !$0.isWarmup }.reduce(0) { $0 + ($1.reps ?? 0) } }
    var totalKg: Double { sets.filter { !$0.isWarmup }.reduce(0) { $0 + ($1.weightKg ?? 0) * Double($1.reps ?? 0) } }
}

/// Everything the lifting screens do beyond one running session: which of them is open, the saved templates, and
/// filing a finished session. Owned by the app, above any screen. Twin of Android's `LiftLogModel`.
@MainActor
final class LiftLogModel: ObservableObject {
    enum Screen: Equatable {
        case templates
        case ready(String)
        /// Nil for a new template.
        case edit(String?)
        case done(LiftSummary)
    }

    let session: LiftSessionController
    /// The open lifting screens, the last on top. The running session itself is `session.isPresented`.
    @Published private(set) var screens: [Screen] = []
    /// Lift Logs open in a sheet of their own. That sheet is then the one to put the lifting pages on: the app's shell
    /// cannot put a second sheet over it.
    @Published var nestedHosts = 0
    /// Goes up with every stored change, so lists know to read again.
    @Published private(set) var revision = 0

    private let store: () async -> WhoopStore?
    private let deviceId: () -> String
    private let saveWorkout: (WorkoutRow) async -> Void
    private let deleteWorkout: (WorkoutRow) async -> Void
    private let now: () -> Int

    init(session: LiftSessionController, store: @escaping () async -> WhoopStore?, deviceId: @escaping () -> String,
         saveWorkout: @escaping (WorkoutRow) async -> Void, deleteWorkout: @escaping (WorkoutRow) async -> Void,
         now: @escaping () -> Int = { Int(Date().timeIntervalSince1970) }) {
        self.session = session
        self.store = store
        self.deviceId = deviceId
        self.saveWorkout = saveWorkout
        self.deleteWorkout = deleteWorkout
        self.now = now
    }

    func open(_ screen: Screen) { if screens.last != screen { screens.append(screen) } }
    func back() { if !screens.isEmpty { screens.removeLast() } }
    func closeAll() { screens = [] }

    // MARK: - Templates

    func templates() async -> [LiftTemplate] {
        guard let store = await store() else { return [] }
        var out: [LiftTemplate] = []
        for program in (try? await store.liftPrograms(deviceId: deviceId())) ?? [] {
            out.append(LiftTemplate(program: program, items: (try? await store.liftProgramItems(programId: program.id)) ?? []))
        }
        return out
    }

    func template(_ id: String) async -> LiftTemplate? { await templates().first { $0.id == id } }

    /// Save a new or edited template. Returns its id.
    @discardableResult
    func save(_ stored: LiftTemplate?, name: String, lines: [LiftDraftLine]) async -> String {
        let stamp = now()
        var program = stored?.program ?? LiftProgramRow(id: UUID().uuidString, deviceId: deviceId(), name: name, note: nil,
                                                        createdAt: stamp, updatedAt: stamp, archived: false)
        program.name = name
        program.updatedAt = stamp
        if let store = await store() {
            _ = try? await store.upsertLiftPrograms([program])
            _ = try? await store.replaceLiftProgramItems(programId: program.id, items: LiftTemplateDraft.items(
                lines, stored: stored?.items ?? [], programId: program.id, deviceId: program.deviceId))
        }
        revision += 1
        return program.id
    }

    func duplicate(_ template: LiftTemplate, name: String) async {
        await save(nil, name: name, lines: LiftTemplateDraft.lines(template.items).map {
            var line = $0
            line.id = UUID().uuidString
            return line
        })
    }

    func delete(_ template: LiftTemplate) async {
        _ = try? await store()?.deleteLiftProgram(id: template.id)
        revision += 1
    }

    // MARK: - Exercises

    func knownExercises() async -> [LiftKnownExercise] {
        ((try? await store()?.liftExercises(deviceId: deviceId())) ?? []).map {
            LiftKnownExercise(name: $0.name, primary: $0.primaryMuscle, secondary: $0.secondaryMuscles)
        }
    }

    /// Remember an exercise with its muscles, so it is offered first next time. False when the list is full.
    @discardableResult
    func remember(_ exercise: LiftKnownExercise) async -> Bool {
        guard let store = await store() else { return false }
        let stamp = now()
        let known = ((try? await store.liftExercises(deviceId: deviceId())) ?? []).first { $0.name == exercise.name }
        do {
            _ = try await store.upsertLiftExercises([LiftExerciseRow(
                id: known?.id ?? UUID().uuidString, deviceId: deviceId(), name: exercise.name, primaryMuscle: exercise.primary,
                secondaryMuscles: LiftMuscle.ordered.filter { exercise.secondary.contains($0) && $0 != exercise.primary },
                createdAt: known?.createdAt ?? stamp, lastUsedTs: stamp)])
            return true
        } catch { return false }
    }

    /// Take a name out of the list. Sets already logged under it keep it.
    func forget(_ exercise: LiftKnownExercise) async {
        guard let store = await store(),
              let row = ((try? await store.liftExercises(deviceId: deviceId())) ?? []).first(where: { $0.name == exercise.name })
        else { return }
        _ = try? await store.deleteLiftExercise(id: row.id)
    }

    /// The last session `exercise` was done in, warm-ups included. Nil when it never was.
    func lastTime(_ exercise: String) async -> LiftPast? {
        guard let store = await store(),
              let sets = try? await store.lastLiftSets(deviceId: deviceId(), exercise: exercise), let first = sets.first
        else { return nil }
        let session = ((try? await store.liftSessions(deviceId: deviceId(), fromTs: 0, toTs: now() + 86_400)) ?? [])
            .first { $0.id == first.sessionId }
        guard let start = session?.startTs ?? first.startTs else { return nil }
        return LiftPast(startTs: start, sets: sets)
    }

    /// Every session `exercise` was done in, newest first.
    func history(_ exercise: String) async -> [LiftPast] {
        guard let store = await store() else { return [] }
        var out: [LiftPast] = []
        for session in (try? await store.liftSessions(deviceId: deviceId(), fromTs: 0, toTs: now() + 86_400)) ?? [] {
            let sets = ((try? await store.liftSets(sessionId: session.id)) ?? []).filter { $0.exercise == exercise && $0.reps != 0 }
            if !sets.isEmpty { out.append(LiftPast(startTs: session.startTs, sets: sets)) }
        }
        return out.sorted { $0.startTs > $1.startTs }
    }

    // MARK: - Running

    /// The plan a session of this template runs. Muscles come from the exercise list, which alone owns them.
    func plan(_ template: LiftTemplate) async -> [LiftPlanItem] {
        let known = await knownExercises()
        return template.items.map { row in
            let muscles = known.first { $0.name == row.exercise }
            return LiftPlanItem(exercise: row.exercise, primaryMuscle: muscles?.primary, secondaryMuscles: muscles?.secondary ?? [],
                                targetSets: row.targetSets, restSec: row.restSec, targetRepsLow: row.targetRepsLow,
                                targetRepsHigh: row.targetRepsHigh, targetRpe: row.targetRpe, targetWeightKg: row.targetWeightKg,
                                note: row.note, programItemId: row.id, setPlan: row.setPlan, linkedToNext: row.linkedToNext)
        }
    }

    /// What each exercise was last time, by set number: what a set without a plan of its own shows.
    func lastValues(_ plan: [LiftPlanItem], before: Int) async -> [String: [Int: LiftSetCarry]] {
        guard let store = await store() else { return [:] }
        var out: [String: [Int: LiftSetCarry]] = [:]
        for exercise in Set(plan.map(\.exercise)) {
            var bySet: [Int: LiftSetCarry] = [:]
            for set in (try? await store.lastLiftSets(deviceId: deviceId(), exercise: exercise, before: before)) ?? []
            where !set.isWarmup {
                bySet[set.setIndex] = LiftSetCarry(weightKg: set.weightKg, reps: set.reps)
            }
            out[exercise] = bySet
        }
        return out
    }

    /// Start a template. A session already running is shown instead: two would both claim the strap.
    func start(_ template: LiftTemplate) async {
        guard !session.isActive else {
            session.isPresented = true
            return
        }
        let plan = await plan(template)
        guard !plan.isEmpty, !session.isActive else { return }
        session.start(plan: plan, programId: template.id, programName: template.program.name)
        closeAll()
        await loadLastValues()
    }

    /// Also needed for a session that came back after a restart, and after an exercise is added.
    func loadLastValues() async {
        guard let engine = session.engine else { return }
        session.setLastSession(await lastValues(engine.plan, before: engine.startTs))
    }

    /// File the running session and close it. Nil when no set was done, and then nothing is filed at all: a
    /// workout with no sets in it would still collect strain from the heart rate measured meanwhile.
    func finish(effort: Double?, completingUnfinished: Bool) async -> LiftSummary? {
        guard let running = session.engine, let store = await store() else { return nil }
        // A session ended from a pause ended when the pause began.
        let endTs = running.pausedAt ?? now()
        let seconds = running.elapsed(now: endTs)
        session.finish()
        guard let engine = session.engine else { return nil }
        // After `finish`, which closes out the running rest: that set's measured rest belongs to it.
        let finished = session.setsToSave(completingUnfinished: completingUnfinished)
        guard LiftSessionController.anyPerformed(finished) else {
            session.discard()
            return nil
        }

        let device = deviceId()
        // The name is stored too: renaming or deleting the template never rewrites this session.
        let row = LiftSessionRow(id: UUID().uuidString, deviceId: device, startTs: engine.startTs, endTs: endTs, sport: Self.sport,
                                 programId: session.programId, programName: session.programName, sessionRpe: effort,
                                 note: session.programName)
        let sets = finished.enumerated().map { ord, s -> LiftSetRow in
            let line = engine.planItem(for: s.slot)
            return LiftSetRow(id: UUID().uuidString, deviceId: device, sessionId: row.id, ord: ord, exercise: line?.exercise ?? "",
                              primaryMuscle: line?.primaryMuscle, secondaryMuscles: line?.secondaryMuscles ?? [],
                              setIndex: s.slot.setIndex, weightKg: s.weightKg, reps: s.reps, rpe: s.rpe, isWarmup: s.isWarmup,
                              startTs: s.startTs, endTs: s.endTs, restSec: s.restSec, note: nil)
        }
        _ = try? await store.upsertLiftSessions([row])
        _ = try? await store.upsertLiftSets(sets)
        let summary = LiftSummary(session: row, sets: sets, seconds: seconds, plan: engine.plan, finished: finished,
                                  targets: session.setTargets)
        await writeTemplate(summary, keepingChanges: false)
        await saveWorkout(summary.workout)
        // The summary goes up before the session goes away, so the sheet both stand on never closes between them.
        open(.done(summary))
        session.finishedSaving()
        revision += 1
        return summary
    }

    // MARK: - After a session

    private func templateAfter(_ summary: LiftSummary, keepingChanges: Bool) async
        -> (stored: [LiftProgramItemRow], next: [LiftProgramItemRow])? {
        guard let id = summary.session.programId, let template = await template(id) else { return nil }
        return (template.items, LiftSessionController.programAfterSession(
            summary.finished, plan: summary.plan, program: template.items, keepingChanges: keepingChanges,
            programId: id, deviceId: template.program.deviceId, targets: summary.targets))
    }

    /// Whether the session differs from its template in more than the numbers, which are kept already.
    func canUpdateTemplate(_ summary: LiftSummary) async -> Bool {
        guard let after = await templateAfter(summary, keepingChanges: true) else { return false }
        return !Self.sameTemplate(after.stored, after.next)
    }

    func updateTemplate(_ summary: LiftSummary) async { await writeTemplate(summary, keepingChanges: true) }

    /// Lines are read again first, so what was edited elsewhere meanwhile stays.
    private func writeTemplate(_ summary: LiftSummary, keepingChanges: Bool) async {
        guard let after = await templateAfter(summary, keepingChanges: keepingChanges), after.next != after.stored,
              let id = summary.session.programId else { return }
        _ = try? await store()?.replaceLiftProgramItems(programId: id, items: after.next)
        revision += 1
    }

    /// Remove a session just saved, and the workout filed with it.
    func delete(_ summary: LiftSummary) async {
        _ = try? await store()?.deleteLiftSession(id: summary.session.id)
        await deleteWorkout(summary.workout)
        revision += 1
    }

    /// The sport every logged session is filed under, the same as the importers use, so a typed session and an
    /// imported one land in one bucket with one icon.
    static let sport = "Strength Training"

    /// Whether two versions of a template run the same. Writing a plain line out set by set is no change in
    /// itself. Twin of Kotlin `LiftLogModel.sameTemplate`.
    static func sameTemplate(_ a: [LiftProgramItemRow], _ b: [LiftProgramItemRow]) -> Bool {
        LiftTemplateDraft.lines(a) == LiftTemplateDraft.lines(b)
    }
}
