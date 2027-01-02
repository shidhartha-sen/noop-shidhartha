#if os(iOS)
import SwiftUI
import StrandAnalytics
import StrandDesign
import WhoopStore

// The pieces the lifting screens share: round buttons and pills, the exercise card with its set rows, and
// number boxes. Colours are `FitnessStyle`, type is the app's own. Android twin: `LiftComponents.kt`.

enum LiftMeasure {
    static let cardRadius: CGFloat = 26
    static let cardPadding: CGFloat = 15
    static let rowHeight: CGFloat = 37
    static let boxRadius: CGFloat = 10
    static let pill: CGFloat = 53
    static let round: CGFloat = 44
    static let sheetRadius: CGFloat = 32
    static let hairline: CGFloat = 1
    /// The outline of the set that comes next.
    static let heavyLine: CGFloat = 1.5
}

func liftUnits(_ raw: String) -> UnitSystem { UnitSystem(rawValue: raw) ?? .metric }

// MARK: - Buttons

private struct LiftSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let fill: Color
    var edge = true

    func body(content: Content) -> some View {
        content
            .background(fill, in: shape)
            .overlay { if edge { shape.strokeBorder(FitnessStyle.cardEdge, lineWidth: LiftMeasure.hairline) } }
            .fitnessLift(radius: 5, y: 2)
            .contentShape(shape)
    }
}

extension View {
    /// A white raised surface with a hairline edge.
    func liftSurface<S: InsettableShape>(_ shape: S, fill: Color = FitnessStyle.card, edge: Bool = true) -> some View {
        modifier(LiftSurface(shape: shape, fill: fill, edge: edge))
    }
}

/// A white circle with one icon: close, menu.
struct LiftRoundIcon: View {
    let symbol: String
    var size: CGFloat = LiftMeasure.round
    var fill = FitnessStyle.card
    var tint = FitnessStyle.textPrimary

    var body: some View {
        Image(systemName: symbol)
            .font(StrandFont.number(size * 0.4, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .liftSurface(Circle(), fill: fill)
    }
}

struct LiftRoundButton: View {
    let symbol: String
    let label: LocalizedStringKey
    var size: CGFloat = LiftMeasure.round
    var fill = FitnessStyle.card
    var tint = FitnessStyle.textPrimary
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            LiftRoundIcon(symbol: symbol, size: size, fill: fill, tint: tint.opacity(enabled ? 1 : 0.3))
        }
        .tapButtonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The screens' wide buttons: black for the main one, white for the one beside it.
struct LiftPill: View {
    let label: LocalizedStringKey
    var symbol: String?
    var solid = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ label: LocalizedStringKey, symbol: String? = nil, solid: Bool = false, action: @escaping () -> Void) {
        self.label = label; self.symbol = symbol; self.solid = solid; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: NoopMetrics.space2) {
                if let symbol { Image(systemName: symbol).font(StrandFont.subhead.weight(.semibold)).accessibilityHidden(true) }
                Text(label).font(StrandFont.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(solid ? FitnessStyle.onSolid : FitnessStyle.textPrimary)
            .padding(.horizontal, NoopMetrics.space4)
            .frame(maxWidth: .infinity, minHeight: LiftMeasure.pill, maxHeight: LiftMeasure.pill)
            .liftSurface(Capsule(), fill: solid ? FitnessStyle.solid : FitnessStyle.card, edge: !solid)
            .opacity(enabled ? 1 : 0.4)
        }
        .tapButtonStyle(.plain)
    }
}

/// The small square controls in an exercise card's corner.
struct LiftCornerIcon: View {
    let symbol: String
    var on = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FitnessStyle.controlRadius, style: .continuous)
        Image(systemName: symbol)
            .font(StrandFont.subhead.weight(.medium))
            .foregroundStyle(on ? FitnessStyle.onSolid : FitnessStyle.textPrimary)
            .frame(width: FitnessStyle.controlSize, height: FitnessStyle.controlSize)
            .background(on ? FitnessStyle.solid : FitnessStyle.card, in: shape)
            .overlay { if !on { shape.strokeBorder(FitnessStyle.border) } }
            .contentShape(shape)
    }
}

