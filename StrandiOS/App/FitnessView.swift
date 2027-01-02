#if os(iOS)
import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

/// The Fitness tab: the last 30 days on one page. A two-month activity calendar, active time, strain
/// against its target, cardio, strength and the saved workout templates.
///
/// A view over data other screens already own. Each card opens the screen that holds its detail, and the
/// "+" opens the surfaces that already start, log or plan a workout, so this tab adds no second way to
/// record anything. Every figure comes from `FitnessOverview`, which has a Kotlin twin, and a card with
/// nothing to show says what it is waiting for.
struct FitnessView: View {
    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var intelligence: IntelligenceEngine
    @EnvironmentObject private var profile: ProfileStore
    @EnvironmentObject private var liftSession: LiftSessionController

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    /// Comma-joined tokens, per device. The keys and tokens are shared with Android.
    @AppStorage("noop.fitness.hiddenSections") private var hiddenSections = ""
    @AppStorage("noop.fitness.templatePins") private var templatePins = ""

    @State private var rows: [WorkoutRow] = []
    @State private var cardio = FitnessCardio()
    /// Raw-heart-rate reads already done, by workout, so a refresh does not repeat them.
    @State private var cardioCache: [String: FitnessCardio.Workout] = [:]
    @State private var strengthSets: [FitnessOverview.StrengthSet] = []
    @State private var templates: [FitnessTemplate] = []
    @State private var wheelMetric = WheelMetric.volume

    @State private var showStartSport = false
    @State private var showCardioPicker = false
    @State private var manualSheet = false
    @State private var editingProgram: FitnessProgramTarget?
    @State private var importingProgram = false
    @State private var sheet: FitnessSheet?

