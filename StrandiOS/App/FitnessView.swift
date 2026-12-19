#if os(iOS)
import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

/// The Fitness tab: one day at a time. A strip of day pills picks the day, the day's sessions (or a rest
/// day) sit under its date, the saved lift programs are the routines, and the day's metrics close the
/// page.
///
/// Everything here is a view over data other screens already own: workouts from `Repository`, programs
/// and sessions from the Lift Log store. Each action opens the screen that already does that job (the
/// workout picker, the manual-workout form, the program editor), so this tab adds no second way to
/// record anything. The strip and the day summary come from `FitnessDayStrip`, which has a Kotlin twin.
struct FitnessView: View {
    /// Opens the Coach chat, owned by the tab shell (the accessory zoom on iOS 26, the tab before it).
    let openCoach: () -> Void

    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var intelligence: IntelligenceEngine
    @EnvironmentObject private var coach: AICoachEngine
    @EnvironmentObject private var liftSession: LiftSessionController

    @AppStorage("noop.coachEnabled") private var coachEnabled = true
    /// The training-plan card's X. Per device, like the other dismissible launcher cards.
    @AppStorage("noop.fitness.planCardDismissed") private var planCardDismissed = false

    @State private var selectedDay = Repository.localDayKey(Date())
    @State private var rows: [WorkoutRow] = []
    @State private var programs: [LiftProgramRow] = []
    /// Lift sessions by start instant, so a workout row that is a lift session can carry its program name.
    @State private var liftNames: [Int: String] = [:]
    @State private var loadedDays = 0

    @State private var showStartSport = false
    @State private var showCardioPicker = false
    @State private var manualSheet = false
    @State private var detail: FitnessWorkoutTarget?
    @State private var editingProgram: FitnessProgramTarget?
    @State private var importingProgram = false
    @State private var showSettings = false
    @State private var showLiftLog = false

    private var today: String { Repository.localDayKey(Date()) }