// MARK: - Exercise picture and names

@MainActor
enum LiftPictures {
    private static var loaded: [String: UIImage] = [:]
    private static var missing: Set<String> = []

    /// The picture a typed exercise name has. Read from the bundle once.
    static func image(_ name: String) -> UIImage? {
        guard let id = ExerciseLook.entry(for: name, in: ExerciseLibraryStore.shared.catalog)?.id,
              ExerciseLook.pictured.contains(id), !missing.contains(id) else { return nil }
        if let image = loaded[id] { return image }
        guard let url = Bundle.main.url(forResource: "exercise-" + id, withExtension: "webp"),
              let image = UIImage(contentsOfFile: url.path) else {
            missing.insert(id)
            return nil
        }
        loaded[id] = image
        return image
    }

    private static var equipment: [String: String?] = [:]

    /// "Machine", "Barbell": what the catalog says an exercise uses. Nil for a name it does not know.
    static func equipment(_ name: String) -> String? {
        if let known = equipment[name] { return known }
        let found = ExerciseLook.entry(for: name, in: ExerciseLibraryStore.shared.catalog).flatMap { equipmentName($0.equipment) }
        equipment[name] = .some(found)
        return found
    }

    private static func equipmentName(_ token: String) -> String? {
        switch token {
        case "barbell": return String(localized: "Barbell")
        case "dumbbell": return String(localized: "Dumbbell")
        case "body only": return String(localized: "Bodyweight")
        case "cable": return String(localized: "Cable")
        case "machine": return String(localized: "Machine")
        case "kettlebells": return String(localized: "Kettlebell")
        case "bands": return String(localized: "Bands")
        case "medicine ball": return String(localized: "Medicine ball")
        case "exercise ball": return String(localized: "Exercise ball")
        case "e-z curl bar": return String(localized: "EZ bar")
        default: return nil
        }
    }

    /// "Machine • 3 sets", or the sets alone for an exercise the catalog does not know.
    static func line(_ name: String, sets: Int) -> String {
        [equipment(name), String(localized: "\(sets) sets")].compactMap { $0 }.joined(separator: " • ")
    }
}

/// The bordered tile beside an exercise name. A name without a picture gets a dumbbell.
struct LiftPicture: View {
    let name: String
    var size: CGFloat = 40
    var linked = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FitnessStyle.controlRadius, style: .continuous)
        ZStack {
            if let image = LiftPictures.image(name) {
                Image(uiImage: image).resizable().scaledToFit().padding(3)
            } else {
                Image(systemName: "dumbbell.fill").font(StrandFont.subhead).foregroundStyle(FitnessStyle.textTertiary)
            }
        }
        .frame(width: size, height: size)
        .background(FitnessStyle.pictureFill, in: shape)
        .overlay { shape.strokeBorder(FitnessStyle.border) }
        .overlay(alignment: .bottomTrailing) {
            if linked {
                Image(systemName: "link")
                    .font(StrandFont.number(9, weight: .bold))
                    .foregroundStyle(FitnessStyle.superset)
                    .frame(width: 17, height: 17)
                    .background(FitnessStyle.card, in: Circle())
                    .offset(x: 5, y: 5)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The exercise card

/// An exercise's picture, name and line, with its controls at the right edge.
struct LiftCardHead<Trailing: View>: View {
    let name: String
    let detail: String
    var linked = false
    var large = true
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: NoopMetrics.space2) {
            LiftPicture(name: name, linked: linked)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name)
                    .font(large ? StrandFont.headline : StrandFont.subhead.weight(.semibold))
                    .foregroundStyle(FitnessStyle.textPrimary)
                Text(verbatim: detail)
                    .font(large ? FitnessStyle.detail : StrandFont.footnote.weight(.medium))
                    .foregroundStyle(FitnessStyle.textTertiary)
            }
            .lineLimit(1)
            .padding(.leading, NoopMetrics.space1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            trailing()
        }
    }
}

