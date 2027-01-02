#if os(iOS)
import SwiftUI
import StrandDesign
import WhoopStore

// Every lifting page, on one tall sheet over the app: `LiftLogModel` says which are open. Held by the app's shell rather
// than by a tab, so a running workout stays at hand wherever the user goes, as a small bar when it is put away. Android
// twin: `LiftHost.kt`.

extension View {
    /// Puts the lifting pages over this view. `nested` is for a Lift Log that is itself in a sheet.
    func liftHost(nested: Bool = false) -> some View { modifier(LiftHost(nested: nested)) }
}

private struct LiftHost: ViewModifier {
    let nested: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var lift: LiftLogModel
    @EnvironmentObject private var session: LiftSessionController
    @State private var streaming = false

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { shown }, set: { if !$0 { putAway() } })) { LiftPages() }
            .onAppear { if nested { lift.nestedHosts += 1 } }
            .onDisappear { if nested { lift.nestedHosts -= 1 } }
            // The strap only streams heart rate while something asks for it.
            .onChange(of: session.isActive, initial: true) { _, running in
                guard !nested, running != streaming else { return }
                streaming = running
                if running { model.startRealtimeHR() } else { model.stopRealtimeHR() }
            }
            // Also after a restart, and after an exercise is added: what each was last time shows in its sets.
            .task(id: session.engine?.plan.map(\.exercise)) { if !nested { await lift.loadLastValues() } }
    }

    private var shown: Bool { (session.isPresented || !lift.screens.isEmpty) && (nested || lift.nestedHosts == 0) }

    /// Dragging the sheet down puts a running workout away to the small bar; it never ends it.
    private func putAway() {
        session.isPresented = false
        lift.closeAll()
    }
}

/// The open pages, the last on top. The ones under it stay as they were left.
private struct LiftPages: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var lift: LiftLogModel
    @EnvironmentObject private var session: LiftSessionController
    @State private var detent = PresentationDetent.large
    @State private var devices = false

    /// The template list is a half-height sheet; every other page is a tall one.
    private var listOnly: Bool { lift.screens == [.templates] && !session.isPresented }

    var body: some View {
        ZStack {
            ForEach(Array(lift.screens.enumerated()), id: \.offset) { depth, screen in
                page(screen)
                    .accessibilityHidden(depth < lift.screens.count - 1 || session.isPresented)
                    .transition(.move(edge: .bottom))
            }
            if session.isPresented {
                LiftSessionPages(lift: lift, session: session, strapName: strapName) { devices = true }
                    .transition(.move(edge: .bottom))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.92), value: lift.screens.count)
        .animation(.spring(response: 0.35, dampingFraction: 0.92), value: session.isPresented)
        .liftPage(listOnly ? FitnessStyle.sheetPlain : FitnessStyle.sheet)
        .presentationDetents(listOnly ? [.medium, .large] : [.large], selection: $detent)
        .presentationDragIndicator(listOnly ? .visible : .hidden)
        .presentationCornerRadius(LiftMeasure.sheetRadius)
        .onChange(of: listOnly, initial: true) { _, list in detent = list ? .medium : .large }
        .sheet(isPresented: $devices) {
            NavigationStack {
                DevicesView().toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Done") { devices = false } }
                }
            }
        }
    }

    @ViewBuilder private func page(_ screen: LiftLogModel.Screen) -> some View {
        switch screen {
        case .templates: LiftTemplateList(lift: lift)
        case .ready(let id): LiftReadyView(lift: lift, session: session, id: id, strapName: strapName) { devices = true }
        case .edit(let id): LiftEditView(lift: lift, id: id)
        case .done(let summary): LiftSummaryView(lift: lift, summary: summary)
        }
    }

    /// The strap the workout reads from, while it is connected.
    private var strapName: String? {
        guard model.live.connected, let registry = model.deviceRegistry else { return nil }
        return registry.devices.first { $0.id == registry.activeDeviceId }?.displayName
    }
}

// MARK: - The running workout

private struct LiftSessionPages: View {
    @ObservedObject var lift: LiftLogModel
    @ObservedObject var session: LiftSessionController
    let strapName: String?
    let onOpenDevices: () -> Void

