#if os(iOS)
import SwiftUI
import StrandAnalytics
import StrandDesign
import WhoopStore

// Workout templates: the list, the editor, and the page before a start, with the sheets they open. Android twin:
// `LiftTemplateScreens.kt`.

func templateCounts(_ exercises: Int, _ sets: Int) -> String {
    String(localized: "\(exercises) exercises") + ", " + String(localized: "\(sets) sets")
}

// MARK: - The list

struct LiftTemplateList: View {
    @ObservedObject var lift: LiftLogModel
    @State private var templates: [LiftTemplate] = []
    @State private var deleting: LiftTemplate?

    var body: some View {
        VStack(spacing: 0) {
            Text("Workout Templates")
                .font(StrandFont.headline)
                .foregroundStyle(FitnessStyle.textPrimary)
                .padding(.top, 28)
                .padding(.bottom, NoopMetrics.space4)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(spacing: NoopMetrics.space3) {
                    addRow
                    ForEach(templates) { row($0) }
                }
                .padding(.horizontal, FitnessStyle.pagePadding)
                .padding(.bottom, NoopMetrics.space8)
            }
        }
        .liftPage(FitnessStyle.sheetPlain)
        .task(id: lift.revision) { templates = await lift.templates() }
        .liftConfirm(Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                     body: "The template is removed. Workouts you did with it stay.", action: "Delete template") { [deleting] in
            if let deleting { Task { await lift.delete(deleting) } }
        }
    }

    private var addRow: some View {
        Button { lift.open(.edit(nil)) } label: {
            let box = RoundedRectangle(cornerRadius: FitnessStyle.controlRadius, style: .continuous)
            let shape = RoundedRectangle(cornerRadius: FitnessStyle.cardRadius, style: .continuous)
            HStack(spacing: NoopMetrics.space3) {
                Image(systemName: "plus")
                    .font(StrandFont.headline)
                    .foregroundStyle(FitnessStyle.textPrimary)
                    .frame(width: 40, height: 40)
                    .overlay { box.strokeBorder(FitnessStyle.border) }
                Text("Add new workout").font(StrandFont.subhead.weight(.medium)).foregroundStyle(FitnessStyle.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(14)
            .overlay { shape.strokeBorder(FitnessStyle.restDay, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])) }
            .contentShape(shape)
        }
        .tapButtonStyle(.plain)
    }

    private func row(_ template: LiftTemplate) -> some View {
        let shape = RoundedRectangle(cornerRadius: FitnessStyle.cardRadius, style: .continuous)
        return HStack(spacing: NoopMetrics.space2) {
            Button { lift.open(.ready(template.id)) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: template.program.name).font(StrandFont.subhead.weight(.semibold)).foregroundStyle(FitnessStyle.textPrimary)
                    Text(verbatim: templateCounts(template.items.count, template.setCount))
                        .font(StrandFont.footnote.weight(.medium))
                        .foregroundStyle(FitnessStyle.textTertiary)
                }
                .lineLimit(1)
                .padding(.vertical, FitnessStyle.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .tapButtonStyle(.plain)
            Menu {
                Button { lift.open(.edit(template.id)) } label: { Label("Edit", systemImage: "pencil") }
                Button {
                    Task { await lift.duplicate(template, name: String(localized: "Copy of \(template.program.name)")) }
                } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                Button(role: .destructive) { deleting = template } label: { Label("Delete template", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").fitnessControl(outlined: false)
            }
            .accessibilityLabel("Options for \(template.program.name)")
        }
        .padding(.horizontal, FitnessStyle.cardPadding)
        .liftSurface(shape)
    }
}

/// A page's name with its counts under it.
private struct LiftSheetHead: View {
    let name: String
    let counts: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: name).font(StrandFont.title2).foregroundStyle(FitnessStyle.textPrimary).accessibilityAddTraits(.isHeader)
            Text(verbatim: counts).font(FitnessStyle.detail).foregroundStyle(FitnessStyle.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Ready to start

/// The template as it will run, with the numbers each set will show in the workout.
struct LiftReadyView: View {
    @ObservedObject var lift: LiftLogModel
    @ObservedObject var session: LiftSessionController
    let id: String
    let strapName: String?
    let onOpenDevices: () -> Void
    @State private var template: LiftTemplate?
    @State private var preview: LiftSessionEngine?
    @State private var rows: [[LiftTableRow]] = []

    var body: some View {
        ScrollView {
            VStack(spacing: NoopMetrics.space4) {
                if let template {
                    LiftSheetHead(name: template.program.name, counts: templateCounts(template.items.count, template.setCount))
                        .padding(.bottom, NoopMetrics.space2)
                    ForEach(Array(template.items.enumerated()), id: \.offset) { i, item in
                        let linked = preview.map { $0.plan.indices.contains(i) && $0.superset(of: i).count > 1 } ?? false
                        let sets = rows.indices.contains(i) ? rows[i] : []
                        LiftCard(linked: linked) {
                            LiftCardHead(name: item.exercise, detail: LiftPictures.line(item.exercise, sets: max(1, item.targetSets ?? 1)),
                                         linked: linked, large: false)
                            LiftTable(rows: sets, rest: sets.contains { $0.rest != nil }).padding(.top, NoopMetrics.space3)
                        }
                    }
                }
            }
            .padding(.horizontal, FitnessStyle.pagePadding)
            .padding(.top, 76)
            .padding(.bottom, 220)
        }
        .overlay(alignment: .topLeading) {
            LiftRoundButton(symbol: "xmark", label: "Close") { lift.back() }.padding(NoopMetrics.space4)
        }
        .overlay(alignment: .bottom) { foot }
        .liftPage(FitnessStyle.sheetPlain)
        .task(id: lift.revision) { await load() }
    }

    private var foot: some View {
        VStack(spacing: NoopMetrics.space3) {
            VStack(spacing: 0) {
                source("Device", String(localized: "This phone"))
                Rectangle().fill(FitnessStyle.divider).frame(height: LiftMeasure.hairline).padding(.horizontal, NoopMetrics.space4)
                Button(action: onOpenDevices) { source("Live data source", strapName ?? String(localized: "Not connected"), opens: true) }
                    .tapButtonStyle(.plain)
            }
            .padding(.vertical, NoopMetrics.space1)
            .liftSurface(RoundedRectangle(cornerRadius: 20, style: .continuous))
            HStack(spacing: NoopMetrics.space3) {
                LiftPill("Edit", symbol: "pencil") { lift.open(.edit(id)) }
                LiftPill(session.isActive ? "Open workout" : "Start", symbol: "play.fill", solid: true) {
                    if let template { Task { await lift.start(template) } }
                }
                .disabled(template?.items.isEmpty ?? true)
            }
        }
        .padding(.horizontal, FitnessStyle.pagePadding)
        .padding(.vertical, NoopMetrics.space4)
    }

    private func source(_ label: LocalizedStringKey, _ value: String, opens: Bool = false) -> some View {
        HStack(spacing: NoopMetrics.space1) {
            Text(label).font(FitnessStyle.detail).foregroundStyle(FitnessStyle.textSecondary)
            Spacer(minLength: NoopMetrics.space2)
            Text(verbatim: value).font(StrandFont.number(14)).foregroundStyle(FitnessStyle.textPrimary)
            if opens { Image(systemName: "chevron.right").font(StrandFont.caption.weight(.semibold)).foregroundStyle(FitnessStyle.textTertiary) }
        }
        .lineLimit(1)
        .padding(.horizontal, NoopMetrics.space4)
        .frame(minHeight: 42)
        .contentShape(Rectangle())
    }

    private func load() async {
        guard let found = await lift.template(id) else { return lift.back() }
        let engine = LiftSessionEngine(plan: await lift.plan(found), startTs: 0)
        let last = await lift.lastValues(engine.plan, before: .max)
        rows = Self.rows(engine, last)
        preview = engine
        template = found
    }

    /// What each set will show, from the same rules the running workout uses.
    static func rows(_ preview: LiftSessionEngine, _ last: [String: [Int: LiftSetCarry]]) -> [[LiftTableRow]] {
        preview.plan.enumerated().map { i, line in
            preview.slots(forExercise: i).map { slot in
                let values = preview.values(of: slot, lastSession: last[line.exercise] ?? [:])
                return LiftTableRow(warmup: line.planned(set: slot.setIndex)?.isWarmup ?? false, weightKg: values.weightKg, reps: values.reps,
                                    rest: line.isTimed ? LiftFormat.rest(line.plannedRest(set: slot.setIndex)) : nil)
            }
        }
    }
}

// MARK: - The editor

struct LiftEditView: View {
    @ObservedObject var lift: LiftLogModel
    let id: String?

    @State private var stored: LiftTemplate?
    @State private var loaded = false
    @State private var name = ""
    @State private var lines: [LiftDraftLine] = []
    @State private var before: [LiftDraftLine] = []
    @State private var sheet: Sheet?
    @State private var deleting = false
    @State private var leaving = false
    @State private var saving = false
    @FocusState private var naming: Bool

    private enum Sheet: Identifiable {
        case add, order, note(Int), previous(String), progression(String)
        var id: String {
            switch self {
            case .add: return "add"
            case .order: return "order"
            case .note(let i): return "note\(i)"
            case .previous(let name): return "previous" + name
            case .progression(let name): return "progression" + name
            }
        }
    }

    /// A new workout starts on its own plainer page, and is a template like any other from its first save.
    private var creating: Bool { id == nil }
    private var changed: Bool { loaded && (lines != before || name != (stored?.program.name ?? "")) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if loaded {
                    title
                    if creating { exercisesHead }
                    ForEach(Array(lines.enumerated()), id: \.element.id) { i, line in
                        LiftEditExercise(line: line, creating: creating, linked: LiftPlanOrder.group(of: i, links: lines.map(\.linkedToNext)).count > 1,
                                         hasNext: i < lines.count - 1, onChange: { change(line.id, $0) },
                                         onUnlink: { unlink(line.linkedToNext ? i : i - 1) },
                                         onRemove: { lines = LiftTemplateDraft.removing(lines, at: i) },
                                         onNote: { sheet = .note(i) },
                                         onPrevious: { sheet = .previous(line.exercise) },
                                         onProgression: { sheet = .progression(line.exercise) })
                        if i < lines.count - 1 {
                            LiftLink(linked: line.linkedToNext) { lines[i].linkedToNext = true }
                        }
                    }
                    if lines.isEmpty {
                        Text("Add the exercises you want to do.")
                            .font(StrandFont.subhead)
                            .foregroundStyle(FitnessStyle.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, NoopMetrics.space1)
                    }
                }
            }
            .padding(.horizontal, FitnessStyle.pagePadding)
            .padding(.top, 84)
            .padding(.bottom, 120)
        }
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .top) { bar }
        .overlay(alignment: .bottom) { foot }
        .liftPage(FitnessStyle.sheetPlain)
        .liftNumberEntry()
        .interactiveDismissDisabled(changed)
        .task { await load() }
        .sheet(item: $sheet) { sheetView($0) }
        .liftConfirm($deleting, body: "The template is removed. Workouts you did with it stay.", action: "Delete template") {
            if let stored { Task { await lift.delete(stored); lift.closeAll() } }
        }
        .liftConfirm($leaving, body: "Your changes to this template will be lost.", action: "Discard changes") { lift.back() }
    }

    private var title: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                TextField("", text: $name, prompt: Text("New workout").foregroundColor(FitnessStyle.restDay))
                    .font(StrandFont.title2)
                    .foregroundStyle(FitnessStyle.textPrimary)
                    .tint(FitnessStyle.superset)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .focused($naming)
                    .accessibilityLabel("New workout")
                    .onChange(of: name) { _, now in if now.count > 80 { name = String(now.prefix(80)) } }
                Text(verbatim: templateCounts(lines.count, lines.reduce(0) { $0 + $1.sets.count }))
                    .font(FitnessStyle.detail)
                    .foregroundStyle(FitnessStyle.textTertiary)
            }
            if creating {
                Button { naming = true } label: { Image(systemName: "pencil").fitnessControl(outlined: false) }
                    .tapButtonStyle(.plain)
                    .accessibilityLabel("Rename")
            }
        }
        .padding(.horizontal, creating ? 0 : 10)
        .padding(.bottom, creating ? NoopMetrics.space4 : 22)
    }

    private var exercisesHead: some View {
        VStack(spacing: 0) {
            Rectangle().fill(FitnessStyle.divider).frame(height: LiftMeasure.hairline)
            HStack(spacing: NoopMetrics.space2) {
                Text("Exercises")
                    .font(StrandFont.headline)
                    .foregroundStyle(FitnessStyle.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button { sheet = .order } label: { Image(systemName: "arrow.up.arrow.down").fitnessControl(outlined: false) }
                    .tapButtonStyle(.plain)
                    .disabled(lines.count < 2)
                    .accessibilityLabel("Reorder exercises")
                Button { sheet = .add } label: { Image(systemName: "plus").fitnessControl(outlined: false) }
                    .tapButtonStyle(.plain)
                    .accessibilityLabel("Add Exercise")
            }
            .padding(.vertical, NoopMetrics.space4)
        }
    }

    private var bar: some View {
        HStack {
            LiftRoundButton(symbol: "xmark", label: "Close") { if changed { leaving = true } else { lift.back() } }
            Spacer()
            if !creating {
                Menu {
                    Button { sheet = .order } label: { Label("Reorder exercises", systemImage: "arrow.up.arrow.down") }
                        .disabled(lines.count < 2)
                    Button(role: .destructive) { deleting = true } label: { Label("Delete template", systemImage: "trash") }
                } label: {
                    LiftRoundIcon(symbol: "ellipsis")
                }
                .accessibilityLabel("Workout options")
            }
        }
        .overlay {
            if creating {
                Text("Create workout")
                    .font(StrandFont.subhead.weight(.medium))
                    .foregroundStyle(FitnessStyle.textSecondary)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .padding(NoopMetrics.space4)
    }

    private var foot: some View {
        HStack(spacing: NoopMetrics.space3) {
            if !creating { LiftPill("Add Exercise") { sheet = .add } }
            LiftPill("Save", solid: true) { save() }.disabled(lines.isEmpty || saving)
        }
        .padding(.horizontal, FitnessStyle.pagePadding)
        .padding(.vertical, NoopMetrics.space4)
    }

    @ViewBuilder private func sheetView(_ which: Sheet) -> some View {
        switch which {
        case .add:
            LiftExercisePicker(lift: lift) { lines.append(LiftDraftLine(id: UUID().uuidString, exercise: $0.name)) }
        case .order:
            LiftReorderSheet(names: lines.map(\.exercise)) { lines = LiftTemplateDraft.moving(lines, from: $0, to: $1) }
        case .note(let i):
            if lines.indices.contains(i) {
                LiftNoteSheet(exercise: lines[i].exercise, text: lines[i].note ?? "") { if lines.indices.contains(i) { lines[i].note = $0 } }
            }
        case .previous(let name): LiftPreviousSheet(lift: lift, exercise: name)
        case .progression(let name): LiftProgressionSheet(lift: lift, exercise: name)
        }
    }

    private func change(_ id: String, _ line: LiftDraftLine) {
        if let i = lines.firstIndex(where: { $0.id == id }) { lines[i] = line }
    }

    private func unlink(_ i: Int) { if lines.indices.contains(i) { lines[i].linkedToNext = false } }

    private func load() async {
        guard !loaded else { return }
        if let id {
            stored = await lift.template(id)
            before = LiftTemplateDraft.lines(stored?.items ?? [])
            lines = before
            name = stored?.program.name ?? ""
        }
        loaded = true
    }

    private func save() {
        saving = true
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            let saved = await lift.save(stored, name: typed.isEmpty ? String(localized: "New workout") : typed, lines: lines)
            lift.back()
            // A new template goes straight to its start page, which an edited one came from.
            if creating { lift.open(.ready(saved)) }
        }
    }
}

/// One exercise of a template. `creating` is the tighter card of a new workout, with a minus beside every set.
private struct LiftEditExercise: View {
    let line: LiftDraftLine
    let creating: Bool
    let linked: Bool
    let hasNext: Bool
    let onChange: (LiftDraftLine) -> Void
    let onUnlink: () -> Void
    let onRemove: () -> Void
    let onNote: () -> Void
    let onPrevious: () -> Void
    let onProgression: () -> Void
    @AppStorage(UnitPrefs.systemKey) private var unitRaw = UnitSystem.metric.rawValue

    private var units: UnitSystem { liftUnits(unitRaw) }
    private var box: CGFloat { creating ? 42 : LiftMeasure.rowHeight }
    /// Three boxes and a minus leave no room for the words in a new workout's narrower row.
    private var words: Bool { !(creating && line.restTimer) }

    var body: some View {
        LiftCard(linked: linked, radius: creating ? NoopMetrics.space3 : LiftMeasure.cardRadius,
                 bottom: creating ? NoopMetrics.space2 : NoopMetrics.space4) {
            LiftCardHead(name: line.exercise, detail: LiftPictures.equipment(line.exercise) ?? String(localized: "\(line.sets.count) sets"),
                         linked: linked, large: false) {
                if !creating {
                    Button(action: toggleTimer) { LiftCornerIcon(symbol: "timer", on: line.restTimer) }
                        .tapButtonStyle(.plain)
                        .accessibilityLabel(timerLabel)
                }
                menu
            }
            if let note = line.note, !note.isEmpty {
                Text(verbatim: note)
                    .font(StrandFont.footnote)
                    .foregroundStyle(FitnessStyle.textSecondary)
                    .padding(.top, NoopMetrics.space2)
            }
            if !creating { LiftHeadings(rest: line.restTimer, numberWidth: box).padding(.top, 10) }
            ForEach(line.sets.indices, id: \.self) { s in
                row(s).padding(.top, creating ? NoopMetrics.space2 : s == 0 ? 10 : 14)
            }
        } footer: {
            LiftFooter(linked: linked, canAdd: line.sets.count < LiftSessionEngine.maxSetsPerExercise,
                       onProgression: onProgression, onUnlink: onUnlink, onAdd: { onChange(line.addingSet()) })
        }
    }

    private var timerLabel: LocalizedStringKey { line.restTimer ? "Turn rest timer off" : "Turn rest timer on" }

    private func toggleTimer() {
        var next = line
        next.restTimer.toggle()
        onChange(next)
    }

    private var menu: some View {
        Menu {
            if creating { Button(action: toggleTimer) { Label(timerLabel, systemImage: "timer") } }
            Button(action: onPrevious) { Label("Previous workout", systemImage: "clock.arrow.circlepath") }
            Button(action: onNote) { Label("Note", systemImage: "square.and.pencil") }
            if hasNext {
                Button {
                    var next = line
                    next.linkedToNext.toggle()
                    onChange(next)
                } label: {
                    Label(line.linkedToNext ? LocalizedStringKey("Unlink") : LocalizedStringKey("Superset with next"), systemImage: "link")
                }
            }
            if !creating {
                Button { onChange(line.removingSet(line.sets.count - 1)) } label: { Label("Remove last set", systemImage: "minus.circle") }
                    .disabled(line.sets.count < 2)
            }
            Button(role: .destructive, action: onRemove) { Label("Remove exercise", systemImage: "trash") }
        } label: {
            if creating { Image(systemName: "ellipsis").fitnessControl(outlined: false) } else { LiftCornerIcon(symbol: "ellipsis") }
        }
        .accessibilityLabel("Options for \(line.exercise)")
    }

    private func row(_ s: Int) -> some View {
        let set = line.sets[s]
        return HStack(spacing: NoopMetrics.space2) {
            LiftSetNumber(number: line.sets.prefix(s + 1).filter { !$0.isWarmup }.count, warmup: set.isWarmup, size: creating ? 28 : box) {
                onChange(line.updating(s) { $0.isWarmup.toggle() })
            }
            LiftNumberBox(text: weightText(set.weightKg, units), unit: words ? LiftFormat.weightUnit(units) : nil,
                          label: Text("Weight, set \(s + 1)"), decimal: true, spread: creating && words) { text in
                onChange(line.updating(s) { $0.weightKg = typedKilograms(text, units) })
            }
            .setBox(.waiting, height: box)
            LiftNumberBox(text: set.reps.map(String.init) ?? "—", unit: words ? String(localized: "reps") : nil,
                          label: Text("Reps, set \(s + 1)"), spread: creating && words) { text in
                onChange(line.updating(s) { $0.reps = typedReps(text) })
            }
            .setBox(.waiting, height: box)
            if line.restTimer {
                LiftNumberBox(text: LiftFormat.rest(line.rest(s)), label: Text("Rest after set \(s + 1)")) { text in
                    if let rest = LiftFormat.restSeconds(text) { onChange(line.updating(s) { $0.restSec = rest }) }
                }
                .setBox(.waiting, height: box)
            }
            if creating {
                Button { onChange(line.removingSet(s)) } label: {
                    Image(systemName: "minus.circle")
                        .font(StrandFont.headline)
                        .foregroundStyle(FitnessStyle.finishText.opacity(line.sets.count > 1 ? 1 : 0.3))
                        .frame(width: 24, height: box)
                        .contentShape(Rectangle())
                }
                .tapButtonStyle(.plain)
                .disabled(line.sets.count < 2)
                .accessibilityLabel("Remove set \(s + 1)")
            }
        }
    }
}

/// A reminder for one exercise, shown above its sets while training.
private struct LiftNoteSheet: View {
    let exercise: String
    @State var text: String
    let onSave: (String) -> Void

    var body: some View {
        LiftMiniSheet(title: Text(verbatim: exercise), onDone: { onSave(text) }) {
            TextField("Note", text: $text, axis: .vertical)
                .font(StrandFont.body)
                .foregroundStyle(FitnessStyle.textPrimary)
                .tint(FitnessStyle.superset)
                .lineLimit(3...8)
                .padding(14)
                .background(FitnessStyle.inputFill, in: RoundedRectangle(cornerRadius: NoopMetrics.space3, style: .continuous))
                .onChange(of: text) { _, now in
                    if now.count > WhoopStore.maxExerciseNoteLength { text = String(now.prefix(WhoopStore.maxExerciseNoteLength)) }
                }
        }
    }
}

// MARK: - Order

/// Drag a row by its handle to move an exercise.
struct LiftReorderSheet: View {
    let onMove: (Int, Int) -> Void
    @State private var rows: [Row]
    @Environment(\.dismiss) private var dismiss

    private struct Row: Identifiable {
        let id = UUID()
        let name: String
    }

    init(names: [String], onMove: @escaping (Int, Int) -> Void) {
        self.onMove = onMove
        _rows = State(initialValue: names.map { Row(name: $0) })
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Reorder exercises")
                .font(StrandFont.headline)
                .foregroundStyle(FitnessStyle.textPrimary)
                .padding(.top, 28)
                .padding(.bottom, NoopMetrics.space2)
                .accessibilityAddTraits(.isHeader)
            List {
                ForEach(rows) { row in
                    HStack(spacing: NoopMetrics.space3) {
                        LiftPicture(name: row.name)
                        Text(verbatim: row.name).font(StrandFont.subhead.weight(.semibold)).foregroundStyle(FitnessStyle.textPrimary).lineLimit(1)
                    }
                    .frame(minHeight: 48)
                    .listRowBackground(FitnessStyle.sheetPlain)
                    .listRowSeparatorTint(FitnessStyle.divider)
                }
                .onMove { from, to in
                    guard let from = from.first else { return }
                    let target = to > from ? to - 1 : to
                    guard target != from else { return }
                    rows.insert(rows.remove(at: from), at: target)
                    onMove(from, target)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
            LiftPill("Done", solid: true) { dismiss() }
                .padding(.horizontal, FitnessStyle.pagePadding)
                .padding(.vertical, NoopMetrics.space3)
        }
        .liftPage(FitnessStyle.sheetPlain)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(LiftMeasure.sheetRadius)
    }
}

// MARK: - Choosing an exercise

/// The exercises used before, then the bundled list. A name in neither can be added as typed. An exercise whose main
/// muscle is not clear from the list asks for it once.
struct LiftExercisePicker: View {
    let lift: LiftLogModel
    let onPick: (LiftKnownExercise) -> Void
    @State private var known: [LiftKnownExercise] = []
    @State private var query = ""
    @State private var asking: Asking?
    @State private var forgetting: LiftKnownExercise?
    @State private var full = false
    @Environment(\.dismiss) private var dismiss

    private struct Asking: Identifiable {
        let name: String
        var id: String { name }
    }

    private var catalog: [ExerciseCatalog.Entry] { ExerciseLibraryStore.shared.catalog }

    var body: some View {
        let typed = ExerciseCatalog.compactForm(query)
        let names = Set(known.map { ExerciseCatalog.compactForm($0.name) })
        let mine = known.filter { typed.isEmpty || ExerciseCatalog.compactForm($0.name).contains(typed) }.prefix(typed.isEmpty ? 12 : 40)
        let listed = ExerciseCatalog.search(query, in: catalog).filter { !names.contains(ExerciseCatalog.compactForm($0.name)) }
        let free = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        let isNew = !typed.isEmpty && !names.contains(typed) && !catalog.contains { ExerciseCatalog.compactForm($0.name) == typed }
        VStack(spacing: 0) {
            HStack(spacing: NoopMetrics.space3) {
                LiftRoundButton(symbol: "xmark", label: "Close") { dismiss() }
                HStack(spacing: NoopMetrics.space2) {
                    Image(systemName: "magnifyingglass").foregroundStyle(FitnessStyle.textTertiary).accessibilityHidden(true)
                    TextField("Search exercises", text: $query)
                        .foregroundStyle(FitnessStyle.textPrimary)
                        .tint(FitnessStyle.superset)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                }
                .font(StrandFont.body)
                .padding(.horizontal, 14)
                .frame(height: LiftMeasure.round)
                .background(FitnessStyle.controlFill, in: Capsule())
            }
            .padding(NoopMetrics.space4)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if isNew { row(free, title: Text("Add “\(free)”"), muscle: nil) }
                    ForEach(Array(mine), id: \.name) { exercise in
                        row(exercise.name, title: Text(verbatim: exercise.name), muscle: exercise.primary)
                            .contextMenu {
                                Button(role: .destructive) { forgetting = exercise } label: { Label("Forget this exercise", systemImage: "trash") }
                            }
                    }
                    ForEach(listed, id: \.id) { entry in
                        row(entry.name, title: Text(verbatim: entry.name), muscle: ExerciseLook.muscle(of: entry))
                    }
                }
                .padding(.bottom, NoopMetrics.space8)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .liftPage()
        .presentationCornerRadius(LiftMeasure.sheetRadius)
        .task { known = await lift.knownExercises() }
        .sheet(item: $asking) { ask in
            LiftMuscleSheet(name: ask.name, primary: nil, secondary: earlier(ask.name)?.secondary ?? []) { primary, secondary in
                finish(LiftKnownExercise(name: ask.name, primary: primary, secondary: secondary))
            }
        }
        .alert("You've saved the most exercises NOOP remembers", isPresented: $full) {
            Button("OK", role: .cancel) { dismiss() }
        } message: {
            Text("Forget one you no longer use and this one will save. Your logged sessions are never affected.")
        }
        .liftConfirm(Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }),
                     body: "It stops being offered here. Sessions you already logged with it are kept exactly as they are.",
                     action: "Forget") { [forgetting] in
            guard let forgetting else { return }
            Task {
                await lift.forget(forgetting)
                known = await lift.knownExercises()
            }
        }
    }

    private func row(_ name: String, title: Text, muscle: LiftMuscle?) -> some View {
        Button { choose(name) } label: {
            HStack(spacing: NoopMetrics.space3) {
                LiftPicture(name: name)
                VStack(alignment: .leading, spacing: 1) {
                    title.font(StrandFont.subhead.weight(.semibold)).foregroundStyle(FitnessStyle.textPrimary).lineLimit(2)
                    let detail = [LiftPictures.equipment(name), muscle?.displayName].compactMap { $0 }.joined(separator: " • ")
                    if !detail.isEmpty {
                        Text(verbatim: detail).font(StrandFont.footnote).foregroundStyle(FitnessStyle.textTertiary).lineLimit(1)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "plus").foregroundStyle(FitnessStyle.textTertiary).accessibilityHidden(true)
            }
            .padding(.horizontal, FitnessStyle.pagePadding)
            .padding(.vertical, NoopMetrics.space2)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
    }

    private func earlier(_ name: String) -> LiftKnownExercise? {
        let form = ExerciseCatalog.compactForm(name)
        return known.first { ExerciseCatalog.compactForm($0.name) == form }
    }

    private func choose(_ name: String) {
        let before = earlier(name)
        let muscle = before?.primary ?? ExerciseLook.entry(for: name, in: catalog).flatMap(ExerciseLook.muscle(of:))
        if let muscle {
            finish(LiftKnownExercise(name: before?.name ?? name, primary: muscle, secondary: before?.secondary ?? []))
        } else {
            asking = Asking(name: name)
        }
    }

    private func finish(_ exercise: LiftKnownExercise) {
        onPick(exercise)
        // The exercise is added either way; a full list only means it is not offered first next time.
        Task { if await lift.remember(exercise) { dismiss() } else { full = true } }
    }
}

// MARK: - Earlier workouts

/// "Last workout on September 14" with what was lifted then.
struct LiftPreviousSheet: View {
    let lift: LiftLogModel
    let exercise: String
    @State private var past: LiftPast?
    @State private var loaded = false

    var body: some View {
        LiftMiniSheet(title: title) {
            if let past {
                LiftTable(rows: past.sets.map { LiftTableRow(warmup: $0.isWarmup, weightKg: $0.weightKg, reps: $0.reps) }, rest: false)
            } else if loaded {
                LiftBlankTable()
            }
        }
        .task {
            past = await lift.lastTime(exercise)
            loaded = true
        }
    }

    private var title: Text {
        guard let past else { return loaded ? Text("No previously recorded workout") : Text(verbatim: " ") }
        let day = Date(timeIntervalSince1970: TimeInterval(past.startTs)).formatted(.dateTime.month(.wide).day())
        return Text("Last workout on \(day)")
    }
}

/// A small empty table, where there is nothing to show yet.
private struct LiftBlankTable: View {
    var body: some View {
        VStack(spacing: 10) {
            ForEach(1..<5, id: \.self) { i in
                HStack(spacing: NoopMetrics.space3) {
                    Text(verbatim: "\(i)").font(StrandFont.number(10)).foregroundStyle(FitnessStyle.restDay)
                    Capsule().fill(FitnessStyle.controlFill).frame(width: 42, height: 8)
                    Capsule().fill(FitnessStyle.controlFill).frame(width: 42, height: 8)
                }
            }
        }
        .padding(NoopMetrics.space4)
        .liftSurface(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .frame(maxWidth: .infinity)
        .padding(.vertical, NoopMetrics.space4)
        .accessibilityHidden(true)
    }
}

/// An exercise's heaviest set of each session as a line, and those sessions under it.
struct LiftProgressionSheet: View {
    let lift: LiftLogModel
    let exercise: String
    @State private var history: [LiftPast]?
    @AppStorage(UnitPrefs.systemKey) private var unitRaw = UnitSystem.metric.rawValue

    var body: some View {
        LiftMiniSheet(title: Text(verbatim: exercise), page: FitnessStyle.sheet) {
            if let history {
                if history.isEmpty {
                    Text("No previously recorded workout").font(StrandFont.subhead).foregroundStyle(FitnessStyle.textSecondary).frame(maxWidth: .infinity)
                    LiftBlankTable()
                }
                let tops = history.reversed().compactMap { past in past.sets.filter { !$0.isWarmup }.compactMap(\.weightKg).max() }
                if tops.count > 1 {
                    VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                        Text("Heaviest set").font(StrandFont.subhead).foregroundStyle(FitnessStyle.textSecondary)
                        FitnessTrendLine(values: tops, color: FitnessStyle.stepStart, dot: FitnessStyle.stepEnd)
                            .frame(height: 110)
                            .accessibilityHidden(true)
                    }
                    .fitnessCard()
                }
                ForEach(Array(history.prefix(20).enumerated()), id: \.offset) { _, past in
                    VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                        Text(Date(timeIntervalSince1970: TimeInterval(past.startTs)), format: .dateTime.weekday().month().day())
                            .font(StrandFont.subhead.weight(.semibold))
                            .foregroundStyle(FitnessStyle.textPrimary)
                        Text(verbatim: line(past)).font(StrandFont.number(15, weight: .medium)).foregroundStyle(FitnessStyle.textSecondary)
                    }
                    .fitnessCard()
                }
            }
        }
        .task { history = await lift.history(exercise) }
    }

    private func line(_ past: LiftPast) -> String {
        let units = liftUnits(unitRaw)
        return past.sets.filter { !$0.isWarmup }
            .map { "\(weightText($0.weightKg, units)) \(LiftFormat.weightUnit(units)) × \($0.reps.map(String.init) ?? "—")" }
            .joined(separator: "   ")
    }
}
#endif