extension LiftCardHead where Trailing == EmptyView {
    init(name: String, detail: String, linked: Bool = false, large: Bool = true) {
        self.init(name: name, detail: detail, linked: linked, large: large) { EmptyView() }
    }
}

/// The white card on its see-through back, which carries the two footer buttons. `glass` lets the page's colour
/// through the card too.
struct LiftCard<Content: View, Footer: View>: View {
    var linked = false
    var radius = LiftMeasure.cardRadius
    var bottom: CGFloat = NoopMetrics.space4
    var glass = false
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, LiftMeasure.cardPadding)
                .padding(.top, NoopMetrics.space4)
                .padding(.bottom, bottom)
                .background(glass ? FitnessStyle.glass : FitnessStyle.card, in: shape)
                .fitnessLift(radius: glass ? 0 : 3, y: glass ? 0 : 1)
            footer()
        }
        .background(glass ? FitnessStyle.glass.opacity(0.5) : FitnessStyle.cardBack, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(linked ? FitnessStyle.superset : FitnessStyle.cardEdge) }
    }
}

extension LiftCard where Footer == EmptyView {
    init(linked: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.init(linked: linked, content: content) { EmptyView() }
    }
}

/// "Progression | + Add set", or "Unlink | + Add set" in a superset.
struct LiftFooter: View {
    let linked: Bool
    let canAdd: Bool
    let onProgression: () -> Void
    let onUnlink: () -> Void
    let onAdd: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if linked {
                button("Unlink", "personalhotspot.slash", action: onUnlink)
            } else {
                button("Progression", "chart.line.uptrend.xyaxis", action: onProgression)
            }
            Rectangle().fill(FitnessStyle.divider).frame(width: LiftMeasure.hairline, height: 18)
            button("Add Set", "plus", enabled: canAdd, action: onAdd)
        }
        .frame(height: 52)
    }

    private func button(_ label: LocalizedStringKey, _ symbol: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: NoopMetrics.space1 + 2) {
                Image(systemName: symbol).font(StrandFont.footnote.weight(.semibold)).accessibilityHidden(true)
                Text(label).font(FitnessStyle.detail).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(enabled ? FitnessStyle.textSecondary : FitnessStyle.restDay)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
        .disabled(!enabled)
    }
}

/// The round link between two cards, which joins them into a superset. Linked cards stand close, and part by
/// their own footer.
struct LiftLink: View {
    let linked: Bool
    let onLink: () -> Void

    var body: some View {
        if linked {
            Color.clear.frame(height: NoopMetrics.space3)
        } else {
            LiftRoundButton(symbol: "link", label: "Link as superset", size: 40, tint: FitnessStyle.textTertiary, action: onLink)
                .frame(maxWidth: .infinity)
                .frame(height: 80)
                .background { LiftFadingLine().padding(.horizontal, NoopMetrics.space4) }
        }
    }
}

struct LiftFadingLine: View {
    var body: some View {
        let clear = FitnessStyle.divider.opacity(0)
        LinearGradient(colors: [clear, FitnessStyle.divider, FitnessStyle.divider, clear], startPoint: .leading, endPoint: .trailing)
            .frame(height: LiftMeasure.hairline)
            .accessibilityHidden(true)
    }
}

// MARK: - Set rows

enum SetLook { case next, waiting, done }

/// A set's number, or a flame for a warm-up. Tapping it changes which of the two it is.
struct LiftSetNumber: View {
    let number: Int
    let warmup: Bool
    var look = SetLook.waiting
    var size = LiftMeasure.rowHeight
    var filled = false
    var onToggle: (() -> Void)?

    var body: some View {
        if let onToggle {
            Button(action: onToggle) { circle }
                .tapButtonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityHint("Change between warm-up and working set")
        } else {
            circle.accessibilityElement().accessibilityLabel(label)
        }
    }

    private var label: LocalizedStringKey { warmup ? "Warm-up set" : "Set \(number)" }

