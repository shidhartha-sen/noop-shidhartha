import SwiftUI
import StrandAnalytics
import StrandDesign

// Naming detected sets (Experimental workout motion). A finished set on the Tracking workout card, or one
// waiting in Your exercises, opens `ExercisePickerSheet`: a searchable list of the bundled exercise names
// with the matcher's best guesses on top. Picking one asks for a confirmation first, because every named
// set teaches the matcher, and a wrong name teaches it wrong. Twin of Android's `ExerciseNaming.kt`.

/// Pick the exercise a detected set was. `entryId` is its `ExerciseLibraryStore` entry. With `onChoose`
/// set the pick is handed back instead, for labelling a stretch the detector never made a set of.
struct ExercisePickerSheet: View {
    let entryId: String?
    @ObservedObject var library: ExerciseLibraryStore
    var onChoose: ((String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var chosen: ExerciseCatalog.Entry?

    private var entry: ExerciseLibrary.Entry? { entryId.flatMap { library.entry($0) } }

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    let guesses = suggested
                    if !guesses.isEmpty {
                        Section {
                            ForEach(guesses, id: \.id) { row($0) }
                        } header: {
                            Text("Suggested")
                        }
                    }
                    let recent = recentEntries(excluding: Set(guesses.map(\.id)))
                    if !recent.isEmpty {
                        Section {
                            ForEach(recent, id: \.id) { row($0) }
                        } header: {
                            Text("Recent")
                        }
                    }
                    Section {
                        ForEach(library.catalog, id: \.id) { row($0) }
                    } header: {
                        Text("All exercises")
                    }
                } else {
                    let results = library.search(query, guessFor: nil)
                    if results.isEmpty {
                        Text("No exercise matches \"\(query)\"")
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textSecondary)
                    } else {
                        ForEach(results, id: \.id) { row($0) }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search exercises")
            .navigationTitle("Name this set")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if let entryId, entry?.exerciseId != nil {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Clear name") {
                            library.name(entryId, as: nil)
                            dismiss()
                        }
                    }
                }
            }
            .alert(Text("Name this set \(chosen?.name ?? "")?"),
                   isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } })) {
                Button("Cancel", role: .cancel) { chosen = nil }
                Button("Name it") {
                    if let chosen {
                        if let onChoose { onChoose(chosen.id) } else if let entryId { library.name(entryId, as: chosen.id) }
                    }
                    chosen = nil
                    dismiss()
                }
            } message: {
                Text("Each set you name teaches the app what this exercise looks like on your wrist, so a wrong name teaches it wrong.")
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 620)
        #else
        .presentationDragIndicator(.visible)
        #endif
    }

    /// The matcher's three closest exercises for this set.
    private var suggested: [ExerciseCatalog.Entry] {
        guard let vector = entry?.vector, !vector.isEmpty else { return [] }
        let examples = ExerciseLibrary.examples(library.entries.filter { $0.id != entryId })
        let ids = ExerciseMatcher.ranked(vector, library: examples).prefix(3).map(\.exerciseId)
        return ids.compactMap { id in library.catalog.first { $0.id == id } }
    }

    private func recentEntries(excluding: Set<String>) -> [ExerciseCatalog.Entry] {
        ExerciseLibrary.recentExerciseIds(library.entries)
            .filter { !excluding.contains($0) }
            .prefix(5)
            .compactMap { id in library.catalog.first { $0.id == id } }
    }

    private func row(_ e: ExerciseCatalog.Entry) -> some View {
        Button { chosen = e } label: {
            ExerciseCatalogRow(entry: e, selected: entry?.exerciseId == e.id)
        }
        .buttonStyle(.plain)
    }
}

/// One catalog exercise: its name, and the muscle and equipment it is filed under.
struct ExerciseCatalogRow: View {
    let entry: ExerciseCatalog.Entry
    var selected = false

    var body: some View {
        HStack(spacing: NoopMetrics.space2) {
            VStack(alignment: .leading, spacing: NoopMetrics.space1) {
                Text(verbatim: entry.name)
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text(verbatim: [entry.muscle, entry.equipment].filter { !$0.isEmpty }
                        .map { $0.capitalized }.joined(separator: " · "))
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark")
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.accent)
                    .accessibilityLabel("Current name")
            }
        }
        .contentShape(Rectangle())
    }
}

