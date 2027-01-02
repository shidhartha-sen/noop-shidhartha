#if os(iOS)
import SwiftUI
import StrandAnalytics
import StrandDesign
import WhoopStore

// After the last set: how hard it was, then what it came to. Android twin: `LiftFinishScreens.kt`.

// MARK: - Effort

/// "How was the workout?": one number from 1 to 10, set by turning the dial.
struct LiftEffortView: View {
    let saving: Bool
    let onBack: () -> Void
    let onSave: (Int) -> Void
    @State private var effort = 5

    var body: some View {
        VStack(spacing: 0) {
            Text("How was the workout?")
                .font(StrandFont.title2)
                .foregroundStyle(FitnessStyle.textPrimary)
                .accessibilityAddTraits(.isHeader)
            LiftEffortDial(effort: $effort)
                .frame(maxWidth: 312)
                .padding(.top, NoopMetrics.space6)
            Text(name)
                .font(StrandFont.number(26))
                .foregroundStyle(FitnessStyle.textPrimary)
                .padding(.top, NoopMetrics.space4)
            Text(detail)
                .font(StrandFont.subhead)
                .foregroundStyle(FitnessStyle.textSecondary)
                .frame(maxWidth: 290)
                .padding(.top, NoopMetrics.space2)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, FitnessStyle.pagePadding)
        .padding(.top, 108)
        .overlay(alignment: .topLeading) {
            LiftRoundButton(symbol: "arrow.left", label: "Back", action: onBack).disabled(saving).padding(NoopMetrics.space4)
        }
        .safeAreaInset(edge: .bottom) {
            LiftPill("Save and end workout", solid: true) { onSave(effort) }
                .disabled(saving)
                .padding(FitnessStyle.pagePadding)
        }
        .liftPage(glow: effort >= 6 ? FitnessStyle.sheetWarm : effort > 1 ? FitnessStyle.sheetGold : FitnessStyle.sheet)
        .animation(.easeInOut(duration: 0.25), value: effort)
    }

    private var name: LocalizedStringKey {
        switch effort {
        case 1: return "Very Easy"
        case 2: return "Easy"
        case 3: return "Comfortable"
        case 4: return "Moderate"
        case 5: return "Tiring"
        case 6: return "Somewhat Hard"
        case 7: return "Hard"
        case 8: return "Very Hard"
        case 9: return "Extremely Hard"
        default: return "Max Effort"
        }
    }

    private var detail: LocalizedStringKey {
        switch effort {
        case 1: return "Hardly any effort; you could go on all day."
        case 2: return "Light effort; breathing barely changes."
        case 3: return "Steady effort; you can talk freely."
        case 4: return "Breathing harder; you can still hold a conversation."
        case 5: return "Exerting; heavy breathing, hard to talk."
        case 6: return "Challenging effort, short of breath and speech is broken."
        case 7: return "Hard effort; you can only say a few words."
        case 8: return "Very hard effort; talking is out of reach."
        case 9: return "Close to your limit; little left in the tank."
        default: return "Everything you had; not one more rep."
        }
    }
}