    var body: some View {
        ScreenScaffold(title: "Fitness",
                       subtitle: "Workouts, routines and effort",
                       onRefresh: { await repo.refresh(); await load() },
                       topBackground: liquidScaffoldSky(),
                       trailing: { fitnessHeaderButtons }) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                weekStrip
                if coachEnabled && !planCardDismissed { trainingPlanBanner }
                daySection
                routinesSection
                metricsSection
                if !programs.isEmpty { editFitnessButton }
                if showsInPageCoachBar { askCoachBar }
            }
        }
        .task(id: "\(repo.refreshSeq)-\(liftSession.savedSessions)") { await load() }
        .onChange(of: selectedDay) { _, _ in Task { await loadIfNeeded() } }
        .background { FitnessWorkoutLauncher(showStartSport: $showStartSport, showCardioPicker: $showCardioPicker) }
        .sheet(isPresented: $manualSheet) {
            ManualWorkoutSheet(editing: nil) { row, replacing in
                Task {
                    await repo.saveManualWorkout(row, replacing: replacing)
                    // Rescore from the strap's HR for that window now, as the Workouts screen does.
                    await intelligence.analyzeRecent()
                    await load()
                }
            }
        }
        .sheet(item: $detail) { target in
            NavigationStack { WorkoutDetailView(row: target.row) }
        }
        .sheet(item: $editingProgram) { target in
            LiftProgramEditorSheet(program: target.program) { await load() }
        }
        .sheet(isPresented: $importingProgram) {
            LiftProgramImportSheet { await load() }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showSettings = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showLiftLog) {
            NavigationStack {
                LiftLogView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showLiftLog = false }
                        }
                    }
            }
        }
    }

    /// On iOS 26 the tab bar's accessory already says "Ask Coach anything" under every tab, so a second
    /// bar here would be the same control twice. Before iOS 26 there is no accessory and the page has one.
    private var showsInPageCoachBar: Bool {
        guard coachEnabled else { return false }
        if #available(iOS 26.0, *) { return false }
        return true
    }

    // MARK: - Header

    /// The title's trailing buttons: workout history and the overflow menu, as the same round Liquid Glass
    /// header buttons Journal and Today use. The history link is a button, so it takes the shared header
    /// chrome; the overflow is a `Menu`, which takes its glass from `fitnessGlassMenu` (see there for why).
    private var fitnessHeaderButtons: some View {
        HStack(spacing: NoopMetrics.space2) {
            NavigationLink(value: TabRoute.workouts) {
                fitnessHeaderGlyph("calendar.badge.clock")
            }
            .nativeLiquidGlassHeaderButton()
            .accessibilityLabel("Workout history")
            Menu {
                Button { showStartSport = true } label: { Label("Start workout", systemImage: "figure.strengthtraining.traditional") }
                Button { showSettings = true } label: { Label("Fitness Settings", systemImage: "gearshape.fill") }
            } label: {
                fitnessHeaderGlyph("ellipsis")
            }
            .fitnessGlassMenu(Circle())
            .accessibilityLabel("More")
        }
    }

    /// A glyph sized for a round glass header button, the size Journal's header glyphs use.
    private func fitnessHeaderGlyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(StrandFont.subhead.weight(.semibold))
            .foregroundStyle(StrandPalette.textPrimary)
            .frame(width: NoopMetrics.compactControlSize, height: NoopMetrics.compactControlSize)
    }

    // MARK: - Week strip

    private var activeDays: Set<String> {
        Set(rows.map { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.startTs))) })
    }

    private var weekStrip: some View {
        let days = FitnessDayStrip.days(centeredOn: selectedDay, today: today, activeDays: activeDays) ?? []
        let symbols = Calendar.current.veryShortWeekdaySymbols
        return VStack(spacing: NoopMetrics.space2) {
            // The marker over the selected pill.
            HStack(spacing: 0) {
                ForEach(days, id: \.key) { day in
                    Group {
                        if day.isSelected {
                            Image(systemName: "arrowtriangle.down.fill")
                                .font(StrandFont.caption.weight(.bold))
                                .foregroundStyle(StrandPalette.effortColor)
                        } else {
                            Capsule().fill(StrandPalette.hairlineStrong).frame(width: 1.5, height: 8)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            HStack(spacing: NoopMetrics.space2) {
                ForEach(days, id: \.key) { day in
                    Button {
                        StrandHaptic.selection.play()
                        withAnimation(.easeInOut(duration: 0.2)) { selectedDay = day.key }
                    } label: {
                        dayPill(day, letter: symbols[day.weekday])
                    }
                    .tapButtonStyle(.plain)
                    .accessibilityLabel(accessibleDay(day))
                    .accessibilityAddTraits(day.isSelected ? .isSelected : [])
                }
            }
            .overlay(alignment: .leading) {
                if selectedDay != today {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { selectedDay = today }
                    } label: {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(StrandPalette.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(StrandPalette.surfaceRaised, in: Circle())
                    }
                    .tapButtonStyle(.plain)
                    .accessibilityLabel("Back to today")
                }
            }
            .gesture(DragGesture(minimumDistance: 24).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let step = value.translation.width < 0 ? 7 : -7
                if let next = FitnessDayStrip.shift(selectedDay, by: step) {
                    withAnimation(.easeInOut(duration: 0.2)) { selectedDay = next }
                }
            })
        }
    }

    private func dayPill(_ day: FitnessDayStrip.Day, letter: String) -> some View {
        VStack(spacing: NoopMetrics.space1) {
            Text(letter)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
            Text("\(day.dayOfMonth)")
                .font(StrandFont.bodyNumber)
                .foregroundStyle(day.isFuture ? StrandPalette.textTertiary : StrandPalette.textPrimary)
            ZStack {
                if day.isActive {
                    Circle().fill(StrandPalette.effortColor.opacity(0.18))
                    Image(systemName: "figure.run")
                        .font(StrandFont.footnote.weight(.semibold))
                        .foregroundStyle(StrandPalette.effortColor)
                } else {
                    Circle().strokeBorder(StrandPalette.hairlineStrong,
                                          style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
                    Image(systemName: "zzz")
                        .font(StrandFont.caption.weight(.semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }
            .frame(width: 28, height: 28)
        }
        .padding(.vertical, NoopMetrics.space2)
        .frame(maxWidth: .infinity)
        .background(
            Capsule().fill(day.isSelected ? StrandPalette.surfaceRaised : StrandPalette.cardFlat)
        )
        .overlay(
            Capsule().strokeBorder(day.isSelected ? StrandPalette.hairlineStrong : .clear, lineWidth: 1)
        )
        .opacity(day.isFuture ? 0.6 : 1)
    }

    private func accessibleDay(_ day: FitnessDayStrip.Day) -> String {
        let date = date(for: day.key)?.formatted(date: .complete, time: .omitted) ?? day.key
        return day.isActive ? String(localized: "\(date), activity") : String(localized: "\(date), rest")
    }

    // MARK: - Training plan (Coach)

    /// An inline tip in the TipKit anatomy: a leading symbol, a headline title over a subhead message, an
    /// accent action under a hairline, and a dismiss cross. Built on the flat card rather than `TipView`,
    /// because TipKit needs an app-wide `Tips.configure()` and the macOS target predates it. The cross
    /// persists through `planCardDismissed`.
    private var trainingPlanBanner: some View {
        NoopCard {
            HStack(alignment: .top, spacing: NoopMetrics.space3) {
                Image(systemName: "sparkles")
                    .font(StrandFont.title2)
                    .foregroundStyle(StrandPalette.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                    Text("Build a Training Plan")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text("Use Coach to create a personalized plan.")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Rectangle()
                        .fill(StrandPalette.hairline)
                        .frame(height: 1)
                        .padding(.vertical, NoopMetrics.space2)
                        .accessibilityHidden(true)
                    Button {
                        coach.pendingPrompt = String(localized: "Build me a training plan for the next four weeks from my recent workouts, recovery and goals.")
                        openCoach()
                    } label: {
                        Text("Get started")
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.accent)
                    }
                    .tapButtonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    withAnimation { planCardDismissed = true }
                } label: {
                    Image(systemName: "xmark")
                        .font(StrandFont.footnote.weight(.semibold))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .tapButtonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
    }

    // MARK: - The selected day

    private var dayRows: [WorkoutRow] {
        rows.filter { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.startTs))) == selectedDay }
            .sorted { $0.startTs < $1.startTs }
    }

    private var daySection: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            HStack {
                Text(dayTitle)
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    Button { showStartSport = true } label: { Label("Start workout", systemImage: "figure.strengthtraining.traditional") }
                    Button { manualSheet = true } label: { Label("Log activity", systemImage: "figure.walk") }
                    Divider()
                    Section("Create routine") {
                        strengthRoutineMenu(title: "Strength routine")
                        Button { showCardioPicker = true } label: { Label("Cardio routine", systemImage: "figure.run") }
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .frame(width: 40, height: 40)
                        .background(StrandPalette.cardFlat, in: Circle())
                }
                .accessibilityLabel("Add")
            }
            let today = dayRows
            if today.isEmpty {
                restDayCard
            } else {
                ForEach(today, id: \.startTs) { row in
                    Button { detail = FitnessWorkoutTarget(row: row) } label: { workoutRow(row) }
                        .tapButtonStyle(.plain)
                }
            }
        }
    }

    /// "Strength routine ›": the Lift Log's two ways to make a program.
    private func strengthRoutineMenu(title: LocalizedStringKey) -> some View {
        Menu {
            Button { editingProgram = FitnessProgramTarget(program: nil) } label: { Label("New program", systemImage: "plus") }
            Button { importingProgram = true } label: { Label("Import", systemImage: "tablecells") }
        } label: {
            Label(title, systemImage: "figure.strengthtraining.traditional")
        }
    }

    private var dayTitle: String {
        guard let d = date(for: selectedDay) else { return selectedDay }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.wide).day())
    }

    private var restDayCard: some View {
        HStack(spacing: NoopMetrics.space3) {
            Image(systemName: "zzz")
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textSecondary)
                .frame(width: 44, height: 44)
                .background(StrandPalette.cardFlat, in: Circle())
            Text((FitnessDayStrip.distance(from: today, to: selectedDay) ?? 0) > 0 ? LocalizedStringKey("Nothing yet") : LocalizedStringKey("Rest Day"))
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textSecondary)
            Spacer()
        }
        .padding(NoopMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(
            RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous)
                .strokeBorder(StrandPalette.hairlineStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        )
        .accessibilityElement(children: .combine)
    }

    private func workoutRow(_ row: WorkoutRow) -> some View {
        NoopCard {
            HStack(spacing: NoopMetrics.space3) {
                Image(systemName: sportSymbol(row.sport))
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.effortColor)
                    .frame(width: 44, height: 44)
                    .background(StrandPalette.effortColor.opacity(0.14), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                    Text(liftNames[row.startTs] ?? WorkoutSource.displaySport(row.sport))
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text(rowSubtitle(row))
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                Spacer(minLength: 0)
                if let strain = row.strain {
                    Text(String(format: "%.1f", strain))
                        .font(StrandFont.number(22))
                        .foregroundStyle(StrandPalette.textPrimary)
                }
                Image(systemName: "chevron.right")
                    .font(StrandFont.footnote.weight(.semibold))
                    .foregroundStyle(StrandPalette.textTertiary)
                    .accessibilityHidden(true)
            }
        }
    }

    private func rowSubtitle(_ row: WorkoutRow) -> String {
        let time = Date(timeIntervalSince1970: TimeInterval(row.startTs)).formatted(date: .omitted, time: .shortened)
        guard let d = durationLabel(row.durationS) else { return time }
        return "\(time) · \(d)"
    }

    // MARK: - Routines

    private var routinesSection: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            Text("Routines")
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if programs.isEmpty {
                NoopCard {
                    VStack(spacing: NoopMetrics.space1) {
                        Text("No routines")
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text("Once a routine is added, it will show up here.")
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .multilineTextAlignment(.center)
                        addRoutineMenu
                            .padding(.top, NoopMetrics.space3)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, NoopMetrics.space3)
                }
            } else {
                ForEach(programs, id: \.id) { program in routineRow(program) }
                addRoutineMenu
            }
        }
    }

    private var addRoutineMenu: some View {
        Menu {
            strengthRoutineMenu(title: "Create strength")
            Button { showCardioPicker = true } label: { Label("Create cardio", systemImage: "figure.run") }
        } label: {
            Label("Add routine", systemImage: "plus")
                .labelStyle(TrailingIconLabelStyle())
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
                .padding(.horizontal, NoopMetrics.space5)
                .padding(.vertical, NoopMetrics.space3)
                .contentShape(Capsule())
        }
        .fitnessGlassMenu(Capsule())
    }

    private func routineRow(_ program: LiftProgramRow) -> some View {
        NoopCard {
            HStack(spacing: NoopMetrics.space3) {
                Button { editingProgram = FitnessProgramTarget(program: program) } label: {
                    HStack(spacing: NoopMetrics.space3) {
                        Image(systemName: "dumbbell.fill")
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.effortColor)
                            .frame(width: 44, height: 44)
                            .background(StrandPalette.effortColor.opacity(0.14), in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                            Text(program.name)
                                .font(StrandFont.headline)
                                .foregroundStyle(StrandPalette.textPrimary)
                            Text("Strength routine")
                                .font(StrandFont.subhead)
                                .foregroundStyle(StrandPalette.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .tapButtonStyle(.plain)
                Button(liftSession.isActive ? LocalizedStringKey("Running") : LocalizedStringKey("Start")) {
                    Task { await liftSession.start(program: program, repo: repo) }
                }
                .font(StrandFont.headline)
                .fitnessGlassAction(prominent: true)
                .accessibilityLabel("Start this routine")
            }
        }
    }

    // MARK: - Day metrics

    private var summary: FitnessDayStrip.Summary {
        let acts = rows.map {
            FitnessDayStrip.Activity(
                dayKey: Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.startTs))),
                durationS: Int(($0.durationS ?? 0).rounded()),
                strain: $0.strain,
                energyKcal: $0.energyKcal)
        }
        return FitnessDayStrip.summarize(acts, on: selectedDay)
    }

    /// The day's whole-day Effort, from the daily metrics (the same figure Today shows).
    private var dayEffort: Double? {
        repo.days.first { $0.day == selectedDay }?.strain
    }

    @ViewBuilder private var metricsSection: some View {
        let s = summary
        if s.isEmpty {
            NoopCard {
                Text("Metrics will appear after you've completed activities on this day.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, NoopMetrics.space8)
            }
        } else {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                HStack(spacing: NoopMetrics.gap) {
                    fitnessMetricTile(title: "Effort",
                               value: (dayEffort ?? s.peakStrain).map { String(format: "%.1f", $0) } ?? "–",
                               unit: nil)
                    fitnessMetricTile(title: "Active time",
                               value: durationLabel(Double(s.totalDurationS)) ?? "–",
                               unit: nil)
                }
                if let kcal = s.totalEnergyKcal {
                    HStack(spacing: NoopMetrics.gap) {
                        fitnessMetricTile(title: "Sessions", value: "\(s.count)", unit: nil)
                        fitnessMetricTile(title: "Energy", value: "\(Int(kcal.rounded()))", unit: "kcal")
                    }
                }
                TrainingLoadCard(days: repo.days)
            }
        }
    }

    private func fitnessMetricTile(title: LocalizedStringKey, value: String, unit: String?) -> some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                Text(title)
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space1) {
                    Text(value)
                        .font(StrandFont.number(34))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let unit {
                        Text(unit)
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: - Edit / Coach

    /// Shown only with programs to edit: it opens the Lift Log, where programs are managed in full.
    private var editFitnessButton: some View {
        Button { showLiftLog = true } label: {
            Text("Edit Fitness")
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(maxWidth: .infinity)
        }
        .fitnessGlassAction()
    }

    private var askCoachBar: some View {
        Button(action: openCoach) {
            HStack(spacing: NoopMetrics.space3) {
                Image(systemName: "sparkles")
                    .font(StrandFont.title2)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text("Ask Coach anything")
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, NoopMetrics.space4)
            .frame(height: NoopMetrics.controlHeight + 8)
            .background(StrandPalette.cardFlat, in: Capsule())
        }
        .tapButtonStyle(.plain)
        .accessibilityLabel("Coach")
    }

    // MARK: - Helpers

    private func date(for key: String) -> Date? {
        guard let n = FitnessDayStrip.distance(from: today, to: key) else { return nil }
        return Calendar.current.date(byAdding: .day, value: n, to: Calendar.current.startOfDay(for: Date()))
    }

    private func durationLabel(_ s: Double?) -> String? {
        guard let s, s > 0 else { return nil }
        let total = Int(s.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        if h > 0 { return String(localized: "\(h)h \(m)m") }
        return String(localized: "\(m)m")
    }

    /// Workouts reach back far enough to cover the selected day's strip, never less than a month.
    private func neededDays() -> Int {
        let back = -(FitnessDayStrip.distance(from: today, to: selectedDay) ?? 0)
        return max(31, back + 8)
    }

    private func loadIfNeeded() async {
        if neededDays() > loadedDays { await load() }
    }

    private func load() async {
        let days = neededDays()
        rows = await repo.workoutRows(days: days)
        loadedDays = days
        guard let store = await repo.storeHandle() else { return }
        programs = (try? await store.liftPrograms(deviceId: repo.deviceId)) ?? []
        let now = Int(Date().timeIntervalSince1970)
        let sessions = (try? await store.liftSessions(deviceId: repo.deviceId,
                                                      fromTs: now - days * 86_400, toTs: now)) ?? []
        liftNames = Dictionary(sessions.compactMap { s in s.programName.map { (s.startTs, $0) } },
                               uniquingKeysWith: { a, _ in a })
    }
}

/// Hosts the start-workout flow apart from `FitnessView`, so only this leaf observes `AppModel`, which
/// publishes live heart rate about once a second (the same isolation `WorkoutStartControl` uses).
private struct FitnessWorkoutLauncher: View {
    @Binding var showStartSport: Bool
    @Binding var showCardioPicker: Bool
    @EnvironmentObject private var model: AppModel
    @State private var showLiveWorkout = false

    var body: some View {
        Color.clear
            .sheet(isPresented: $showLiveWorkout) {
                LiveWorkoutView(onClose: { showLiveWorkout = false })
                    .environmentObject(model.live)
            }
            .workoutSelectionCover(isPresented: $showStartSport) {
                StartWorkoutSheet { name in begin(name) }
            }
            .background {
                Color.clear.workoutSelectionCover(isPresented: $showCardioPicker) {
                    StartWorkoutSheet(title: String(localized: "Choose a cardio workout")) { name in begin(name) }
                }
            }
    }

    private func begin(_ sport: String) {
        // Already recording: open it rather than starting a second session over it.
        if model.activeWorkout == nil { model.startWorkout(sport: sport) }
        showLiveWorkout = true
    }
}

private extension View {
    /// The page's action buttons as native Liquid Glass capsules: `.glass` (or `.glassProminent` for the
    /// one primary action) on iOS 26, `.bordered` / `.borderedProminent` before it. The plain variant goes
    /// through the shared `nativeLiquidGlassButtonChrome`, the helper behind the header buttons.
    @ViewBuilder
    func fitnessGlassAction(prominent: Bool = false) -> some View {
        if prominent {
            if #available(iOS 26.0, *) {
                self.tapButtonStyle(.glassProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .tint(StrandPalette.accent)
            } else {
                self.tapButtonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .tint(StrandPalette.accent)
            }
        } else {
            self.nativeLiquidGlassButtonChrome(controlSize: .large, capsule: true) {
                self.tapButtonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
            }
        }
    }
}

private extension View {
    /// Liquid Glass for a `Menu`, drawn as a material on the view rather than through a button style.
    ///
    /// Why a separate helper: the shared button chrome (`nativeLiquidGlassHeaderButton`,
    /// `nativeLiquidGlassButtonChrome`) applies `.glass` through `tapButtonStyle`, which wraps it in the
    /// app's own `ActionHapticPrimitiveButtonStyle`. A `Button` or `NavigationLink` runs that wrapper and
    /// gets real glass. A `Menu` is not a button: SwiftUI styles its label only with the system button
    /// styles it knows, and a custom `PrimitiveButtonStyle` is not one of them, so the wrapped `.glass`
    /// never reached the overflow menu or Add routine and both rendered as bare labels on iOS 26.
    /// `glassEffect` is a plain view modifier with no style resolution in between, so it renders on any
    /// view. Before iOS 26 the same shape gets the material circle the header buttons fall back to.
    @ViewBuilder
    func fitnessGlassMenu<S: InsettableShape>(_ shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.8))
        }
    }
}

/// Icon after the title, as in "Add routine +".
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: NoopMetrics.space2) {
            configuration.title
            configuration.icon
        }
    }
}

private struct FitnessWorkoutTarget: Identifiable {
    let row: WorkoutRow
    var id: String { "\(row.startTs)|\(row.sport)" }
}

private struct FitnessProgramTarget: Identifiable {
    let program: LiftProgramRow?
    var id: String { program?.id ?? "new" }
}

#endif