/// Every set the app has kept: those waiting for a name, and the exercises named so far with how many
/// sets each has, plus how well the named sets name each other. Twin of Android's `ExerciseLibraryScreen`.
struct ExerciseLibraryView: View {
    @ObservedObject var library: ExerciseLibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var naming: String?
    @StateObject private var recordings = RawDataSessionStore()

    var body: some View {
        NavigationStack {
            List {
                accuracySection
                let pending = library.pending.sorted { $0.createdAt > $1.createdAt }
                Section {
                    if pending.isEmpty {
                        Text("Nothing to name. Sets you finish during a workout show up here.")
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                    ForEach(pending, id: \.id) { e in
                        Button { naming = e.id } label: { ExerciseSetRow(entry: e) }
                            .buttonStyle(.plain)
                    }
                    .onDelete { offsets in offsets.map { pending[$0].id }.forEach { library.remove($0) } }
                } header: {
                    Text("Waiting for a name")
                }
                Section {
                    ForEach(namedGroups, id: \.id) { group in
                        NavigationLink {
                            ExerciseSetsView(exerciseId: group.id, library: library)
                        } label: {
                            HStack {
                                Text(verbatim: library.name(of: group.id))
                                    .font(StrandFont.body)
                                    .foregroundStyle(StrandPalette.textPrimary)
                                Spacer()
                                Text("\(group.count) sets")
                                    .font(StrandFont.subhead).monospacedDigit()
                                    .foregroundStyle(StrandPalette.textSecondary)
                            }
                        }
                    }
                } header: {
                    Text("Named")
                }
                RecordedWorkoutsSection(library: library, recordings: recordings)
            }
            .navigationTitle("Your exercises")
            .onAppear { recordings.reload() }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
                if let naming { ExercisePickerSheet(entryId: naming, library: library) }
            }
        }
        #if os(macOS)
        .frame(width: 520, height: 640)
        #endif
    }

    private var namedGroups: [(id: String, count: Int)] {
        var counts: [String: Int] = [:]
        for e in library.entries { if let id = e.exerciseId { counts[id, default: 0] += 1 } }
        return counts.map { (id: $0.key, count: $0.value) }
            .sorted { library.name(of: $0.id).lowercased() < library.name(of: $1.id).lowercased() }
    }

    @ViewBuilder private var accuracySection: some View {
        let accuracy = library.accuracy
        Section {
            if accuracy.total == 0 {
                Text("Name sets of at least two different exercises and the app starts guessing the next one.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
            } else {
                Text("Named correctly: \(accuracy.correct) of \(accuracy.total)")
                    .font(StrandFont.subhead).monospacedDigit()
                    .foregroundStyle(StrandPalette.textPrimary)
                Text("When it was sure: right \(accuracy.confidentCorrect) of \(accuracy.confident)")
                    .font(StrandFont.footnote).monospacedDigit()
                    .foregroundStyle(StrandPalette.textSecondary)
                Text("Each named set is checked against all the others.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        } header: {
            Text("How well it knows you")
        }
    }
}

/// The sets named as one exercise. Tap one to rename it, swipe to forget it.
private struct ExerciseSetsView: View {
    let exerciseId: String
    @ObservedObject var library: ExerciseLibraryStore
    @State private var naming: String?

    var body: some View {
        let sets = library.entries.filter { $0.exerciseId == exerciseId }.sorted { $0.createdAt > $1.createdAt }
        List {
            ForEach(sets, id: \.id) { e in
                Button { naming = e.id } label: { ExerciseSetRow(entry: e) }
                    .buttonStyle(.plain)
            }
            .onDelete { offsets in offsets.map { sets[$0].id }.forEach { library.remove($0) } }
        }
        .navigationTitle(Text(verbatim: library.name(of: exerciseId)))
        .sheet(isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            if let naming { ExercisePickerSheet(entryId: naming, library: library) }
        }
    }
}

/// One kept set: when it was and how many reps.
private struct ExerciseSetRow: View {
    let entry: ExerciseLibrary.Entry

    var body: some View {
        HStack {
            Text(Date(timeIntervalSince1970: TimeInterval(entry.createdAt)),
                 format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
            Spacer()
            Text("\(entry.reps) reps")
                .font(StrandFont.subhead).monospacedDigit()
                .foregroundStyle(StrandPalette.textSecondary)
        }
        .contentShape(Rectangle())
    }
}
