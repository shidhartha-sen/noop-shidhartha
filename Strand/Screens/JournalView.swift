import SwiftUI
import StrandDesign

/// The Journal page: one day's journal at a time, laid out like a daily checklist. A week strip on
/// top marks the days that have entries and picks the day; under it, every journal item is a card
/// with a three-way answer (No · unanswered · Yes) or, for a number, its value and an arrow to set
/// it; "Copy entries from yesterday" fills the day's yes/no answers from the day before.
///
/// Reads and writes exactly what `JournalLogCard` does (the same catalog store, the same
/// `Repository` journal calls under the native "noop-journal" device id, the same wake-day
/// attribution and the same Tomorrow-to-6-days-ago window), so the two are two views of one journal.
/// Editing the list (rename, regroup, add, hide) reuses `JournalLogCard`'s edit mode.
struct JournalView: View {
    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var router: NavRouter
    @StateObject private var catalog = JournalCatalogStore()
    /// Off when the page was opened from Insights, so it does not link straight back.
    var showsInsightsLink = true

    /// The selected day as days back from today (-1 = tomorrow), the same convention as the card.
    @State private var dayOffset = 0
    @State private var answers: [String: Bool] = [:]
    @State private var numeric: [String: Double] = [:]
    /// Days in the shown week that carry at least one native entry (the strip's check marks).
    @State private var loggedDays: Set<String> = []
    @State private var importedQuestions: [String] = []
    @State private var editing = false
    /// The numeric item whose value is being set (drives the entry sheet).
    @State private var numericItem: JournalCatalogItem?

    /// The answerable window (#656): tomorrow back to 6 days ago. Older days are not backfilled,
    /// because journal answers feed the correlation engine.
    private static let allowedOffsets = -1...6

    private var calendar: Calendar { .current }