    private var circle: some View {
        ZStack {
            if warmup {
                Image(systemName: "flame.fill").font(StrandFont.number(size * 0.4)).foregroundStyle(FitnessStyle.warmup)
            } else {
                Text(verbatim: "\(number)")
                    .font(StrandFont.number(size < LiftMeasure.rowHeight ? 15 : 16, weight: .medium))
                    .foregroundStyle(look == .done ? FitnessStyle.doneText : look == .next ? FitnessStyle.textPrimary : FitnessStyle.textSecondary)
            }
        }
        .frame(width: size, height: size)
        .background(look == .done ? FitnessStyle.doneFill : filled ? FitnessStyle.inputFill : .clear, in: Circle())
        .overlay {
            if look != .done, warmup || !filled {
                Circle().strokeBorder(warmup ? FitnessStyle.warmup : look == .next ? FitnessStyle.textPrimary : FitnessStyle.border,
                                      lineWidth: look == .next ? LiftMeasure.heavyLine : LiftMeasure.hairline)
            }
        }
        .contentShape(Circle())
    }
}

/// A number that can be typed into in place. The whole text is selected on tap (`selectsNumbersOnFocus`), so typing
/// replaces it, and `onChange` gets every keystroke, so nothing typed is lost when the screen closes. Blank gives the
/// planned number back.
struct LiftNumberBox: View {
    let text: String
    var unit: String?
    let label: Text
    var look = SetLook.waiting
    var decimal = false
    var font = StrandFont.number(16)
    /// Number at the left edge and unit at the right, instead of both in the middle.
    var spread = false
    let onChange: (String) -> Void

    @FocusState private var focused: Bool
    /// What is being typed. The stored number is never written back into a field in use: "45." would lose its point.
    @State private var editing: String?

    var body: some View {
        HStack(spacing: 3) {
            TextField("", text: Binding(get: { editing ?? text }, set: typed))
                .font(font)
                .foregroundStyle(look == .done ? FitnessStyle.doneText : FitnessStyle.textPrimary)
                .tint(FitnessStyle.superset)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .multilineTextAlignment(.center)
                .focused($focused)
                .fixedSize()
                .frame(minWidth: 14)
                .accessibilityLabel(label)
            if spread { Spacer(minLength: 0) }
            if let unit {
                Text(verbatim: unit)
                    .font(FitnessStyle.detail)
                    .foregroundStyle(look == .done ? FitnessStyle.doneText : FitnessStyle.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, spread ? 14 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: focused) { _, now in editing = now ? text : nil }
    }

    private func typed(_ next: String) {
        guard focused else { return }
        let clean = String(next.filter { $0.isNumber || $0 == ":" || (decimal && ($0 == "." || $0 == ",")) }.prefix(7))
        guard clean != editing else { return }
        editing = clean
        if clean != text { onChange(clean) }
    }
}

extension View {
    /// The outlined box a set's weight or reps sit in.
    func setBox(_ look: SetLook, height: CGFloat = LiftMeasure.rowHeight) -> some View {
        let shape = RoundedRectangle(cornerRadius: LiftMeasure.boxRadius, style: .continuous)
        return frame(maxWidth: .infinity).frame(height: height)
            .background(look == .done ? FitnessStyle.doneFill : .clear, in: shape)
            .overlay {
                if look != .done {
                    shape.strokeBorder(look == .next ? FitnessStyle.textPrimary : FitnessStyle.border,
                                       lineWidth: look == .next ? LiftMeasure.heavyLine : LiftMeasure.hairline)
                }
            }
    }

    /// Selects a number the moment its box is tapped, and puts Done over the number pad, which has no return key.
    /// Once per page: every box on it is served.
    func liftNumberEntry() -> some View { modifier(LiftNumberEntry()) }
}

private struct LiftNumberEntry: ViewModifier {
    @State private var typing = false

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
                guard let field = note.object as? UITextField, field.keyboardType == .decimalPad || field.keyboardType == .numberPad else {
                    typing = false
                    return
                }
                typing = true
                DispatchQueue.main.async {
                    field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
            // Drawn here instead of as a keyboard toolbar, which does not always show in a sheet.
            .overlay(alignment: .bottomTrailing) {
                if typing {
                    Button {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    } label: {
                        Text("Done")
                            .font(StrandFont.subhead.weight(.semibold))
                            .foregroundStyle(FitnessStyle.onSolid)
                            .padding(.horizontal, FitnessStyle.pagePadding)
                            .frame(height: 40)
                            .liftSurface(Capsule(), fill: FitnessStyle.solid, edge: false)
                    }
                    .tapButtonStyle(.plain)
                    .padding(NoopMetrics.space3)
                }
            }
    }
}

extension View {
    /// Floats `bar` at the page's foot and leaves it there, under the keyboard, while something is typed.
    func liftFoot<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        overlay {
            bar().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).ignoresSafeArea(.keyboard)
        }
    }
}

