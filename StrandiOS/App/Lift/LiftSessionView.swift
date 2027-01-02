#if os(iOS)
import SwiftUI
import StrandDesign
import WhoopStore

// The running workout: clock, exercise cards with their set rows, and the floating bar at the foot. Every number and
// action goes through `LiftSessionController`, which also hears the strap. Android twin: `LiftSessionScreen.kt`.

/// What the live screen opens or hands on.
struct LiftSessionActions {
    var onFinish: () -> Void = {}
    var onAddExercise: () -> Void = {}
    var onReorder: () -> Void = {}
    var onProgression: (String) -> Void = { _ in }
    var onPrevious: (String) -> Void = { _ in }
    var onMuscles: (String) -> Void = { _ in }
    var onSettings: () -> Void = {}
    var onOpenDevices: () -> Void = {}
}

struct LiftSessionView: View {
    @ObservedObject var session: LiftSessionController
    let strapName: String?
    let actions: LiftSessionActions
    @State private var discarding = false

    var body: some View {
        if let engine = session.engine {
            VStack(spacing: 0) {
                header(engine)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(engine.plan.indices, id: \.self) { index in
                            LiftLiveExercise(session: session, engine: engine, index: index, actions: actions)
                            if index < engine.plan.count - 1 {
                                LiftLink(linked: engine.plan[index].linkedToNext) { session.setLinkedToNext(true, exercise: index) }
                            }
                        }
                        LiftPill("Add Exercise", symbol: "plus", action: actions.onAddExercise)
                            .padding(.top, NoopMetrics.space6)
                            .disabled(engine.plan.count >= LiftSessionEngine.maxExercises)
                    }
                    .padding(.horizontal, NoopMetrics.space4)
                    .padding(.top, NoopMetrics.space6)
                    .padding(.bottom, 120)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .overlay(alignment: .bottom) { LiftLiveBar(session: session, engine: engine, onFinish: actions.onFinish).ignoresSafeArea(.keyboard) }
            .liftPage(glow: isWarm(engine) ? FitnessStyle.sheetWarm : FitnessStyle.sheetCool)
            .animation(.easeInOut(duration: 0.4), value: isWarm(engine))
            .liftNumberEntry()
            .liftConfirm($discarding, body: "Nothing from this workout will be saved.", action: "Discard workout") { session.discard() }
        }
    }

    /// The page warms while a set is being done and cools between sets.
    private func isWarm(_ engine: LiftSessionEngine) -> Bool { engine.isWorking && !engine.isPaused }

    private func header(_ engine: LiftSessionEngine) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: NoopMetrics.space2) {
                    LiftClock { engine.elapsed(now: $0) }
                        .font(StrandFont.number(29))
                        .foregroundStyle(FitnessStyle.textPrimary)
                    if engine.isPaused {
                        Image(systemName: "pause.fill").font(StrandFont.headline).foregroundStyle(FitnessStyle.restDay).accessibilityLabel("Paused")
                    }
                }
                Text(verbatim: session.programName ?? "")
                    .font(FitnessStyle.detail)
                    .foregroundStyle(LinearGradient(stops: [.init(color: FitnessStyle.textSecondary, location: 0.75),
                                                            .init(color: FitnessStyle.textSecondary.opacity(0.15), location: 1)],
                                                    startPoint: .leading, endPoint: .trailing))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: actions.onFinish) {
                Text("Finish")
                    .font(FitnessStyle.detail)
                    .foregroundStyle(FitnessStyle.finishText)
                    .lineLimit(1)
                    .padding(.horizontal, NoopMetrics.space4)
                    .frame(minWidth: 80, minHeight: 39)
                    .background(FitnessStyle.finishFill, in: Capsule())
                    .contentShape(Capsule())
            }
            .tapButtonStyle(.plain)
            menu(engine)
        }
        .padding(.leading, FitnessStyle.pagePadding)
        .padding(.trailing, NoopMetrics.space4)
        .padding(.top, 18)
    }

    private func menu(_ engine: LiftSessionEngine) -> some View {
        Menu {
            Button { session.togglePause() } label: {
                Label(engine.isPaused ? LocalizedStringKey("Resume workout") : LocalizedStringKey("Pause workout"),
                      systemImage: engine.isPaused ? "play.fill" : "pause.fill")
            }
            Button(action: actions.onReorder) { Label("Reorder exercises", systemImage: "arrow.up.arrow.down") }
                .disabled(engine.plan.count < 2)
            Button { session.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                .disabled(!engine.canUndo)
            Section {
                Button(action: actions.onOpenDevices) {
                    Label { Text("Live data source"); Text(strapName ?? String(localized: "Not connected")) } icon: { Image(systemName: "applewatch.radiowaves.left.and.right") }
                }
            }
            Section {
                Button(action: actions.onSettings) { Label("Workout settings", systemImage: "gearshape") }
                Button(role: .destructive) { discarding = true } label: { Label("Discard workout", systemImage: "trash") }
            }
        } label: {
            LiftRoundIcon(symbol: "ellipsis", size: 40)
        }
        .accessibilityLabel("Workout options")
    }
}

