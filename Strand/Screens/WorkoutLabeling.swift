import SwiftUI
import StrandAnalytics
import StrandDesign

// Labelling a recorded workout (Experimental workout motion). Your exercises lists the workouts recorded
// with motion; opening one shows its motion second by second, with the sets the detector found shaded.
// Tapping the strip selects the burst of movement under the finger and dragging selects any stretch.
// The selection is then labelled as an exercise with its reps, which is how a set the detector missed,
// such as push-ups, gets recorded, or as not an exercise, which is how a set found in walking about is
// struck off. Labels are what a personal model will later learn from. Twin of Android's
// `WorkoutLabeling.kt`.

/// The workouts recorded with motion, newest first, each opening its labelling screen.
struct RecordedWorkoutsSection: View {
    @ObservedObject var library: ExerciseLibraryStore
    @ObservedObject var recordings: RawDataSessionStore

    var body: some View {
        let recorded = recordings.sessions
            .filter { $0.endedAtMs != nil && $0.comment.hasPrefix(WorkoutMotionRecorder.commentPrefix) }
            .sorted { $0.startedAtMs > $1.startedAtMs }
        Section {
            if recorded.isEmpty {
                Text("Workouts you record show up here. Open one to add a set it missed or strike off one that was not exercise.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            ForEach(recorded) { session in
                NavigationLink {
                    WorkoutLabelView(session: session, library: library)
                } label: {
                    VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                        Text(Date(timeIntervalSince1970: TimeInterval(session.startedAtMs) / 1_000),
                             format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text(verbatim: String(session.comment.dropFirst(WorkoutMotionRecorder.commentPrefix.count)))
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                }
            }
        } header: {
            Text("Recorded workouts")
        }
    }
}

/// A stretch of a workout in unix milliseconds, start inclusive.
private struct Span: Equatable {
    let startMs: Int64
    let endMs: Int64
}

/// One recorded workout: its motion strip, the sets found in it, and the user's labels on it.
struct WorkoutLabelView: View {
    let session: RawDataSessionStore.Session
    @ObservedObject var library: ExerciseLibraryStore

    @State private var seconds: [Int64] = []
    @State private var swings: [Double] = []
    @State private var selection: Span?
    @State private var labelling = false

    private var startMs: Int64 { session.startedAtMs }
    private var endMs: Int64 { max(session.endedAtMs ?? session.startedAtMs, session.startedAtMs + 1_000) }

    var body: some View {
        let found = library.entries.filter { $0.sessionId == session.id }.sorted { $0.startMs < $1.startMs }
        let labels = library.labels(in: session.id)
        List {
            Section {
                MotionStrip(seconds: seconds, swings: swings, found: found, labels: labels,
                            startMs: startMs, endMs: endMs, selection: $selection)
                    .frame(height: 120)
                selectionControls
            } footer: {
                Text("Tap a burst of movement to select it, or drag across any stretch.")
            }
            Section {
                if found.isEmpty {
                    Text("It found no sets in this workout.")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                ForEach(found, id: \.id) { set in
                    Button { selection = Span(startMs: set.startMs, endMs: set.endMs) } label: {
                        FoundSetRow(set: set, library: library,
                                    label: WorkoutLabels.covering(sessionId: session.id, startMs: set.startMs,
                                                                  endMs: set.endMs, in: labels))
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Sets it found")
            }
            Section {
                if labels.isEmpty {
                    Text("Nothing labelled yet.")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                ForEach(labels, id: \.id) { label in
                    LabelRow(label: label, library: library)
                }
                .onDelete { offsets in offsets.map { labels[$0].id }.forEach { library.removeLabel($0) } }
            } header: {
                Text("Your labels")
            }
        }
        .navigationTitle("Label workout")
        .onAppear(perform: load)
        .sheet(isPresented: $labelling) {
            if let selection {
                LabelSetSheet(span: selection, sessionId: session.id, library: library,
                              defaultReps: defaultReps(for: selection, in: found)) {
                    self.selection = nil
                }
            }
        }
    }

    @ViewBuilder private var selectionControls: some View {
        if let selection {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                HStack {
                    Text(timeRange(selection))
                        .font(StrandFont.subhead).monospacedDigit()
                        .foregroundStyle(StrandPalette.textPrimary)
                    Spacer()
                    Button("Clear") { self.selection = nil }
                        .buttonStyle(.borderless)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                HStack(spacing: NoopMetrics.space2) {
                    Button("Label as exercise") { labelling = true }
                        .buttonStyle(.borderedProminent)
                        .tint(StrandPalette.accent)
                    Button("Not an exercise") {
                        library.label(sessionId: session.id, startMs: selection.startMs, endMs: selection.endMs,
                                      exerciseId: nil, reps: 0)
                        self.selection = nil
                    }
                    .buttonStyle(.bordered)
                    .tint(StrandPalette.textSecondary)
                }
            }
        } else {
            Text("Nothing selected")
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textTertiary)
        }
    }

    private func load() {
        let strip = ImuSessionFileStore.shared.motionStrip(session.id, from: Int(startMs / 1_000), to: Int(endMs / 1_000))
        seconds = strip.seconds
        swings = strip.g
    }

    /// The reps of the found set the selection covers, so fixing a count starts from what it counted.
    private func defaultReps(for span: Span, in found: [ExerciseLibrary.Entry]) -> Int {
        found.first { min($0.endMs, span.endMs) - max($0.startMs, span.startMs) > 0 }?.reps ?? 10
    }

    private func timeRange(_ span: Span) -> String {
        let style = Date.FormatStyle.dateTime.hour().minute().second()
        let from = Date(timeIntervalSince1970: TimeInterval(span.startMs) / 1_000).formatted(style)
        let to = Date(timeIntervalSince1970: TimeInterval(span.endMs) / 1_000).formatted(style)
        return "\(from) – \(to)"
    }
}

/// The workout's motion, one bar a second, with found sets shaded behind it, labels as a band along the
/// bottom, and the selection on top.
private struct MotionStrip: View {
    let seconds: [Int64]
    let swings: [Double]
    let found: [ExerciseLibrary.Entry]
    let labels: [WorkoutLabels.Label]
    let startMs: Int64
    let endMs: Int64
    @Binding var selection: Span?

    /// Swings above this fill the strip.
    private static let fullScaleG = 1.5
    private static let bandHeight: CGFloat = 6
    private static let dragSlop: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            Canvas { context, size in
                let barsHeight = size.height - Self.bandHeight - 2
                for set in found {
                    context.fill(Path(rect(set.startMs, set.endMs, y: 0, height: barsHeight, width: width)),
                                 with: .color(StrandPalette.accent.opacity(0.16)))
                }
                let barWidth = max(1, width / CGFloat(max((endMs - startMs) / 1_000, 1)))
                for (ts, g) in zip(seconds, swings) {
                    let h = CGFloat(min(g, Self.fullScaleG) / Self.fullScaleG) * barsHeight
                    context.fill(Path(CGRect(x: x(ts * 1_000, width), y: barsHeight - h, width: barWidth, height: h)),
                                 with: .color(StrandPalette.textSecondary))
                }
                for label in labels {
                    let color = label.isExercise ? StrandPalette.statusPositive : StrandPalette.textTertiary
                    context.fill(Path(rect(label.startMs, label.endMs, y: size.height - Self.bandHeight,
                                           height: Self.bandHeight, width: width)), with: .color(color))
                }
                if let selection {
                    let r = rect(selection.startMs, selection.endMs, y: 0, height: size.height, width: width)
                    context.fill(Path(r), with: .color(StrandPalette.accent.opacity(0.28)))
                    context.stroke(Path(r), with: .color(StrandPalette.accent), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard abs(value.translation.width) > Self.dragSlop else { return }
                        let a = ms(value.startLocation.x, width), b = ms(value.location.x, width)
                        selection = Span(startMs: min(a, b), endMs: max(a, b))
                    }
                    .onEnded { value in
                        guard abs(value.translation.width) <= Self.dragSlop else { return }
                        let span = WorkoutTimeline.span(around: ms(value.location.x, width) / 1_000,
                                                        seconds: seconds, g: swings)
                        selection = Span(startMs: span.startMs, endMs: span.endMs)
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Workout motion")
            .accessibilityHint("Tap a burst of movement to select it, or drag across any stretch.")
        }
    }

    private func x(_ atMs: Int64, _ width: CGFloat) -> CGFloat {
        CGFloat(atMs - startMs) / CGFloat(max(endMs - startMs, 1)) * width
    }

    private func ms(_ x: CGFloat, _ width: CGFloat) -> Int64 {
        let clamped = min(max(x, 0), width)
        return startMs + Int64(Double(clamped / max(width, 1)) * Double(endMs - startMs))
    }

    private func rect(_ from: Int64, _ to: Int64, y: CGFloat, height: CGFloat, width: CGFloat) -> CGRect {
        let a = x(from, width), b = x(to, width)
        return CGRect(x: a, y: y, width: max(b - a, 1), height: height)
    }
}

/// A set the detector found: when, how many reps, and what it is now known as.
private struct FoundSetRow: View {
    let set: ExerciseLibrary.Entry
    @ObservedObject var library: ExerciseLibraryStore
    let label: WorkoutLabels.Label?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                Text(Date(timeIntervalSince1970: TimeInterval(set.startMs) / 1_000), format: .dateTime.hour().minute().second())
                    .font(StrandFont.body).monospacedDigit()
                    .foregroundStyle(StrandPalette.textPrimary)
                Text(status)
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            Spacer()
            Text("\(set.reps) reps")
                .font(StrandFont.subhead).monospacedDigit()
                .foregroundStyle(StrandPalette.textSecondary)
        }
        .contentShape(Rectangle())
    }

    private var status: String {
        if let label, !label.isExercise { return String(localized: "Not an exercise") }
        if let id = label?.exerciseId ?? set.exerciseId { return library.name(of: id) }
        return String(localized: "No name yet")
    }
}

/// A label: the stretch it covers and what the user said it was.
private struct LabelRow: View {
    let label: WorkoutLabels.Label
    @ObservedObject var library: ExerciseLibraryStore

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                if let id = label.exerciseId {
                    Text(verbatim: library.name(of: id))
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                } else {
                    Text("Not an exercise")
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                }
                Text(Date(timeIntervalSince1970: TimeInterval(label.startMs) / 1_000), format: .dateTime.hour().minute().second())
                    .font(StrandFont.footnote).monospacedDigit()
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            Spacer()
            if label.isExercise {
                Text("\(label.reps) reps")
                    .font(StrandFont.subhead).monospacedDigit()
                    .foregroundStyle(StrandPalette.textSecondary)
            }
        }
    }
}

/// Label the selected stretch as an exercise: which one, and how many reps.
private struct LabelSetSheet: View {
    let span: Span
    let sessionId: String
    @ObservedObject var library: ExerciseLibraryStore
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var exerciseId: String?
    @State private var reps: Int
    @State private var picking = false

    init(span: Span, sessionId: String, library: ExerciseLibraryStore, defaultReps: Int, onSaved: @escaping () -> Void) {
        self.span = span
        self.sessionId = sessionId
        self.library = library
        self.onSaved = onSaved
        _reps = State(initialValue: min(max(defaultReps, 1), WorkoutLabels.maximumReps))
    }

    var body: some View {
        NavigationStack {
            Form {
                Button { picking = true } label: {
                    HStack {
                        Text("Exercise")
                            .foregroundStyle(StrandPalette.textPrimary)
                        Spacer()
                        if let exerciseId {
                            Text(verbatim: library.name(of: exerciseId))
                                .foregroundStyle(StrandPalette.textSecondary)
                        } else {
                            Text("Choose")
                                .foregroundStyle(StrandPalette.accent)
                        }
                    }
                    .font(StrandFont.body)
                }
                .buttonStyle(.plain)
                Stepper(value: $reps, in: 1...WorkoutLabels.maximumReps) {
                    Text("\(reps) reps")
                        .font(StrandFont.body).monospacedDigit()
                        .foregroundStyle(StrandPalette.textPrimary)
                }
            }
            .navigationTitle("Label as exercise")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let exerciseId else { return }
                        library.label(sessionId: sessionId, startMs: span.startMs, endMs: span.endMs,
                                      exerciseId: exerciseId, reps: reps)
                        onSaved()
                        dismiss()
                    }
                    .disabled(exerciseId == nil)
                }
            }
            .sheet(isPresented: $picking) {
                ExercisePickerSheet(entryId: nil, library: library) { exerciseId = $0 }
            }
        }
        #if os(macOS)
        .frame(width: 420, height: 260)
        #endif
    }
}