    @State private var sheet: Sheet?
    @State private var ending = false
    @State private var counting = false
    /// Set while the effort page is up: whether ending paused the clock, and so whether going back resumes it.
    @State private var rating: Bool?
    @State private var saving = false

    private enum Sheet: Identifiable {
        case add, order, settings, previous(String), progression(String), muscles(String)
        var id: String {
            switch self {
            case .add: return "add"
            case .order: return "order"
            case .settings: return "settings"
            case .previous(let name): return "previous" + name
            case .progression(let name): return "progression" + name
            case .muscles(let name): return "muscles" + name
            }
        }
    }

    var body: some View {
        ZStack {
            LiftSessionView(session: session, strapName: strapName, actions: LiftSessionActions(
                onFinish: { ending = true }, onAddExercise: { sheet = .add }, onReorder: { sheet = .order },
                onProgression: { sheet = .progression($0) }, onPrevious: { sheet = .previous($0) }, onMuscles: { sheet = .muscles($0) },
                onSettings: { sheet = .settings }, onOpenDevices: onOpenDevices))
            if rating != nil {
                LiftEffortView(saving: saving, onBack: resume, onSave: save).transition(.move(edge: .trailing))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: rating != nil)
        .interactiveDismissDisabled(rating != nil)
        .liftPopup($ending) { LiftEndPopup(session: session, counting: $counting, shown: $ending, onEnd: end) }
        .sheet(item: $sheet) { sheetView($0) }
        // A workout is read between sets with busy hands, so the screen does not turn itself off.
        .onAppear { ScreenIdle.keepAwake(true) }
        .onDisappear { ScreenIdle.keepAwake(false) }
    }

    @ViewBuilder private func sheetView(_ which: Sheet) -> some View {
        switch which {
        case .add:
            LiftExercisePicker(lift: lift) { session.addExercise($0.name, primaryMuscle: $0.primary, secondaryMuscles: $0.secondary) }
        case .order:
            LiftReorderSheet(names: session.engine?.plan.map(\.exercise) ?? []) { session.moveExercise(from: $0, to: $1) }
        case .settings: LiftSettingsSheet()
        case .previous(let name): LiftPreviousSheet(lift: lift, exercise: name)
        case .progression(let name): LiftProgressionSheet(lift: lift, exercise: name)
        case .muscles(let name):
            let line = session.engine?.plan.first { $0.exercise == name }
            LiftMuscleSheet(name: name, primary: line?.primaryMuscle, secondary: line?.secondaryMuscles ?? []) { primary, secondary in
                session.setMuscles(name, primary: primary, secondary: secondary)
                Task { await lift.remember(LiftKnownExercise(name: name, primary: primary, secondary: secondary)) }
            }
        }
    }

    private func end() {
        guard LiftSessionController.anyPerformed(session.setsToSave(completingUnfinished: counting)) else { return session.discard() }
        // The workout is over once this is pressed, however long the rating takes.
        let stopped = session.engine?.isPaused == false
        if stopped { session.togglePause() }
        rating = stopped
    }

    private func resume() {
        if rating == true { session.togglePause() }
        rating = nil
    }

    private func save(_ effort: Int) {
        saving = true
        Task { _ = await lift.finish(effort: Double(effort), completingUnfinished: counting) }
    }
}

private struct LiftSettingsSheet: View {
    @AppStorage(HapticPrefs.liftRest) private var buzz = true

    var body: some View {
        LiftMiniSheet(title: Text("Workout settings"), page: FitnessStyle.sheet, detents: [.medium]) {
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                Toggle(isOn: $buzz) { Text("Buzz my strap").font(StrandFont.headline).foregroundStyle(FitnessStyle.textPrimary) }
                Text("Your strap buzzes five seconds before a rest ends, and once when it takes a double-tap.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(FitnessStyle.textSecondary)
            }
            .fitnessCard()
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                Text("Double-tap your strap").font(StrandFont.headline).foregroundStyle(FitnessStyle.textPrimary)
                Text("During a workout it finishes your set, or starts the next one, without your phone.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(FitnessStyle.textSecondary)
            }
            .fitnessCard()
        }
    }
}
#endif