private struct LiftEffortDial: View {
    @Binding var effort: Int
    private static let start = 130.0
    private static let sweep = 280.0
    private static let line: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            let size = geo.size.width
            Canvas { context, _ in draw(context, size) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { turn($0.location, size) })
                .overlay {
                    let color = FitnessStyle.effortColor(Double(effort))
                    Text(verbatim: "\(effort)")
                        .font(StrandFont.number(64))
                        .foregroundStyle(color)
                        .fitnessGlow(color)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .bottom) {
                    HStack {
                        Text(verbatim: "1")
                        Spacer()
                        Text(verbatim: "10")
                    }
                    .font(StrandFont.number(15, weight: .medium))
                    .foregroundStyle(FitnessStyle.textSecondary)
                    .frame(width: 124)
                    .padding(.bottom, 26)
                    .allowsHitTesting(false)
                }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Effort, from 1 to 10")
        .accessibilityValue(Text(verbatim: "\(effort)"))
        .accessibilityAdjustableAction { direction in
            effort = min(10, max(1, effort + (direction == .increment ? 1 : -1)))
        }
    }

    private func turn(_ at: CGPoint, _ size: CGFloat) {
        let angle = atan2(Double(at.y - size / 2), Double(at.x - size / 2)) * 180 / .pi
        var along = (angle - Self.start).truncatingRemainder(dividingBy: 360)
        if along < 0 { along += 360 }
        // In the gap at the foot, the nearer end wins.
        let turned = along <= Self.sweep ? along : along < (Self.sweep + 360) / 2 ? Self.sweep : 0
        let next = Int((1 + turned / Self.sweep * 9).rounded())
        guard next != effort else { return }
        effort = next
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func draw(_ context: GraphicsContext, _ size: CGFloat) {
        let center = CGPoint(x: size / 2, y: size / 2)
        let radius = size / 2 - Self.line / 2 - 4
        func arc(_ from: Double, _ to: Double) -> Path {
            Path { $0.addArc(center: center, radius: radius, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false) }
        }
        func disc(_ at: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2)) }

        context.stroke(arc(Self.start, Self.start + Self.sweep), with: .color(FitnessStyle.dialTrack),
                       style: StrokeStyle(lineWidth: Self.line, lineCap: .round))
        let filled = Self.sweep * Double(effort - 1) / 9
        // Short pieces, each in its own shade: a sweep gradient would tear where the circle closes.
        var done = 0.0
        while done < filled {
            let piece = arc(Self.start + done, Self.start + done + min(3.6, filled - done))
            context.stroke(piece, with: .color(FitnessStyle.effortColor(1 + 9 * done / Self.sweep)),
                           style: StrokeStyle(lineWidth: Self.line, lineCap: done == 0 ? .round : .butt))
            done += 3
        }
        for i in 0..<10 {
            let a = (Self.start + Self.sweep * Double(i) / 9) * .pi / 180
            let dot = CGPoint(x: center.x + radius * CGFloat(cos(a)), y: center.y + radius * CGFloat(sin(a)))
            if i == effort - 1 {
                context.fill(disc(CGPoint(x: dot.x, y: dot.y + 1.5), 14), with: .color(.black.opacity(0.13)))
                context.fill(disc(dot, 13), with: .color(.white))
                context.fill(disc(dot, 7), with: .color(FitnessStyle.effortColor(Double(effort))))
            } else {
                context.fill(disc(dot, 3.5), with: .color(.white))
            }
        }
    }
}

// MARK: - Summary

/// What the heart rate came to once the strap's readings are in. Nil parts are still waiting, or never measured.
struct LiftMeasured: Equatable {
    var strain: Double?
    var activeKcal: Double?
    var totalKcal: Double?

    init() {}

    /// Strain and energy as the app worked them out from heart rate. Active energy is the total less what resting
    /// would have used.
    init(_ row: WorkoutRow?, restingKcalPerSecond: Double) {
        strain = row?.strain
        totalKcal = row?.energyKcal
        activeKcal = totalKcal.map { max(0, $0 - restingKcalPerSecond * (row?.durationS ?? 0)) }
    }
}