private extension LiftSessionEngine {
    var isWorking: Bool { if case .working = stage { return true } else { return false } }
    /// The set a running rest follows.
    var restingSlot: LiftSlot? { if case .resting(let slot, _) = stage { return slot } else { return nil } }
    /// The set in hand, else the one to start next.
    var shownSlot: LiftSlot? { isWorking ? currentSlot : upcomingSlot ?? currentSlot }
}

// MARK: - One exercise

private struct LiftLiveExercise: View {
    let session: LiftSessionController
    let engine: LiftSessionEngine
    let index: Int
    let actions: LiftSessionActions

    private var line: LiftPlanItem { engine.plan[index] }
    private var linked: Bool { engine.superset(of: index).count > 1 }

    var body: some View {
        LiftCard(linked: linked, bottom: NoopMetrics.space3, glass: true) {
            LiftCardHead(name: line.exercise, detail: LiftPictures.line(line.exercise, sets: line.targetSets), linked: linked) {
                Button { session.setRestTimer(!line.isTimed, forExercise: index) } label: { LiftCornerIcon(symbol: "timer", on: line.isTimed) }
                    .tapButtonStyle(.plain)
                    .accessibilityLabel(line.isTimed ? "Turn rest timer off" : "Turn rest timer on")
                menu
            }
            if let note = line.note, !note.isEmpty {
                Text(verbatim: note)
                    .font(StrandFont.footnote)
                    .foregroundStyle(FitnessStyle.textSecondary)
                    .padding(.top, NoopMetrics.space2)
            }
            VStack(spacing: 0) {
                ForEach(engine.slots(forExercise: index), id: \.self) { slot in
                    LiftLiveSet(session: session, engine: engine, slot: slot)
                    if line.isTimed {
                        LiftRestBetween(session: session, engine: engine, slot: slot)
                    } else {
                        Color.clear.frame(height: 10)
                    }
                }
            }
            .padding(.top, 26)
        } footer: {
            LiftFooter(linked: linked, canAdd: line.targetSets < LiftSessionEngine.maxSetsPerExercise,
                       onProgression: { actions.onProgression(line.exercise) },
                       onUnlink: { session.setLinkedToNext(false, exercise: line.linkedToNext ? index : index - 1) },
                       onAdd: { session.addSet(toExercise: index) })
        }
    }