/// What a weight box does with typed text: kilograms, or nil for blank.
func typedKilograms(_ text: String, _ units: UnitSystem) -> Double? {
    LiftFormat.number(text).flatMap { $0 >= 0 ? LiftFormat.kilograms(fromDisplay: $0, system: units) : nil }
}

func typedReps(_ text: String) -> Int? { LiftFormat.number(text).flatMap { Int(exactly: $0.rounded()) } }

func weightText(_ kg: Double?, _ units: UnitSystem) -> String {
    kg.map { LiftFormat.trim(LiftFormat.display(fromKilograms: $0, system: units)) } ?? "—"
}

// MARK: - Tables of numbers

/// One line of a read-only table: a template before it starts, a summary, or an earlier workout.
struct LiftTableRow: Equatable {
    var warmup: Bool
    var weightKg: Double?
    var reps: Int?
    var rest: String?
}

struct LiftHeadings: View {
    let rest: Bool
    let numberWidth: CGFloat
    @AppStorage(UnitPrefs.systemKey) private var unitRaw = UnitSystem.metric.rawValue

    var body: some View {
        HStack(spacing: NoopMetrics.space2) {
            heading(Text("SET")).frame(width: numberWidth)
            heading(Text(verbatim: LiftFormat.weightUnit(liftUnits(unitRaw)).uppercased())).frame(maxWidth: .infinity)
            heading(Text("REPS")).frame(maxWidth: .infinity)
            if rest { heading(Text("REST")).frame(maxWidth: .infinity) }
        }
    }

    private func heading(_ text: Text) -> some View {
        text.font(StrandFont.caption.weight(.semibold)).foregroundStyle(FitnessStyle.textTertiary).lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// Grey boxes under SET, KG, REPS and REST.
struct LiftTable: View {
    let rows: [LiftTableRow]
    let rest: Bool
    @AppStorage(UnitPrefs.systemKey) private var unitRaw = UnitSystem.metric.rawValue

    var body: some View {
        VStack(spacing: NoopMetrics.space2) {
            LiftHeadings(rest: rest, numberWidth: 30)
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(spacing: NoopMetrics.space2) {
                    LiftSetNumber(number: rows.prefix(i + 1).filter { !$0.warmup }.count, warmup: row.warmup, size: 30, filled: true)
                    cell(weightText(row.weightKg, liftUnits(unitRaw)))
                    cell(row.reps.map(String.init) ?? "—", unit: "reps")
                    if rest { cell(row.rest ?? "—:—") }
                }
            }
        }
    }

    private func cell(_ text: String, unit: LocalizedStringKey? = nil) -> some View {
        HStack(spacing: 3) {
            Text(verbatim: text).font(StrandFont.number(15)).foregroundStyle(FitnessStyle.textPrimary)
            if let unit { Text(unit).font(FitnessStyle.detail).foregroundStyle(FitnessStyle.textTertiary) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .frame(height: 33)
        .background(FitnessStyle.inputFill, in: RoundedRectangle(cornerRadius: LiftMeasure.boxRadius, style: .continuous))
    }
}

// MARK: - Clock

/// A clock that redraws itself once a second and nothing around it. Screens that redrew whole on a tick once got the
/// app killed for background work.
struct LiftClock: View {
    let seconds: (Int) -> Int

    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970)), by: 1)) { context in
            Text(verbatim: LiftFormat.clock(seconds(Int(context.date.timeIntervalSince1970))))
        }
    }
}