struct LiftSummaryView: View {
    @ObservedObject var lift: LiftLogModel
    let summary: LiftSummary
    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var profile: ProfileStore
    @AppStorage(UnitPrefs.systemKey) private var unitRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.effortScaleKey) private var scaleRaw = EffortScale.hundred.rawValue
    @State private var stored: WorkoutRow?
    @State private var canUpdate = false
    @State private var deleting = false
    @State private var viewing = false
    /// Whether the big title has scrolled away, and the small one stands between the buttons.
    @State private var compact = false

    private var units: UnitSystem { liftUnits(unitRaw) }
    private var name: String { summary.session.programName ?? String(localized: "Strength") }
    private var started: String {
        let at = Date(timeIntervalSince1970: TimeInterval(summary.session.startTs))
        return at.formatted(.dateTime.month(.abbreviated).day()) + " · " + at.formatted(date: .omitted, time: .shortened)
    }
    private var measured: LiftMeasured {
        LiftMeasured(stored, restingKcalPerSecond: Calories.restingKcalPerS(
            Calories.resolveCoeffs(profile.sex), weightKg: profile.weightKg, heightCm: profile.heightCm, age: Double(profile.age)))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: NoopMetrics.space3) {
                VStack(spacing: 2) {
                    Text(verbatim: "👏").font(StrandFont.number(48)).accessibilityHidden(true)
                    Text(verbatim: name)
                        .font(StrandFont.title2)
                        .foregroundStyle(FitnessStyle.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.top, NoopMetrics.space2)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: started).font(FitnessStyle.detail).foregroundStyle(FitnessStyle.textTertiary)
                }
                .padding(.bottom, 36)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(key: LiftTitleBottom.self, value: geo.frame(in: .named("liftSummary")).maxY)
                    }
                }
                strainCard
                figuresCard
                ForEach(Array(summary.exercises.enumerated()), id: \.offset) { _, exercise in
                    LiftCard {
                        LiftCardHead(name: exercise.name, detail: LiftPictures.line(exercise.name, sets: exercise.sets.count), large: false)
                        LiftTable(rows: exercise.sets.map { set in
                            LiftTableRow(warmup: set.isWarmup, weightKg: set.weightKg, reps: set.reps,
                                         rest: set.restSec.flatMap { $0 > 0 ? LiftFormat.rest($0) : nil })
                        }, rest: true)
                        .padding(.top, NoopMetrics.space3)
                    }
                }
            }
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.top, 72)
            .padding(.bottom, 190)
        }
        .coordinateSpace(name: "liftSummary")
        .onPreferenceChange(LiftTitleBottom.self) { compact = $0 < 76 }
        .overlay(alignment: .top) { bar }
        .overlay(alignment: .bottom) { foot }
        .background(alignment: .top) { LiftConfetti().frame(height: 330) }
        .liftPage()
        .task(id: repo.refreshSeq) { await load() }
        .task(id: lift.revision) { canUpdate = await lift.canUpdateTemplate(summary) }
        .sheet(isPresented: $viewing) {
            NavigationStack { WorkoutDetailView(row: stored ?? summary.workout) }
                .noopSheetPresentation(largeFirst: true)
        }
        .liftConfirm($deleting, body: "This removes the workout and its sets for good.", action: "Delete workout") {
            Task { await lift.delete(summary); lift.closeAll() }
        }
    }

    private func load() async {
        let days = max(2, (Int(Date().timeIntervalSince1970) - summary.session.startTs) / 86_400 + 2)
        stored = await repo.workoutRows(days: days).first { $0.startTs == summary.session.startTs && $0.sport == summary.session.sport }
    }

    private var bar: some View {
        HStack(spacing: NoopMetrics.space2) {
            LiftRoundButton(symbol: "xmark", label: "Close") { lift.closeAll() }
            VStack(spacing: 0) {
                Text(verbatim: name).font(StrandFont.subhead.weight(.semibold)).foregroundStyle(FitnessStyle.textPrimary)
                Text(verbatim: started).font(StrandFont.caption).foregroundStyle(FitnessStyle.textTertiary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .opacity(compact ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: compact)
            .accessibilityHidden(true)
            LiftRoundButton(symbol: "trash", label: "Delete workout", fill: FitnessStyle.finishFill, tint: FitnessStyle.finishText) { deleting = true }
        }
        .padding(NoopMetrics.space4)
    }

    private var foot: some View {
        VStack(spacing: NoopMetrics.space3) {
            LiftPill("Done", solid: true) { lift.closeAll() }
            HStack(spacing: NoopMetrics.space3) {
                if canUpdate { LiftPill("Update template") { Task { await lift.updateTemplate(summary) } } }
                LiftPill("View activity") { viewing = true }
            }
        }
        .padding(NoopMetrics.space4)
    }

    /// The workout's strain in the user's own scale, inside a ring filled as far as it goes.
    private var strainCard: some View {
        LiftCard {
            HStack(spacing: NoopMetrics.space4) {
                ZStack {
                    Circle().stroke(FitnessStyle.ringTrack, lineWidth: 5)
                    if let strain = measured.strain {
                        Circle().trim(from: 0, to: min(1, strain / 100))
                            .stroke(FitnessStyle.warmup, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Text(verbatim: measured.strain.map { "\(Int(UnitFormatter.effortValue($0, scale: EffortScale(rawValue: scaleRaw) ?? .hundred).rounded()))" } ?? "—")
                        .font(StrandFont.number(18))
                        .foregroundStyle(FitnessStyle.warmup)
                }
                .padding(2.5)
                .frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Activity Strain").font(StrandFont.headline).foregroundStyle(FitnessStyle.textPrimary)
                    Text(strainLine).font(FitnessStyle.detail).foregroundStyle(FitnessStyle.textTertiary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var strainLine: LocalizedStringKey {
        guard let strain = measured.strain else { return "Waiting for heart rate from your strap" }
        switch UnitFormatter.effortValue(strain, scale: .whoop) {
        case ..<10: return "Little physical demand"
        case ..<14: return "Moderate physical demand"
        case ..<18: return "High physical demand"
        default: return "All-out effort"
        }
    }

    private var figuresCard: some View {
        LiftCard {
            Grid(alignment: .leading, horizontalSpacing: 36, verticalSpacing: NoopMetrics.space4) {
                GridRow {
                    figure("Active Duration", LiftFormat.clock(summary.activeSeconds))
                    figure("Total Duration", LiftFormat.clock(summary.seconds))
                }
                GridRow {
                    figure("Total Reps", "\(summary.totalReps)")
                    figure("Total Weight", LiftFormat.trim(LiftFormat.display(fromKilograms: summary.totalKg, system: units).rounded()),
                           unit: LiftFormat.weightUnit(units))
                }
                GridRow {
                    figure("Active Energy", measured.activeKcal.map { "\(Int($0.rounded()))" } ?? "—", unit: String(localized: "kcal"))
                    figure("Total Energy", measured.totalKcal.map { "\(Int($0.rounded()))" } ?? "—", unit: String(localized: "kcal"))
                }
            }
        }
    }

    private func figure(_ name: LocalizedStringKey, _ value: String, unit: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(FitnessStyle.detail).foregroundStyle(FitnessStyle.textTertiary)
            HStack(alignment: .firstTextBaseline, spacing: NoopMetrics.space1) {
                Text(verbatim: value).font(StrandFont.number(24)).foregroundStyle(FitnessStyle.textPrimary)
                if let unit { Text(verbatim: unit).font(FitnessStyle.detail).foregroundStyle(FitnessStyle.textTertiary) }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct LiftTitleBottom: PreferenceKey {
    static let defaultValue: CGFloat = 1000
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Paper falling once, then lying where it landed, faint. Held still when the system asks for less motion.
private struct LiftConfetti: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    @State private var begun = Date()
    @State private var landed = false
    private static let fall = 2.6

    private struct Bit {
        let x, height, pace, sway, turn, size: Double
    }

    private static let bits: [Bit] = {
        var seed: UInt64 = 7
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(UInt64(1) << 31)
        }
        return (0..<90).map { _ in Bit(x: next(), height: next(), pace: next(), sway: next(), turn: next(), size: next()) }
    }()

    var body: some View {
        Group {
            // Once it has landed the clock is gone, not paused: a paused one keeps the screen redrawing.
            if landed || motion.poseStill(reduceMotion) {
                paper(1)
            } else {
                TimelineView(.animation) { timeline in
                    paper(min(1, timeline.date.timeIntervalSince(begun) / Self.fall))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            begun = Date()
            try? await Task.sleep(nanoseconds: UInt64((Self.fall + 0.2) * 1_000_000_000))
            landed = true
        }
    }

    private func paper(_ time: Double) -> some View {
        Canvas { context, size in
            for (i, bit) in Self.bits.enumerated() {
                // Each bit starts above the sheet, falls at its own pace, and stays at its own height.
                let t = min(1, time * (1.2 + bit.pace))
                let rest = bit.height * bit.height * size.height
                let y = -20 + (rest + 20) * (1 - (1 - t) * (1 - t))
                let x = bit.x * size.width + sin((t * 2 + bit.sway) * 2 * .pi) * 10 * (1 - t)
                var turned = context
                turned.translateBy(x: x, y: y)
                turned.rotate(by: .degrees(bit.turn * 360 + 300 * (1 - t)))
                turned.fill(Path(CGRect(x: 0, y: 0, width: 4 + 6 * bit.size, height: 7 + 5 * bit.pace)),
                            with: .color(FitnessStyle.confetti[i % FitnessStyle.confetti.count].opacity(1 - 0.6 * bit.height)))
            }
        }
    }
}
#endif