    private var menu: some View {
        Menu {
            Button { actions.onPrevious(line.exercise) } label: { Label("Previous workout", systemImage: "clock.arrow.circlepath") }
            if index < engine.plan.count - 1 {
                Button { session.setLinkedToNext(!line.linkedToNext, exercise: index) } label: {
                    Label(line.linkedToNext ? LocalizedStringKey("Unlink") : LocalizedStringKey("Superset with next"), systemImage: "link")
                }
            }
            Button { actions.onMuscles(line.exercise) } label: {
                Label { Text("Muscles"); if let muscle = line.primaryMuscle { Text(muscle.displayName) } } icon: { Image(systemName: "figure.arms.open") }
            }
            Button { session.removeSet(fromExercise: index) } label: { Label("Remove last set", systemImage: "minus.circle") }
                .disabled(!engine.canRemoveSet(fromExercise: index))
            Button(role: .destructive) { session.removeExercise(index) } label: { Label("Remove exercise", systemImage: "trash") }
                .disabled(!engine.canRemoveExercise(index))
        } label: {
            LiftCornerIcon(symbol: "ellipsis")
        }
        .accessibilityLabel("Options for \(line.exercise)")
    }
}

extension LiftPlanItem {
    /// Whether any of its sets is followed by a rest timer.
    var isTimed: Bool { restSec > 0 || setPlan.contains { ($0.restSec ?? 0) > 0 } }
}

// MARK: - One set

private struct LiftLiveSet: View {
    /// Observed: numbers typed into a set not done yet live beside the engine, so the engine alone would not redraw it.
    @ObservedObject var session: LiftSessionController
    let engine: LiftSessionEngine
    let slot: LiftSlot
    @AppStorage(UnitPrefs.systemKey) private var unitRaw = UnitSystem.metric.rawValue

    private var units: UnitSystem { liftUnits(unitRaw) }
    private var working: Bool { engine.stage == .working(slot) }
    private var look: SetLook {
        if engine.isCompleted(slot) { return .done }
        return working || (!engine.isWorking && engine.upcomingSlot == slot) ? .next : .waiting
    }

    var body: some View {
        let warmup = session.isWarmup(slot)
        let shown = session.values(of: slot)
        HStack(spacing: NoopMetrics.space2) {
            LiftSetNumber(number: number, warmup: warmup, look: look) { session.setWarmup(slot, !warmup) }
            LiftNumberBox(text: weightText(shown.weightKg, units), unit: LiftFormat.weightUnit(units),
                          label: Text("Weight, set \(slot.setIndex)"), look: look, decimal: true) { text in
                let entered = session.enteredValues(for: slot)
                session.updateSet(slot, weightKg: typedKilograms(text, units), reps: entered.reps, rpe: entered.rpe, isWarmup: warmup)
            }
            .setBox(look)
            LiftNumberBox(text: shown.reps.map(String.init) ?? "—", unit: String(localized: "reps"),
                          label: Text("Reps, set \(slot.setIndex)"), look: look) { text in
                let entered = session.enteredValues(for: slot)
                session.updateSet(slot, weightKg: entered.weightKg, reps: typedReps(text), rpe: entered.rpe, isWarmup: warmup)
            }
            .setBox(look)
            button
        }
    }

    /// Working sets are counted on their own; a warm-up shows a flame.
    private var number: Int {
        (1...max(1, slot.setIndex)).filter { !session.isWarmup(LiftSlot(exerciseIndex: slot.exerciseIndex, setIndex: $0)) }.count
    }

    /// Starts a set, finishes the one in hand, or opens a done one again.
    private var button: some View {
        let done = look == .done
        return Button { if working { session.advance() } else { session.start(slot) } } label: {
            Image(systemName: done || working ? "checkmark" : "play.fill")
                .font(StrandFont.subhead.weight(.semibold))
                .foregroundStyle(done ? Color.white : FitnessStyle.textPrimary.opacity(engine.isPaused ? 0.3 : 1))
                .frame(width: LiftMeasure.rowHeight, height: LiftMeasure.rowHeight)
                .background(done ? FitnessStyle.doneText : .clear, in: Circle())
                .overlay {
                    if !done {
                        Circle().strokeBorder(look == .next ? FitnessStyle.textPrimary : FitnessStyle.border,
                                              lineWidth: look == .next ? LiftMeasure.heavyLine : LiftMeasure.hairline)
                    }
                }
                .contentShape(Circle())
        }
        .tapButtonStyle(.plain)
        .disabled(engine.isPaused)
        .accessibilityLabel(done ? "Do this set again" : working ? "Finish set" : "Start set")
    }
}