    private var today: String { Repository.localDayKey(Date()) }
    private var units: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }
    private var hidden: [String] { hiddenSections.split(separator: ",").map(String.init) }
    private var pins: [String] { templatePins.split(separator: ",").map(String.init) }

    var body: some View {
        ScreenScaffold(title: "Fitness",
                       subtitle: "Last 30 days",
                       onRefresh: { await repo.refresh(); await load() },
                       topBackground: AnyView(FitnessStyle.page),
                       horizontalPadding: FitnessStyle.pagePadding,
                       trailing: { addMenu }) {
            VStack(alignment: .leading, spacing: FitnessStyle.cardGap) {
                calendarCard
                activityCard
                strainCard
                if !hidden.contains(FitnessSection.cardio.rawValue) { cardioSection }
                if !hidden.contains(FitnessSection.strength.rawValue) { strengthSection }
                if !hidden.contains(FitnessSection.templates.rawValue) { templatesSection }
                Rectangle()
                    .fill(FitnessStyle.divider)
                    .frame(height: 1)
                    .padding(.vertical, NoopMetrics.space6)
                    .accessibilityHidden(true)
                editButton
            }
        }
        .task(id: "\(repo.refreshSeq)-\(liftSession.savedSessions)") { await load() }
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
        .sheet(item: $editingProgram) { target in
            LiftProgramEditorSheet(program: target.program) { await load() }
        }
        .sheet(isPresented: $importingProgram) {
            LiftProgramImportSheet { await load() }
        }
        .sheet(item: $sheet) { which in
            NavigationStack {
                sheetContent(which)
                    .toolbar {
                        if which != .pins {
                            ToolbarItem(placement: .topBarTrailing) { Button("Done") { sheet = nil } }
                        }
                    }
            }
        }
    }

    @ViewBuilder private func sheetContent(_ which: FitnessSheet) -> some View {
        switch which {
        case .settings: SettingsView()
        case .liftLog: LiftLogView()
        case .pins: FitnessPinsView(templates: templates, pinned: pins) { templatePins = $0.joined(separator: ",") }
        case .sections: FitnessSectionsView(hidden: $hiddenSections)
        case .load:
            ScrollView { TrainingLoadCard(days: repo.days).padding(FitnessStyle.pagePadding) }
                .background(FitnessStyle.page)
        }
    }

    // MARK: - Header

    private var addMenu: some View {
        Menu {
            Button { showStartSport = true } label: { Label("Start workout", systemImage: "figure.strengthtraining.traditional") }
            Button { manualSheet = true } label: { Label("Log activity", systemImage: "figure.walk") }
            Section("Create routine") {
                programButtons
                Button { showCardioPicker = true } label: { Label("Cardio routine", systemImage: "figure.run") }
            }
            Section {
                NavigationLink(value: TabRoute.workouts) { Label("Workout history", systemImage: "calendar.badge.clock") }
                Button { sheet = .settings } label: { Label("Fitness Settings", systemImage: "gearshape.fill") }
            }
        } label: {
            Image(systemName: "plus").fitnessControl(outlined: true)
        }
        .accessibilityLabel("Add")
    }

    /// The Lift Log's two ways to make a program.
    @ViewBuilder private var programButtons: some View {
        Button { editingProgram = FitnessProgramTarget(program: nil) } label: { Label("New program", systemImage: "plus") }
        Button { importingProgram = true } label: { Label("Import", systemImage: "tablecells") }
    }

    // MARK: - Shared pieces

    private func cardTitle(_ title: LocalizedStringKey, symbol: String, trailing: String? = "arrow.right") -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(StrandFont.footnote.weight(.semibold))
                .foregroundStyle(FitnessStyle.textTertiary)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(title)
                .font(StrandFont.subhead.weight(.medium))
                .foregroundStyle(FitnessStyle.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let trailing {
                Image(systemName: trailing)
                    .font(StrandFont.footnote.weight(.medium))
                    .foregroundStyle(FitnessStyle.textTertiary)
                    .accessibilityHidden(true)
            }
        }
    }

    private func sectionTitle<T: View>(_ title: LocalizedStringKey, @ViewBuilder trailing: () -> T) -> some View {
        HStack(spacing: FitnessStyle.cardGap) {
            Text(title)
                .font(StrandFont.headline)
                .foregroundStyle(FitnessStyle.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.top, FitnessStyle.sectionGap - FitnessStyle.cardGap)
        .padding(.bottom, NoopMetrics.space1)
    }

    private func big(_ text: String, color: Color = FitnessStyle.textPrimary) -> some View {
        Text(verbatim: text)
            .font(StrandFont.number(24))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func status(_ text: String, color: Color) -> some View {
        Text(verbatim: text)
            .font(StrandFont.subhead.weight(.medium))
            .foregroundStyle(color)
            .lineLimit(2)
    }

    /// What a card says in place of its figure: what it still needs.
    private func waiting(_ text: String) -> some View {
        Text(verbatim: text)
            .font(StrandFont.footnote)
            .foregroundStyle(FitnessStyle.textTertiary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A short card with its figure at the lower left and its chart on the right.
    private func figureAndChart<F: View, C: View>(_ title: LocalizedStringKey, symbol: String,
                                                  @ViewBuilder figure: () -> F, @ViewBuilder chart: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            cardTitle(title, symbol: symbol)
            HStack(alignment: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 0, content: figure)
                    .frame(maxWidth: .infinity, alignment: .leading)
                chart()
                    .frame(maxWidth: .infinity)
                    .frame(height: 82)
                    .accessibilityHidden(true)
            }
        }
        .fitnessCard()
        .accessibilityElement(children: .combine)
    }

    // MARK: - Calendar

    private var activities: [FitnessDayStrip.Activity] {
        rows.map {
            FitnessDayStrip.Activity(dayKey: Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.startTs))),
                                     durationS: Int(($0.durationS ?? Double($0.endTs - $0.startTs)).rounded()),
                                     strain: $0.strain, energyKcal: $0.energyKcal)
        }
    }

    private var calendarCard: some View {
        let calendar = Calendar.current
        let counts = Dictionary(grouping: activities, by: \.dayKey).mapValues(\.count)
        let first = calendar.firstWeekday - 1
        let months = FitnessOverview.months(today: today, counts: counts, firstWeekday: first)
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let letters = (0..<7).map { symbols[($0 + first) % 7] }
        return NavigationLink(value: TabRoute.workouts) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(months.enumerated()), id: \.offset) { _, month in monthGrid(month, letters: letters) }
                }
                HStack(spacing: NoopMetrics.space3) {
                    legend(FitnessStyle.one, "1 activity")
                    legend(FitnessStyle.two, "2 activities")
                    legend(FitnessStyle.many, "3+ activities")
                }
            }
            .fitnessCard()
        }
        .tapButtonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(verbatim: months.map { month in
            let active = month.cells.filter { (counts[$0.key] ?? 0) > 0 }.count
            return "\(monthTitle(month)): " + String(localized: "\(active) active days")
        }.joined(separator: ". ")))
    }

    private func monthTitle(_ month: FitnessOverview.Month) -> String {
        let parts = DateComponents(year: month.year, month: month.month, day: 1)
        guard let date = Calendar(identifier: .gregorian).date(from: parts) else { return "" }
        return date.formatted(.dateTime.month(.abbreviated).year())
    }

    private func monthGrid(_ month: FitnessOverview.Month, letters: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: monthTitle(month))
                .font(StrandFont.footnote.weight(.medium))
                .foregroundStyle(FitnessStyle.textSecondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                ForEach(Array(letters.enumerated()), id: \.offset) { _, letter in
                    Text(verbatim: letter)
                        .font(StrandFont.number(10, weight: .medium))
                        .foregroundStyle(FitnessStyle.restDay)
                        .frame(height: 20)
                }
                ForEach(Array(month.cells.enumerated()), id: \.offset) { _, cell in
                    FitnessDayCell(color: color(of: cell.mark),
                                   isLit: cell.mark == .one || cell.mark == .two || cell.mark == .many,
                                   isToday: cell.isToday)
                        .frame(height: 17)
                }
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func color(of mark: FitnessOverview.DayMark) -> Color {
        switch mark {
        case .outside: return FitnessStyle.outsideDay
        case .rest: return FitnessStyle.restDay
        case .one: return FitnessStyle.one
        case .two: return FitnessStyle.two
        case .many: return FitnessStyle.many
        case .future: return FitnessStyle.futureDay
        }
    }

    private func legend(_ color: Color, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: NoopMetrics.space1) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(label).font(StrandFont.caption).foregroundStyle(FitnessStyle.textTertiary).lineLimit(1)
        }
    }

    // MARK: - Activity

    private var activityCard: some View {
        let summary = FitnessOverview.activitySummary(activities, today: today)
        return NavigationLink(value: TabRoute.workouts) {
            VStack(alignment: .leading, spacing: 0) {
                cardTitle("Activity Summary", symbol: "chart.bar.fill")
                if let summary { activityContent(summary) }
            }
            .fitnessCard()
            .accessibilityElement(children: .combine)
        }
        .tapButtonStyle(.plain)
    }

    private func activityContent(_ s: FitnessOverview.ActivitySummary) -> some View {
        let last = FitnessOverview.windowDays - 1
        let peak = max(s.totalS, s.previousCumulativeS.last ?? 0)
        let hours = max(1, (peak + 3599) / 3600)
        let start = date(s.startKey), end = date(s.endKey)
        let middle = Calendar.current.date(byAdding: .day, value: last / 2, to: start) ?? start
        let axisWidth = NoopMetrics.space6
        return VStack(alignment: .leading, spacing: 0) {
            big(durationLabel(s.totalS)).padding(.top, NoopMetrics.space2)
            HStack(spacing: NoopMetrics.space2) {
                Text(verbatim: rangeLabel(start, end))
                    .font(StrandFont.subhead)
                    .foregroundStyle(FitnessStyle.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if let change = s.changeS { changeChip(change) }
            }
            HStack(alignment: .top, spacing: 0) {
                FitnessTotalChart(current: s.cumulativeS.map(Double.init), previous: s.previousCumulativeS.map(Double.init),
                                  top: Double(hours * 3600), active: s.activeDays)
                VStack(alignment: .trailing) {
                    axisLabel("\(hours)")
                    Spacer(minLength: 0)
                    axisLabel("0")
                }
                .frame(width: axisWidth, alignment: .trailing)
            }
            .frame(height: 104)
            .padding(.top, NoopMetrics.space3)
            .accessibilityHidden(true)
            VStack(spacing: NoopMetrics.space1) {
                FitnessTicks(count: FitnessOverview.windowDays, marked: [0, last / 2, last])
                HStack {
                    axisLabel(dayLabel(start))
                    Spacer(minLength: 0)
                    axisLabel(dayLabel(middle))
                    Spacer(minLength: 0)
                    axisLabel(dayLabel(end))
                }
            }
            .padding(.top, NoopMetrics.space3)
            .padding(.trailing, axisWidth)
            .accessibilityHidden(true)
        }
    }

    private func axisLabel(_ text: String) -> some View {
        Text(verbatim: text).font(StrandFont.captionNumber).foregroundStyle(FitnessStyle.textTertiary).lineLimit(1)
    }

    /// The change from the 30 days before, as a round arrow and a length of time.
    private func changeChip(_ change: Int) -> some View {
        let length = durationLabel(abs(change))
        return HStack(spacing: NoopMetrics.space1) {
            Image(systemName: change < 0 ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                .font(StrandFont.footnote)
                .foregroundStyle(FitnessStyle.textTertiary)
            Text(verbatim: length)
                .font(StrandFont.number(15))
                .foregroundStyle(FitnessStyle.textPrimary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(change < 0 ? Text("\(length) less than the 30 days before")
                                       : Text("\(length) more than the 30 days before"))
    }

    // MARK: - Strain

    private var strainCard: some View {
        let days = repo.days.compactMap { d -> FitnessOverview.StrainDay? in
            guard let strain = d.strain, let band = CoupledView.optimalStrainRange(recovery: d.recovery) else { return nil }
            return FitnessOverview.StrainDay(day: d.day, strain: UnitFormatter.effortValue(strain, scale: .whoop),
                                             targetLow: Double(band.lowerBound), targetHigh: Double(band.upperBound))
        }
        let result = FitnessOverview.strainPerformance(days, today: today)
        return NavigationLink(value: TabRoute.coupled) {
            if let result {
                let tint = color(of: result.latest)
                figureAndChart("Strain Performance", symbol: "target") {
                    switch result.latest {
                    case .within:
                        big(String(localized: "On target"), color: tint)
                    case .above:
                        big("\(result.percent)%")
                        status(String(localized: "Above target"), color: tint)
                    case .below:
                        big("\(result.percent)%")
                        status(String(localized: "Below target"), color: tint)
                    }
                } chart: {
                    FitnessBandChart(points: result.points.map {
                        .init(x: Double($0.index) / Double(FitnessOverview.windowDays - 1), position: $0.position)
                    }, dot: tint)
                }
            } else {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    cardTitle("Strain Performance", symbol: "target")
                    waiting(String(localized: "Needs a day with both a recovery score and Effort."))
                }
                .fitnessCard()
            }
        }
        .tapButtonStyle(.plain)
    }

    private func color(of against: FitnessOverview.Against) -> Color {
        switch against {
        case .above: return FitnessStyle.above
        case .within: return FitnessStyle.within
        case .below: return FitnessStyle.below
        }
    }

    // MARK: - Cardio

    @ViewBuilder private var cardioSection: some View {
        sectionTitle("Cardio") { EmptyView() }
        cardioLoadCard
        HStack(spacing: FitnessStyle.cardGap) {
            focusCard
            recoveryCard
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var cardioLoadCard: some View {
        let load = TrainingLoadEngine.evaluate(days: repo.days.map { .init(day: $0.day, load: $0.strain) })
        let points = load.points.suffix(FitnessOverview.windowDays)
        return Button { sheet = .load } label: {
            if load.isAvailable, let latest = points.last {
                figureAndChart("Cardio Load", symbol: "figure.run") {
                    big(String(format: "%.1f", locale: .current, latest.acuteLoad))
                    switch FitnessOverview.loadAgainstUsual(acute: latest.acuteLoad, chronic: latest.chronicLoad) {
                    case .above: status(String(localized: "Above your usual"), color: FitnessStyle.pink)
                    case .within: status(String(localized: "Around your usual"), color: FitnessStyle.within)
                    case .below: status(String(localized: "Below your usual"), color: FitnessStyle.below)
                    case nil: EmptyView()
                    }
                } chart: {
                    FitnessTrendLine(values: points.map(\.acuteLoad), usual: points.map(\.chronicLoad),
                                     color: FitnessStyle.purple, dot: FitnessStyle.pink, fade: false)
                }
            } else {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    cardTitle("Cardio Load", symbol: "figure.run")
                    waiting(String(localized: "Needs \(TrainingLoadEngine.Configuration.standard.minimumDays) days in a row with Effort. \(load.contiguousDays) so far."))
                }
                .fitnessCard()
            }
        }
        .tapButtonStyle(.plain)
    }

    private var focusCard: some View {
        let focus = FitnessOverview.cardioFocus(zoneMinutes: cardio.zoneMinutes)
        return NavigationLink(value: TabRoute.workouts) {
            VStack(alignment: .leading, spacing: 0) {
                cardTitle("Cardio Focus", symbol: "square.3.layers.3d")
                if let top = focus.first {
                    big(name(of: top.focus)).padding(.top, NoopMetrics.space1)
                    status("\(top.percent)%", color: FitnessStyle.teal)
                } else {
                    waiting(String(localized: "No time in heart-rate zones yet.")).padding(.top, NoopMetrics.space2)
                }
                Spacer(minLength: NoopMetrics.space4)
                FitnessFocusBars(shares: focus.isEmpty ? [0, 0, 0] : focus.map(\.share)).accessibilityHidden(true)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .fitnessCard()
            .accessibilityElement(children: .combine)
        }
        .tapButtonStyle(.plain)
    }

    private func name(of focus: FitnessOverview.Focus) -> String {
        switch focus {
        case .lowAerobic: return String(localized: "Low Aerobic")
        case .highAerobic: return String(localized: "High Aerobic")
        case .anaerobic: return String(localized: "Anaerobic")
        }
    }

    private var recoveryCard: some View {
        NavigationLink(value: TabRoute.workouts) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    cardTitle("HRR", symbol: "heart.fill")
                    if let latest = cardio.recovery.last {
                        big("\(latest) bpm").padding(.top, NoopMetrics.space1)
                        status(recoveryStanding, color: FitnessStyle.purple)
                    } else {
                        waiting(String(localized: "Needs a hard workout with heart rate recorded for a minute after it."))
                            .padding(.vertical, NoopMetrics.space2)
                    }
                }
                .padding([.horizontal, .top], FitnessStyle.cardPadding)
                Spacer(minLength: 0)
                if !cardio.recovery.isEmpty {
                    FitnessTrendLine(values: cardio.recovery.map(Double.init), color: FitnessStyle.purple,
                                     dot: FitnessStyle.purple, bleed: true)
                        .frame(height: 62)
                        .padding(.trailing, 14)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .fitnessCard(padding: 0)
            .accessibilityElement(children: .combine)
        }
        .tapButtonStyle(.plain)
    }

    private var recoveryStanding: String {
        switch FitnessOverview.recoveryAgainstUsual(cardio.recovery) {
        case .above: return String(localized: "Above average")
        case .within: return String(localized: "Average")
        case .below: return String(localized: "Below average")
        case nil: return String(localized: "First reading")
        }
    }

    // MARK: - Strength

    @ViewBuilder private var strengthSection: some View {
        sectionTitle("Strength") { EmptyView() }
        wheelCard
        progressionCard
    }

    private var wheelCard: some View {
        let regions = FitnessOverview.regionStats(strengthSets)
        let levels = FitnessOverview.ringLevels(regions.map(wheelMetric.value))
        return VStack(alignment: .leading, spacing: 0) {
            Menu {
                Picker("Choose a metric", selection: $wheelMetric) {
                    ForEach(WheelMetric.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
            } label: {
                cardTitle(wheelMetric.title, symbol: wheelMetric.symbol, trailing: "chevron.up.chevron.down")
                    .contentShape(Rectangle())
            }
            .accessibilityHint("Choose a metric")
            FitnessWheel(sectors: zip(regions, levels).map { stat, level in
                .init(level: level, value: wheelValue(stat), name: name(of: stat.region))
            })
            if regions.allSatisfy({ $0.sets == 0 }) {
                waiting(String(localized: "No strength sessions in the last 30 days."))
            }
        }
        .fitnessCard()
    }

    private func wheelValue(_ stat: FitnessOverview.RegionStat) -> String {
        switch wheelMetric {
        case .volume: return volumeLabel(stat.volumeKg)
        case .frequency: return String(localized: "\(stat.sessions) sessions")
        case .load:
            if stat.sets == stat.sets.rounded() { return String(localized: "\(Int(stat.sets)) sets") }
            return String(localized: "\(String(format: "%.1f", locale: .current, stat.sets)) sets")
        }
    }

    private func name(of region: FitnessOverview.BodyRegion) -> String {
        switch region {
        case .chest: return String(localized: "Chest")
        case .back: return String(localized: "Back (body)")
        case .legs: return String(localized: "Legs")
        case .shoulders: return String(localized: "Shoulders")
        case .core: return String(localized: "Core")
        case .arms: return String(localized: "Arms")
        }
    }

    private var progressionCard: some View {
        let found = FitnessOverview.progression(strengthSets)
        return Button { sheet = .liftLog } label: {
            VStack(alignment: .leading, spacing: 0) {
                cardTitle("Strength Progression", symbol: "chart.line.uptrend.xyaxis")
                if found.isEmpty {
                    waiting(String(localized: "Train an exercise in two sessions within 30 days to see it here."))
                        .padding(.top, NoopMetrics.space3)
                }
                ForEach(Array(found.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Rectangle().fill(FitnessStyle.divider).frame(height: 1) }
                    HStack(spacing: NoopMetrics.space2) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: row.exercise)
                                .font(StrandFont.subhead.weight(.semibold))
                                .foregroundStyle(FitnessStyle.textPrimary)
                                .lineLimit(1)
                            Text("\(row.sessions) sessions")
                                .font(StrandFont.footnote)
                                .foregroundStyle(FitnessStyle.textSecondary)
                        }
                        Spacer(minLength: 0)
                        FitnessTrendLine(values: row.values, color: FitnessStyle.stepStart, dot: FitnessStyle.stepEnd)
                            .frame(width: 100, height: 46)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 64)
                }
            }
            .fitnessCard()
            .accessibilityElement(children: .combine)
        }
        .tapButtonStyle(.plain)
    }

    // MARK: - Templates

    @ViewBuilder private var templatesSection: some View {
        sectionTitle("Workout Templates") {
            Menu {
                Button { sheet = .pins } label: { Label("Edit pins", systemImage: "pin") }
                Button { sheet = .liftLog } label: { Label("Lift Log", systemImage: "list.bullet.rectangle") }
            } label: {
                Image(systemName: "ellipsis").fitnessControl(outlined: false)
            }
            .accessibilityLabel("More")
            Menu { programButtons } label: {
                Image(systemName: "plus").fitnessControl(outlined: false)
            }
            .accessibilityLabel("Add routine")
        }
        if templates.isEmpty {
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                Text("No workout templates yet")
                    .font(StrandFont.subhead.weight(.semibold))
                    .foregroundStyle(FitnessStyle.textPrimary)
                waiting(String(localized: "Once a routine is added, it will show up here."))
            }
            .fitnessCard()
        } else {
            let ids = FitnessOverview.visibleTemplates(templates.map(\.id), pinned: pins)
            let shown = ids.compactMap { id in templates.first { $0.id == id } }
            let more = templates.count - shown.count
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: FitnessStyle.cardGap), count: 2),
                      spacing: FitnessStyle.cardGap) {
                ForEach(shown) { templateTile($0) }
                if more > 0 {
                    Button { sheet = .liftLog } label: {
                        Text("See \(more) more")
                            .font(StrandFont.subhead.weight(.medium))
                            .foregroundStyle(FitnessStyle.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: FitnessStyle.tileHeight)
                            .background(FitnessStyle.controlFill, in: RoundedRectangle(cornerRadius: FitnessStyle.cardRadius, style: .continuous))
                    }
                    .tapButtonStyle(.plain)
                }
            }
        }
    }

    private func templateTile(_ template: FitnessTemplate) -> some View {
        Menu {
            Button { Task { await liftSession.start(program: template.program, repo: repo) } } label: {
                Label(liftSession.isActive ? LocalizedStringKey("Running") : LocalizedStringKey("Start"), systemImage: "play.fill")
            }
            Button { editingProgram = FitnessProgramTarget(program: template.program) } label: { Label("Edit", systemImage: "pencil") }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: template.program.name)
                    .font(StrandFont.subhead.weight(.semibold))
                    .foregroundStyle(FitnessStyle.textPrimary)
                    .lineLimit(1)
                Text(verbatim: template.line)
                    .font(StrandFont.footnote)
                    .foregroundStyle(FitnessStyle.textTertiary)
                    .lineLimit(1)
                Spacer(minLength: NoopMetrics.space3)
                if let volume = template.summary.volumeKg {
                    FitnessFlapNumber(digits: "\(Int(LiftFormat.display(fromKilograms: volume, system: units).rounded()))",
                                      unit: LiftFormat.weightUnit(units))
                } else {
                    waiting(String(localized: "No weights planned"))
                }
            }
            .frame(minHeight: FitnessStyle.tileHeight - FitnessStyle.cardPadding * 2, alignment: .top)
            .fitnessCard()
        }
    }

    private var editButton: some View {
        Button { sheet = .sections } label: {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            Text("Edit Fitness")
                .font(StrandFont.subhead.weight(.semibold))
                .foregroundStyle(FitnessStyle.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 47)
                .background(FitnessStyle.card, in: shape)
                .overlay { shape.strokeBorder(FitnessStyle.border) }
        }
        .tapButtonStyle(.plain)
    }

    // MARK: - Labels

    /// Noon on a day key, so no time-zone shift can move its label to a neighbouring day.
    private func date(_ key: String) -> Date {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return Date() }
        let parts = DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)
        return Calendar(identifier: .gregorian).date(from: parts) ?? Date()
    }

    private func dayLabel(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }

    private func rangeLabel(_ start: Date, _ end: Date) -> String {
        let sameYear = Calendar.current.isDate(start, equalTo: end, toGranularity: .year)
        let full = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        return (sameYear ? dayLabel(start) : start.formatted(full)) + " – " + end.formatted(full)
    }

    private func durationLabel(_ seconds: Int) -> String {
        let minutes = Int((Double(seconds) / 60).rounded())
        return minutes >= 60 ? String(localized: "\(minutes / 60)h \(minutes % 60)m") : String(localized: "\(minutes)m")
    }

    /// "690 kg", "2.01K kg": whole units up to a thousand, then thousands to two decimals.
    private func volumeLabel(_ kg: Double) -> String {
        let v = LiftFormat.display(fromKilograms: kg, system: units)
        let unit = LiftFormat.weightUnit(units)
        return v >= 1000 ? "\(String(format: "%.2f", locale: .current, v / 1000))K \(unit)" : "\(Int(v.rounded())) \(unit)"
    }

    // MARK: - Load

    private func load() async {
        // Two windows back for the activity comparison; the calendar's earlier month always fits in them.
        rows = await repo.workoutRows(days: FitnessOverview.windowDays * 2 + 2)
        await loadStrength()
        await loadCardio()
    }

    private func loadStrength() async {
        guard let store = await repo.storeHandle() else { return }
        var built: [FitnessTemplate] = []
        for program in (try? await store.liftPrograms(deviceId: repo.deviceId)) ?? [] {
            let items = (try? await store.liftProgramItems(programId: program.id)) ?? []
            built.append(FitnessTemplate(program: program, summary: FitnessOverview.templateSummary(items.map {
                .init(sets: $0.targetSets, reps: $0.targetRepsLow, weightKg: $0.targetWeightKg)
            })))
        }
        templates = built
        let from = Calendar.current.date(byAdding: .day, value: 1 - FitnessOverview.windowDays,
                                         to: Calendar.current.startOfDay(for: Date())) ?? Date()
        let sessions = (try? await store.liftSessions(deviceId: repo.deviceId, fromTs: Int(from.timeIntervalSince1970),
                                                      toTs: Int(Date().timeIntervalSince1970))) ?? []
        var sets: [FitnessOverview.StrengthSet] = []
        for session in sessions where session.endTs != nil {
            for s in (try? await store.liftSets(sessionId: session.id)) ?? [] {
                sets.append(.init(sessionId: session.id, sessionTs: session.startTs, exercise: s.exercise, isWarmup: s.isWarmup,
                                  weightKg: s.weightKg, reps: s.reps, primary: s.primaryMuscle, secondary: s.secondaryMuscles))
            }
        }
        strengthSets = sets
    }

    /// Minutes per zone and one-minute recovery for each workout of the window. Zone minutes come from the
    /// row when its source supplied them, else from the strap's own samples.
    private func loadCardio() async {
        let day = today
        let recent = rows.filter { row in
            let key = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(row.startTs)))
            guard let back = FitnessDayStrip.distance(from: key, to: day) else { return false }
            return back >= 0 && back < FitnessOverview.windowDays
        }.sorted { $0.startTs < $1.startTs }
        // A workout older than two days has had its heart rate synced, so its reading will not change.
        let settled = Int(Date().timeIntervalSince1970) - 2 * 86_400
        var cache: [String: FitnessCardio.Workout] = [:]
        var found: [FitnessCardio.Workout] = []
        for row in recent {
            if Task.isCancelled { return }
            let key = "\(row.startTs)|\(row.endTs)|\(row.source)|\(profile.hrMax)"
            var reading = cardioCache[key]
            if reading == nil {
                let minutes = (row.durationS ?? Double(row.endTs - row.startTs)) / 60
                var zones = WorkoutZones.percents(row.zonesJSON)?.map { $0 / 100 * minutes }
                if zones == nil {
                    zones = await repo.workoutZoneMinutes(from: row.startTs, to: row.endTs, zoneSet: profile.hrZoneSet,
                                                          source: row.source)
                }
                let recovery = await repo.workoutHeartRateRecovery(from: row.startTs, to: row.endTs,
                                                                   maxHR: Double(profile.hrMax), source: row.source)
                reading = FitnessCardio.Workout(zoneMinutes: zones ?? [], recovery: recovery?.after1Minute)
            }
            guard let reading else { continue }
            if row.endTs < settled { cache[key] = reading }
            found.append(reading)
        }
        cardioCache = cache
        var zones = [Double](repeating: 0, count: 5)
        for reading in found {
            for (i, m) in reading.zoneMinutes.prefix(5).enumerated() { zones[i] += m }
        }
        cardio = FitnessCardio(zoneMinutes: zones, recovery: found.compactMap(\.recovery))
    }
}