// MARK: - Pages and pop-ups

extension View {
    /// The colour a lifting page stands on. `glow` is what it turns into towards its foot.
    func liftPage(_ page: Color = FitnessStyle.sheet, glow: Color? = nil) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background {
                LinearGradient(stops: [.init(color: page, location: 0), .init(color: page, location: 0.45), .init(color: glow ?? page, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
    }

    /// "Are you sure?": what is about to happen, a way back, and the red button.
    func liftConfirm(_ shown: Binding<Bool>, body: LocalizedStringKey, action: LocalizedStringKey, onConfirm: @escaping () -> Void) -> some View {
        liftPopup(shown) { LiftConfirm(message: body, action: action, shown: shown, onConfirm: onConfirm) { EmptyView() } }
    }

    func liftPopup<Popup: View>(_ shown: Binding<Bool>, @ViewBuilder popup: @escaping () -> Popup) -> some View {
        overlay {
            ZStack {
                if shown.wrappedValue {
                    Color.black.opacity(0.35).ignoresSafeArea()
                        .onTapGesture { shown.wrappedValue = false }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    popup().transition(.scale(scale: 0.94).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.18), value: shown.wrappedValue)
        }
    }
}

struct LiftConfirm<Extra: View>: View {
    let message: LocalizedStringKey
    let action: LocalizedStringKey
    @Binding var shown: Bool
    let onConfirm: () -> Void
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                Text("Are you sure?").font(StrandFont.headline).foregroundStyle(FitnessStyle.textPrimary).accessibilityAddTraits(.isHeader)
                Text(message).font(StrandFont.subhead).foregroundStyle(FitnessStyle.textSecondary)
                extra()
            }
            .padding(.horizontal, NoopMetrics.space3)
            .padding(.top, NoopMetrics.space2)
            HStack(spacing: 10) {
                button("Cancel", FitnessStyle.textPrimary) { shown = false }
                button(action, FitnessStyle.danger) { shown = false; onConfirm() }
            }
            .padding(.top, NoopMetrics.space5)
        }
        .padding(NoopMetrics.space4)
        .frame(maxWidth: 320)
        .liftSurface(RoundedRectangle(cornerRadius: LiftMeasure.sheetRadius, style: .continuous))
        .padding(NoopMetrics.space6)
        .accessibilityAddTraits(.isModal)
    }

    private func button(_ label: LocalizedStringKey, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(StrandFont.subhead.weight(.medium))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, NoopMetrics.space2)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(FitnessStyle.controlFill, in: Capsule())
                .contentShape(Capsule())
        }
        .tapButtonStyle(.plain)
    }
}

/// A short sheet over a lifting page: a middle title, its content, and a Done pill.
struct LiftMiniSheet<Content: View>: View {
    let title: Text
    var page = FitnessStyle.sheetPlain
    var detents: Set<PresentationDetent> = [.medium, .large]
    var onDone: (() -> Void)?
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            title
                .font(StrandFont.headline)
                .foregroundStyle(FitnessStyle.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 28)
                .padding(.horizontal, FitnessStyle.pagePadding)
                .padding(.bottom, NoopMetrics.space4)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) { content() }
                    .padding(.horizontal, FitnessStyle.pagePadding)
                    .padding(.bottom, NoopMetrics.space4)
            }
            LiftPill("Done", solid: true) { onDone?(); dismiss() }
                .padding(.horizontal, FitnessStyle.pagePadding)
                .padding(.vertical, NoopMetrics.space3)
        }
        .liftPage(page)
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(LiftMeasure.sheetRadius)
    }
}
#endif