    private func date(forOffset offset: Int) -> Date {
        calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: Date())) ?? Date()
    }

    private func dayKey(_ offset: Int) -> String { Repository.localDayKey(date(forOffset: offset)) }

    private func offset(for date: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                to: calendar.startOfDay(for: Date())).day ?? 0
    }

    /// The seven days of the selected day's week, starting on the locale's first weekday.
    private var weekDays: [Date] {
        let selected = date(forOffset: dayOffset)
        let start = calendar.dateInterval(of: .weekOfYear, for: selected)?.start ?? selected
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        ScreenScaffold(title: "Journal",
                       subtitle: LocalizedStringKey(stringLiteral: monthTitle),
                       topBackground: liquidScaffoldSky(),
                       trailing: { if showsInsightsLink { insightsLink } }) {
            if editing {
                JournalLogCard(importedQuestions: importedQuestions,
                               answers: answers,
                               numericAnswers: numeric,
                               dayOffset: $dayOffset,
                               catalog: catalog,
                               startEditing: true,
                               onDone: { editing = false },
                               onChanged: { Task { await load() } })
            } else {
                weekStrip
                entriesHeader
                ForEach(JournalGroup.displayOrder, id: \.self) { group in
                    section(group)
                }
                copyFromYesterdayButton
                editButton
            }
        }
        .task(id: dayOffset) { await load() }
        // A deep link from the Today journal widget lands on the day it was tapped for, whether the page
        // is opening now or is already up as a tab.
        .onAppear { consumePendingDay() }
        .onChangeCompat(of: router.pendingJournalDayOffset) { _ in consumePendingDay() }
        .sheet(item: $numericItem) { item in
            JournalNumericSheet(item: item, label: JournalItemStyle.label(for: item),
                                current: numeric[item.canonical]) { value in
                Task {
                    if let value {
                        await repo.saveJournalNumeric(day: dayKey(dayOffset), question: item.canonical, value: value)
                    } else {
                        await repo.clearJournalAnswer(day: dayKey(dayOffset), question: item.canonical)
                    }
                    await load()
                }
            }
        }
    }

    private func consumePendingDay() {
        guard let day = router.pendingJournalDayOffset else { return }
        dayOffset = min(max(day, Self.allowedOffsets.lowerBound), Self.allowedOffsets.upperBound)
        router.pendingJournalDayOffset = nil
    }

    private var monthTitle: String {
        date(forOffset: dayOffset).formatted(.dateTime.month(.abbreviated).year())
    }

    // MARK: - Header

    @ViewBuilder private var insightsLink: some View {
        NavigationLink {
            InsightsView()
        } label: {
            Label("Insights", systemImage: "sparkles")
                .font(StrandFont.subhead.weight(.semibold))
                .foregroundStyle(StrandPalette.textPrimary)
                .padding(.horizontal, NoopMetrics.space4)
                .frame(height: 40)
                .contentShape(Capsule())
        }
        .tapButtonStyle(.plain)
        .nativeLiquidGlassPanel(Capsule())
    }

    // MARK: - Week strip

    private var weekStrip: some View {
        let days = weekDays
        return VStack(spacing: NoopMetrics.space2) {
            HStack(spacing: 0) {
                weekArrow(back: true, days: days)
                ForEach(days, id: \.self) { day in
                    dayColumn(day)
                }
                weekArrow(back: false, days: days)
            }
        }
    }

    /// A chevron to the previous or next week, shown only when that week holds an answerable day.
    @ViewBuilder private func weekArrow(back: Bool, days: [Date]) -> some View {
        let edge = back ? days.first : days.last
        let target = edge.flatMap { calendar.date(byAdding: .day, value: back ? -1 : 1, to: $0) }
        let targetOffset = target.map(offset(for:))
        let enabled = targetOffset.map { Self.allowedOffsets.contains($0) } ?? false
        Button {
            if let targetOffset, enabled { dayOffset = targetOffset }
        } label: {
            Image(systemName: back ? "chevron.left" : "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? StrandPalette.textSecondary : StrandPalette.textTertiary.opacity(0.3))
                .frame(width: 22, height: 64)
                .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(back ? "Previous week" : "Next week")
    }

    private func dayColumn(_ day: Date) -> some View {
        let off = offset(for: day)
        let allowed = Self.allowedOffsets.contains(off)
        let selected = off == dayOffset
        let logged = loggedDays.contains(Repository.localDayKey(day))
        return Button {
            if allowed { dayOffset = off }
        } label: {
            VStack(spacing: NoopMetrics.space2) {
                Text(day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
                Text(day.formatted(.dateTime.day()))
                    .font(StrandFont.subhead.weight(.semibold))
                    .foregroundStyle(selected ? StrandPalette.accent : StrandPalette.textPrimary)
                ZStack {
                    if logged {
                        Circle().fill(StrandPalette.accent)
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(StrandPalette.surfaceBase)
                    } else {
                        Circle().strokeBorder(StrandPalette.hairline, lineWidth: 1.5)
                    }
                }
                .frame(width: 26, height: 26)
            }
            .padding(.vertical, NoopMetrics.space2)
            .frame(maxWidth: .infinity)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(StrandPalette.surfaceInset)
                }
            }
            .opacity(allowed ? 1 : 0.4)
            .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
        .disabled(!allowed)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Entries

    private var entriesHeader: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space1) {
            Text(entriesTitle)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
            Text("Answers are about the night and day leading into this morning, so logged and imported days line up. They feed your insights.")
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var entriesTitle: LocalizedStringKey {
        switch dayOffset {
        case -1: return "Tomorrow's Entries"
        case 0: return "Today's Entries"
        case 1: return "Yesterday's Entries"
        default:
            return "Entries for \(date(forOffset: dayOffset).formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))"
        }
    }

    private func items(in group: JournalGroup) -> [JournalCatalogItem] {
        catalog.resolvedItems(imported: importedQuestions)
            .filter { $0.group == group }
            .sorted { ($0.sortIndex, $0.display) < ($1.sortIndex, $1.display) }
    }

    @ViewBuilder private func section(_ group: JournalGroup) -> some View {
        let groupItems = items(in: group)
        if !groupItems.isEmpty {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text(verbatim: group.title)
                    .font(StrandFont.subhead.weight(.semibold))
                    .foregroundStyle(StrandPalette.textSecondary)
                ForEach(groupItems) { item in
                    entryRow(item)
                }
            }
        }
    }

    private func entryRow(_ item: JournalCatalogItem) -> some View {
        HStack(spacing: NoopMetrics.space3) {
            Text(verbatim: JournalItemStyle.emoji(for: item))
                .font(.system(size: 22))
                .frame(width: 30)
                .accessibilityHidden(true)
            Text(verbatim: JournalItemStyle.label(for: item))
                .font(StrandFont.rounded(17, weight: .semibold))
                .foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(2)
            Spacer(minLength: NoopMetrics.space2)
            if item.kind.isNumeric {
                numericControl(item)
            } else {
                JournalTriStateControl(value: answers[item.canonical]) { newValue in
                    Task {
                        if let newValue {
                            await repo.saveJournalAnswer(day: dayKey(dayOffset), question: item.canonical,
                                                         answeredYes: newValue)
                        } else {
                            await repo.clearJournalAnswer(day: dayKey(dayOffset), question: item.canonical)
                        }
                        await load()
                    }
                }
            }
        }
        .padding(.horizontal, NoopMetrics.space4)
        .padding(.vertical, NoopMetrics.space3)
        .frame(minHeight: 64)
        .background(StrandPalette.cardFlat, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(StrandPalette.hairline, lineWidth: 1))
    }

    private func numericControl(_ item: JournalCatalogItem) -> some View {
        let value = numeric[item.canonical]
        let unit = item.kind.unitLabel ?? ""
        let valueText = value.map(JournalItemStyle.format) ?? "–"
        return Button {
            numericItem = item
        } label: {
            HStack(spacing: NoopMetrics.space3) {
                Text(verbatim: unit.isEmpty ? valueText : "\(valueText) \(unit)")
                    .font(StrandFont.body)
                    .foregroundStyle(value == nil ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                Image(systemName: "arrow.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(StrandPalette.textSecondary)
                    .frame(width: 44, height: 40)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(StrandPalette.hairline, lineWidth: 1))
            }
            .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
        .accessibilityLabel(numericSpoken(item, valueText: valueText, unit: unit))
    }

    /// What VoiceOver reads for a numeric row: the item, then its value and unit.
    private func numericSpoken(_ item: JournalCatalogItem, valueText: String, unit: String) -> Text {
        let spoken = [JournalItemStyle.label(for: item), valueText, unit].filter { !$0.isEmpty }
        return Text(verbatim: spoken.joined(separator: " "))
    }

    // MARK: - Actions

    private var copyFromYesterdayButton: some View {
        Button {
            Task { await copyFromYesterday() }
        } label: {
            VStack(spacing: NoopMetrics.space1) {
                Text("Copy entries from yesterday")
                    .font(StrandFont.rounded(17, weight: .semibold))
                    .foregroundStyle(StrandPalette.textPrimary)
                Text("Only yes/no answers are copied")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, NoopMetrics.space4)
            .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
        .nativeLiquidGlassPanel(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var editButton: some View {
        Button {
            editing = true
        } label: {
            Label("Edit journal items", systemImage: "slider.horizontal.3")
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, NoopMetrics.space3)
                .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
    }

    /// Fill the day's unanswered yes/no items with the previous day's answers. An item already answered
    /// today is left alone, and numbers are not copied.
    private func copyFromYesterday() async {
        let previous = await repo.nativeJournalAnswers(day: dayKey(dayOffset + 1))
        let yesNo = Set(catalog.resolvedItems(imported: importedQuestions)
            .filter { !$0.kind.isNumeric }.map(\.canonical))
        for (question, answer) in previous where answers[question] == nil && yesNo.contains(question) {
            await repo.saveJournalAnswer(day: dayKey(dayOffset), question: question, answeredYes: answer)
        }
        await load()
    }

    private func load() async {
        let key = dayKey(dayOffset)
        answers = await repo.nativeJournalAnswers(day: key)
        numeric = await repo.nativeJournalNumeric(day: key)
        let week = weekDays
        if let first = week.first, let last = week.last {
            loggedDays = await repo.nativeJournalDays(from: Repository.localDayKey(first),
                                                      to: Repository.localDayKey(last))
        }
        if importedQuestions.isEmpty {
            let imported = await repo.importedJournalEntries()
            importedQuestions = NSOrderedSet(array: imported.map(\.question)).array as? [String] ?? []
        }
    }
}

// MARK: - Three-way answer

/// No · unanswered · Yes, as one segmented control. Tapping a segment sets that answer; the middle
/// one clears it.
private struct JournalTriStateControl: View {
    let value: Bool?
    let onChange: (Bool?) -> Void

    var body: some View {
        HStack(spacing: 0) {
            segment(symbol: "xmark", target: false, tint: StrandPalette.statusCritical)
            segment(symbol: "minus", target: nil, tint: StrandPalette.textSecondary)
            segment(symbol: "checkmark", target: true, tint: StrandPalette.statusPositive)
        }
        .padding(NoopMetrics.space1 / 2)
        .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func segment(symbol: String, target: Bool?, tint: Color) -> some View {
        let selected = value == target
        return Button {
            onChange(target)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(selected ? tint : StrandPalette.textTertiary)
                .frame(width: 42, height: 38)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(StrandPalette.cardFlat)
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(StrandPalette.hairline, lineWidth: 1))
                    }
                }
                .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
        .accessibilityLabel(target == nil ? Text("Unanswered") : target == true ? Text("Yes") : Text("No"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Number entry

/// Sets a numeric journal item for the day: a number field with − and + steps, Save and Clear.
private struct JournalNumericSheet: View {
    let item: JournalCatalogItem
    let label: String
    let current: Double?
    /// The new value, or nil to clear it.
    let onSave: (Double?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space4) {
            Text(verbatim: label)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
            HStack(spacing: NoopMetrics.space3) {
                step(-1)
                TextField("–", text: $text)
                    .font(StrandFont.number(28))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                #if os(iOS)
                    .keyboardType(.decimalPad)
                #endif
                if let unit = item.kind.unitLabel, !unit.isEmpty {
                    Text(verbatim: unit)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                step(1)
            }
            .padding(NoopMetrics.space3)
            .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            HStack {
                Button("Clear") {
                    onSave(nil)
                    dismiss()
                }
                .tapButtonStyle(.bordered)
                Spacer()
                Button("Save") {
                    let cleaned = text.replacingOccurrences(of: ",", with: ".")
                    if let v = Double(cleaned) { onSave(max(0, v)) }
                    dismiss()
                }
                .tapButtonStyle(.borderedProminent)
            }
        }
        .padding(NoopMetrics.space5)
        .onAppear { text = current.map(JournalItemStyle.format) ?? "" }
        #if os(iOS)
        .presentationDetents([.height(260)])
        #endif
    }

    private func step(_ delta: Double) -> some View {
        Button {
            let base = Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
            text = JournalItemStyle.format(max(0, base + delta))
        } label: {
            Image(systemName: delta < 0 ? "minus" : "plus")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
        .accessibilityLabel(delta < 0 ? "Decrease" : "Increase")
    }
}

// MARK: - Item presentation

/// How a journal item is shown on the Journal page: a short label and an emoji. Display only, never
/// stored: the canonical question stays the key, so history and imports still line up.
enum JournalItemStyle {
    /// Short labels for the starter questions (a rename wins over these).
    private static let starterLabels: [String: String] = [
        "Did you drink any alcohol?": String(localized: "Alcohol"),
        "Did you have caffeine late in the day?": String(localized: "Late caffeine"),
        "Did you view a screen in bed?": String(localized: "Device in bed"),
        "Did you eat close to bedtime?": String(localized: "Late meal"),
        "Did you feel stressed?": String(localized: "Felt stressed"),
        "Did you use a sauna?": String(localized: "Sauna"),
        "Did you share your bed?": String(localized: "Shared bed"),
        "Did you feel sick or ill?": String(localized: "Felt sick or ill"),
        "Did you take magnesium?": String(localized: "Magnesium"),
        "Did you read before bed?": String(localized: "Read before bed"),
    ]

    static func label(for item: JournalCatalogItem) -> String {
        if let name = item.displayName, !name.isEmpty { return name }
        return starterLabels[item.canonical] ?? item.canonical
    }

    /// An emoji picked from keywords in the item's wording; a pencil when nothing matches.
    static func emoji(for item: JournalCatalogItem) -> String {
        let text = (item.displayName ?? item.canonical).lowercased()
        let table: [(keys: [String], emoji: String)] = [
            (["alcohol", "drink", "wine", "beer"], "🍷"),
            (["caffeine", "coffee", "tea"], "☕️"),
            (["screen", "device", "phone"], "📱"),
            (["meal", "eat", "food", "dinner", "snack"], "🍽️"),
            (["stress", "anxious", "anxiety"], "😣"),
            (["sauna", "hot tub", "bath"], "🧖"),
            (["share", "partner"], "🛏️"),
            (["sick", "ill", "cold", "flu"], "🤒"),
            (["magnesium", "supplement", "vitamin", "zinc", "melatonin", "creatine"], "💊"),
            (["read", "book"], "📖"),
            (["sugar", "sweet", "dessert"], "🍬"),
            (["water", "hydrat"], "💧"),
            (["mood", "happy"], "😊"),
            (["nap"], "😴"),
            (["sun", "daylight", "outside"], "☀️"),
            (["meditat", "mindful", "breath"], "🧘"),
            (["keto", "diet", "fast"], "🥑"),
            (["carb", "bread"], "🥖"),
            (["workout", "exercise", "run", "gym", "train", "walk"], "🏃"),
            (["sex", "intima"], "❤️"),
            (["travel", "flight", "jet"], "✈️"),
        ]
        for row in table where row.keys.contains(where: { text.contains($0) }) {
            return row.emoji
        }
        return "📝"
    }

    static func format(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}