// MARK: - Model

/// The parts of the page "Edit Fitness" can hide. The raw value is the stored token, shared with Android.
private enum FitnessSection: String, CaseIterable, Identifiable {
    case cardio, strength, templates
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .cardio: return "Cardio"
        case .strength: return "Strength"
        case .templates: return "Workout Templates"
        }
    }
}

private enum FitnessSheet: String, Identifiable {
    case settings, liftLog, pins, sections, load
    var id: String { rawValue }
}

/// What has to be read from raw heart rate: minutes per zone, and one-minute recovery per hard workout.
private struct FitnessCardio {
    struct Workout { let zoneMinutes: [Double]; let recovery: Int? }
    var zoneMinutes: [Double] = []
    var recovery: [Int] = []
}

private struct FitnessTemplate: Identifiable {
    let program: LiftProgramRow
    let summary: FitnessOverview.TemplateSummary
    var id: String { program.id }
    /// "7 exercises, 19 sets".
    var line: String {
        String(localized: "\(summary.exercises) exercises") + ", " + String(localized: "\(summary.sets) sets")
    }
}

private enum WheelMetric: String, CaseIterable, Identifiable {
    case volume, frequency, load
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self {
        case .volume: return "Total Volume"
        case .frequency: return "Workout Frequency"
        case .load: return "Muscular Load"
        }
    }
    var symbol: String {
        switch self {
        case .volume: return "scalemass.fill"
        case .frequency: return "calendar"
        case .load: return "chart.bar.fill"
        }
    }
    func value(_ stat: FitnessOverview.RegionStat) -> Double {
        switch self {
        case .volume: return stat.volumeKg
        case .frequency: return Double(stat.sessions)
        case .load: return stat.sets
        }
    }
}