/// The rest after a set: planned, running down in black, or the rest that was taken in green.
private struct LiftRestBetween: View {
    let session: LiftSessionController
    let engine: LiftSessionEngine
    let slot: LiftSlot

    private let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

    var body: some View {
        ZStack {
            LiftFadingLine().padding(.horizontal, NoopMetrics.space6)
            chip.font(StrandFont.number(14, weight: .medium))
        }
        .frame(height: 41)
    }

    @ViewBuilder private var chip: some View {
        if engine.restingSlot == slot, !engine.allCompleted {
            LiftClock { engine.restRemaining(now: $0) ?? 0 }
                .foregroundStyle(FitnessStyle.onSolid)
                .padding(.horizontal, NoopMetrics.space2)
                .frame(minWidth: 53, minHeight: 25, maxHeight: 25)
                .background(FitnessStyle.solid, in: shape)
        } else if let taken = engine.recordedSet(for: slot)?.restSec {
            Text(verbatim: LiftFormat.clock(taken))
                .foregroundStyle(FitnessStyle.doneText)
                .padding(.horizontal, NoopMetrics.space2)
                .frame(minWidth: 53, minHeight: 25, maxHeight: 25)
                .background(FitnessStyle.card, in: shape)
                .overlay { shape.strokeBorder(FitnessStyle.border) }
        } else {
            LiftNumberBox(text: LiftFormat.rest(engine.restSec(after: slot)), label: Text("Rest after set \(slot.setIndex)"),
                          font: StrandFont.number(14, weight: .medium)) { text in
                if let rest = LiftFormat.restSeconds(text) { session.setRest(rest, after: slot) }
            }
            .frame(width: 62, height: 25)
            .background(FitnessStyle.card, in: shape)
            .overlay { shape.strokeBorder(FitnessStyle.border) }
        }
    }
}

// MARK: - The floating bar

/// The set in hand, its clock, the heart rate, and the one button that moves the workout on.
private struct LiftLiveBar: View {
    let session: LiftSessionController
    let engine: LiftSessionEngine
    let onFinish: () -> Void

    var body: some View {
        let ending = engine.allCompleted
        HStack(spacing: NoopMetrics.space3) {
            LiftBarPill(engine: engine)
            LiftRoundButton(symbol: engine.isWorking || ending ? "checkmark" : "play.fill",
                            label: ending ? "Finish" : engine.isWorking ? "Finish set" : "Start set", size: 60) {
                if ending { onFinish() } else { session.advance() }
            }
            .disabled(engine.isPaused)
        }
        .padding(.horizontal, FitnessStyle.pagePadding)
        .padding(.vertical, NoopMetrics.space3)
    }
}

struct LiftBarPill: View {
    let engine: LiftSessionEngine

    var body: some View {
        HStack(spacing: NoopMetrics.space3) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: NoopMetrics.space2) {
                    LiftStageMark(working: engine.isWorking)
                    Text(verbatim: engine.shownSlot.flatMap { engine.planItem(for: $0)?.exercise } ?? "")
                        .font(StrandFont.subhead.weight(.semibold))
                        .foregroundStyle(FitnessStyle.textPrimary)
                        .lineLimit(1)
                }
                LiftClock { now in
                    switch engine.stage {
                    case .working: return engine.stageElapsed(now: now)
                    case .resting: return engine.allCompleted ? 0 : engine.restRemaining(now: now) ?? 0
                    default: return 0
                    }
                }
                .font(StrandFont.number(14, weight: .medium))
                .foregroundStyle(FitnessStyle.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LiftBarHeartRate()
        }
        .padding(.horizontal, FitnessStyle.pagePadding)
        .frame(height: 60)
        .liftSurface(Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// Its own view, so a heartbeat redraws one number. A dash says the strap is not reading.
private struct LiftBarHeartRate: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: NoopMetrics.space2) {
            Text(verbatim: model.bpm.map(String.init) ?? "—")
                .font(StrandFont.number(15, weight: .medium))
                .foregroundStyle(FitnessStyle.textSecondary)
            Image(systemName: "heart.fill")
                .font(StrandFont.subhead)
                .foregroundStyle(model.bpm == nil ? FitnessStyle.textTertiary : FitnessStyle.danger)
                .accessibilityLabel("Heart rate")
        }
    }
}

