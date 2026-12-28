import Combine
import Foundation
import StrandAnalytics

/// The on-device file behind `ExerciseLibrary`: every set the workout-motion detector finished, with its
/// fingerprint, named or waiting to be named, plus the bundled exercise catalog the names come from, and
/// the user's `WorkoutLabels` on recorded workouts. Experimental, behind the workout-motion toggle. Twin of Android's `ExerciseLibraryStore`.
@MainActor
final class ExerciseLibraryStore: ObservableObject {
    static let shared = ExerciseLibraryStore()

    @Published private(set) var entries: [ExerciseLibrary.Entry] = []
    /// What the user said happened in recorded workouts: missed sets and stretches that were not exercise.
    @Published private(set) var labels: [WorkoutLabels.Label] = []
    /// The bundled names, read once.
    let catalog: [ExerciseCatalog.Entry]
    private let catalogById: [String: ExerciseCatalog.Entry]
    private let file: URL
    private let labelsFile: URL

    /// `directory` overrides where the file lives, for tests.
    init(directory: URL? = nil, bundle: Bundle = .main) {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        let folder = directory ?? base.appendingPathComponent("OpenWhoop/WorkoutMotion", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appendingPathComponent("exercise-library.json")
        labelsFile = folder.appendingPathComponent("workout-labels.json")
        let catalogData = bundle.url(forResource: "ExerciseCatalog", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) } ?? Data()
        catalog = ExerciseCatalog.parse(catalogData)
        var byId: [String: ExerciseCatalog.Entry] = [:]
        for e in catalog { byId[e.id] = e }
        catalogById = byId
        entries = (try? Data(contentsOf: file)).map { ExerciseLibrary.decode($0) } ?? []
        labels = (try? Data(contentsOf: labelsFile)).map { WorkoutLabels.decode($0) } ?? []
    }

    /// The display name for a catalog id; the id itself if the catalog no longer has it.
    func name(of exerciseId: String) -> String { catalogById[exerciseId]?.name ?? exerciseId }

    func entry(_ id: String) -> ExerciseLibrary.Entry? { entries.first { $0.id == id } }

    /// Unnamed sets still worth naming here. One past the fingerprint limit is named from its workout.
    var pending: [ExerciseLibrary.Entry] { entries.filter { $0.exerciseId == nil && !$0.vector.isEmpty } }
    /// Whether the user has named any set, so there is something to recognise a new set by.
    var hasNamedExercises: Bool { entries.contains(where: \.isUserNamed) }

    /// Best guess for a fingerprint from the sets named so far.
    func match(_ vector: [Double]) -> ExerciseMatcher.Match? {
        ExerciseMatcher.match(vector, library: ExerciseLibrary.examples(entries))
    }

    /// The picker's list: the best guesses first when there is a set to guess for and nothing typed,
    /// then what was named most recently, then everything by name.
    func search(_ query: String, guessFor vector: [Double]?) -> [ExerciseCatalog.Entry] {
        var recent = ExerciseLibrary.recentExerciseIds(entries)
        if let vector, query.trimmingCharacters(in: .whitespaces).isEmpty {
            let guesses = ExerciseMatcher.ranked(vector, library: ExerciseLibrary.examples(entries))
                .prefix(3).map(\.exerciseId)
            recent = guesses + recent.filter { !guesses.contains($0) }
        }
        return ExerciseCatalog.search(query, in: catalog, recentIds: recent)
    }

    func add(_ entry: ExerciseLibrary.Entry) { commit(ExerciseLibrary.adding(entry, to: entries)) }

    func name(_ id: String, as exerciseId: String?) {
        commit(ExerciseLibrary.naming(id, as: exerciseId, at: Int64(Date().timeIntervalSince1970), in: entries))
    }

    func remove(_ id: String) { commit(ExerciseLibrary.removing(id, from: entries)) }

    /// Drop every set and label from one raw-data session, when the workout it belonged to is deleted.
    func removeSession(_ sessionId: String) {
        commit(entries.filter { $0.sessionId != sessionId })
        commitLabels(WorkoutLabels.removingSession(sessionId, from: labels))
    }

    /// One workout's labels, earliest first.
    func labels(in sessionId: String) -> [WorkoutLabels.Label] { WorkoutLabels.inSession(sessionId, labels) }

    /// Label a stretch of a workout: an exercise with its reps, or `exerciseId` nil for not an exercise.
    /// Replaces whatever label it overlaps.
    /// A set the detector found that the new label covers takes its answer: named for an exercise, or
    /// dropped when it was not an exercise. A set the user already named keeps its name.
    func label(sessionId: String, startMs: Int64, endMs: Int64, exerciseId: String?, reps: Int) {
        let added = WorkoutLabels.Label(id: UUID().uuidString, sessionId: sessionId, startMs: startMs, endMs: endMs,
                                        exerciseId: exerciseId, reps: reps,
                                        createdAt: Int64(Date().timeIntervalSince1970))
        commitLabels(WorkoutLabels.adding(added, to: labels))
        for found in entries where found.sessionId == sessionId {
            guard WorkoutLabels.covering(sessionId: sessionId, startMs: found.startMs, endMs: found.endMs,
                                         in: labels)?.id == added.id else { continue }
            if let exerciseId {
                name(found.id, as: exerciseId)
            } else if !found.isUserNamed {
                remove(found.id)
            }
        }
    }

    func removeLabel(_ id: String) { commitLabels(WorkoutLabels.removing(id, from: labels)) }

    /// The `labels.json` a workout's raw-data export carries.
    func labelsExport(_ sessionId: String) -> Data { WorkoutLabels.encode(labels(in: sessionId)) }

    var accuracy: ExerciseMatcher.Accuracy { ExerciseMatcher.leaveOneOut(ExerciseLibrary.examples(entries)) }

    private func commitLabels(_ next: [WorkoutLabels.Label]) {
        labels = next
        try? WorkoutLabels.encode(next).write(to: labelsFile, options: .atomic)
    }

    private func commit(_ next: [ExerciseLibrary.Entry]) {
        entries = next
        try? ExerciseLibrary.encode(next).write(to: file, options: .atomic)
    }
}