// MARK: - Sheets

/// Which parts of the page show. Takes effect at once.
private struct FitnessSectionsView: View {
    @Binding var hidden: String

    var body: some View {
        List {
            Section {
                ForEach(FitnessSection.allCases) { section in
                    Toggle(isOn: Binding(get: { !tokens.contains(section.rawValue) }, set: { set(section, shown: $0) })) {
                        Text(section.title).font(StrandFont.body).foregroundStyle(FitnessStyle.textPrimary)
                    }
                }
            } footer: {
                Text("Choose what shows on this page.").font(StrandFont.footnote)
            }
        }
        .navigationTitle("Edit Fitness")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var tokens: [String] { hidden.split(separator: ",").map(String.init) }

    private func set(_ section: FitnessSection, shown: Bool) {
        var next = tokens.filter { $0 != section.rawValue }
        if !shown { next.append(section.rawValue) }
        hidden = next.joined(separator: ",")
    }
}

/// Which templates the page shows. Nothing changes until Save.
private struct FitnessPinsView: View {
    let templates: [FitnessTemplate]
    let onSave: ([String]) -> Void
    @State private var draft: [String]
    @Environment(\.dismiss) private var dismiss

    init(templates: [FitnessTemplate], pinned: [String], onSave: @escaping ([String]) -> Void) {
        self.templates = templates
        self.onSave = onSave
        let known = Set(templates.map(\.id))
        _draft = State(initialValue: pinned.filter { known.contains($0) })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: FitnessStyle.cardGap) {
                if draft.isEmpty {
                    VStack(spacing: NoopMetrics.space1) {
                        Text("No pins").font(StrandFont.headline).foregroundStyle(FitnessStyle.textPrimary)
                        Text("Pin workouts to your Fitness page by tapping on pin")
                            .font(StrandFont.subhead)
                            .foregroundStyle(FitnessStyle.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.vertical, NoopMetrics.space6)
                }
                ForEach(draft, id: \.self) { id in
                    if let t = templates.first(where: { $0.id == id }) {
                        row(t, symbol: "minus.circle.fill", label: Text("Unpin \(t.program.name)")) { draft.removeAll { $0 == id } }
                    }
                }
                let rest = templates.filter { !draft.contains($0.id) }
                if !rest.isEmpty {
                    Rectangle().fill(FitnessStyle.divider).frame(height: 1).padding(.vertical, NoopMetrics.space2)
                    ForEach(rest) { t in
                        row(t, symbol: "pin", label: Text("Pin \(t.program.name)")) { draft.append(t.id) }
                    }
                }
            }
            .padding(FitnessStyle.pagePadding)
        }
        .background(FitnessStyle.page)
        .safeAreaInset(edge: .bottom) {
            Button { onSave(draft); dismiss() } label: {
                Text("Save")
                    .font(StrandFont.headline)
                    .foregroundStyle(FitnessStyle.card)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(FitnessStyle.textPrimary, in: Capsule())
            }
            .tapButtonStyle(.plain)
            .padding(.horizontal, FitnessStyle.pagePadding)
            .padding(.bottom, NoopMetrics.space2)
        }
        .navigationTitle("Edit pins")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ t: FitnessTemplate, symbol: String, label: Text, action: @escaping () -> Void) -> some View {
        Button { withAnimation { action() } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: t.program.name)
                        .font(StrandFont.subhead.weight(.semibold))
                        .foregroundStyle(FitnessStyle.textPrimary)
                        .lineLimit(1)
                    Text(verbatim: t.line).font(StrandFont.footnote).foregroundStyle(FitnessStyle.textTertiary)
                }
                Spacer(minLength: NoopMetrics.space2)
                Image(systemName: symbol).font(StrandFont.headline).foregroundStyle(FitnessStyle.textSecondary)
            }
            .fitnessCard()
        }
        .tapButtonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Starting a workout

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

private struct FitnessProgramTarget: Identifiable {
    let program: LiftProgramRow?
    var id: String { program?.id ?? "new" }
}

#endif