/// Blue dashes between sets, orange bars inside one.
private struct LiftStageMark: View {
    let working: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.2) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(working ? FitnessStyle.warmup : FitnessStyle.superset)
                    .frame(width: 2.4, height: !working ? 2.5 : i == 2 ? 9 : 3.2)
            }
        }
        .frame(height: 9, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// Shown over the app's own tabs while the workout is put away. Tapping it brings the workout back.
struct LiftMinimizedBar: View {
    @EnvironmentObject private var session: LiftSessionController

    var body: some View {
        if let engine = session.engine {
            Button { session.isPresented = true } label: { LiftBarPill(engine: engine) }
                .tapButtonStyle(.plain)
                .accessibilityHint("Open workout")
        }
    }
}

// MARK: - Ending and filing

/// What ending the workout will do, with the one thing to decide: sets never started.
struct LiftEndPopup: View {
    @ObservedObject var session: LiftSessionController
    @Binding var counting: Bool
    @Binding var shown: Bool
    let onEnd: () -> Void

    var body: some View {
        let open = session.unfinishedSlots.count
        let saves = LiftSessionController.anyPerformed(session.setsToSave(completingUnfinished: counting))
        LiftConfirm(message: saves ? "This will end your session and NOOP will log what you have done up until now."
                                   : "No set is done yet, so nothing will be saved.",
                    action: "End workout", shown: $shown, onConfirm: onEnd) {
            if open > 0 {
                Toggle(isOn: $counting) {
                    Text("Also count \(open) sets not started").font(StrandFont.subhead).foregroundStyle(FitnessStyle.textPrimary)
                }
                .padding(.top, NoopMetrics.space1)
            }
        }
    }
}

/// The muscles an exercise counts towards: one main, and any it also works, which count half.
struct LiftMuscleSheet: View {
    let name: String
    @State var primary: LiftMuscle?
    @State var secondary: [LiftMuscle]
    let onSave: (LiftMuscle?, [LiftMuscle]) -> Void

    var body: some View {
        LiftMiniSheet(title: Text(verbatim: name), page: FitnessStyle.sheet, detents: [.large],
                      onDone: { onSave(primary, LiftMuscle.ordered.filter { secondary.contains($0) && $0 != primary }) }) {
            Text("Pick the main muscle first, then any others it works. The others count half.")
                .font(StrandFont.subhead)
                .foregroundStyle(FitnessStyle.textSecondary)
            VStack(spacing: 0) {
                ForEach(LiftMuscle.ordered, id: \.self) { muscle in
                    Button { pick(muscle) } label: {
                        HStack {
                            Text(verbatim: muscle.displayName).font(StrandFont.body).foregroundStyle(FitnessStyle.textPrimary)
                            Spacer()
                            if primary == muscle {
                                Text("Main").font(StrandFont.subhead).foregroundStyle(FitnessStyle.superset)
                            } else if secondary.contains(muscle) {
                                Text("Also works").font(StrandFont.subhead).foregroundStyle(FitnessStyle.textSecondary)
                            }
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .tapButtonStyle(.plain)
                }
            }
        }
    }

    /// Nothing, then main (or also, once there is a main), then nothing again.
    private func pick(_ muscle: LiftMuscle) {
        if primary == muscle { primary = nil }
        else if secondary.contains(muscle) { secondary.removeAll { $0 == muscle } }
        else if primary == nil { primary = muscle }
        else { secondary.append(muscle) }
    }
}
#endif
