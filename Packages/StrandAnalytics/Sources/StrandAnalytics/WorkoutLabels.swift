// WorkoutLabels.swift — what the user says happened in a recorded workout, span by span.
//
// A label marks one stretch of a workout's raw motion either as an exercise with a rep count, or as not
// an exercise. It is the ground truth a later model learns from, and it is how the user fixes the two
// mistakes the rep counter makes: a set it missed, such as push-ups, and a set it found in walking
// about. Labels only point at the raw-data session that holds the motion; the motion itself stays there.
//
// Twin of Kotlin `com.noop.analytics.WorkoutLabels`; both read and write the same JSON.

import Foundation

/// The user's labels on recorded workouts and the edits made to them. Twin of Kotlin `WorkoutLabels`.
public enum WorkoutLabels {
    /// One labelled stretch of a workout.
    public struct Label: Codable, Equatable {
        public let id: String
        /// The raw-data session holding the motion.
        public let sessionId: String
        /// Unix milliseconds, start inclusive.
        public let startMs: Int64
        /// Unix milliseconds, after `startMs`.
        public let endMs: Int64
        /// Catalog id of the exercise, nil when the stretch was not an exercise.
        public let exerciseId: String?
        /// Reps the user counted; stored as 0 when not an exercise.
        public let reps: Int
        /// Unix seconds the label was made.
        public let createdAt: Int64

        public init(id: String, sessionId: String, startMs: Int64, endMs: Int64, exerciseId: String?,
                    reps: Int, createdAt: Int64) {
            self.id = id; self.sessionId = sessionId; self.startMs = startMs; self.endMs = endMs
            self.exerciseId = exerciseId; self.reps = reps; self.createdAt = createdAt
        }

        public var isExercise: Bool { exerciseId != nil }
    }

    /// Most reps a label may claim; anything above is a typing slip.
    public static let maximumReps = 999

    /// Add a label. Whatever it overlaps in the same session is replaced, so one stretch never carries
    /// two answers. A label with no length, or too many reps, is refused and the list returned unchanged.
    /// Twin of Kotlin `WorkoutLabels.adding`.
    public static func adding(_ added: Label, to labels: [Label]) -> [Label] {
        guard added.endMs > added.startMs, added.reps <= maximumReps else { return labels }
        let label = cleaned(added)
        let kept = labels.filter { other in
            other.id != label.id
                && !(other.sessionId == label.sessionId && other.startMs < label.endMs && label.startMs < other.endMs)
        }
        return ordered(kept + [label])
    }

    /// Drop a label. Twin of Kotlin `WorkoutLabels.removing`.
    public static func removing(_ id: String, from labels: [Label]) -> [Label] {
        labels.filter { $0.id != id }
    }

    /// Drop every label on one session, when its workout is deleted. Twin of Kotlin `WorkoutLabels.removingSession`.
    public static func removingSession(_ sessionId: String, from labels: [Label]) -> [Label] {
        labels.filter { $0.sessionId != sessionId }
    }

    /// One session's labels, earliest first. Twin of Kotlin `WorkoutLabels.inSession`.
    public static func inSession(_ sessionId: String, _ labels: [Label]) -> [Label] {
        ordered(labels.filter { $0.sessionId == sessionId })
    }

    /// The label that speaks for a detected set: the one covering at least half of it, the most covering
    /// first, the earlier on a tie. Nil when none does. Twin of Kotlin `WorkoutLabels.covering`.
    public static func covering(sessionId: String, startMs: Int64, endMs: Int64, in labels: [Label]) -> Label? {
        let length = max(endMs - startMs, 1)
        var best: (label: Label, overlap: Int64)?
        for label in inSession(sessionId, labels) {
            let overlap = min(endMs, label.endMs) - max(startMs, label.startMs)
            guard overlap * 2 >= length, overlap > 0 else { continue }
            if best == nil || overlap > best!.overlap { best = (label, overlap) }
        }
        return best?.label
    }

    /// Read the labels file; a missing or damaged file is no labels. Twin of Kotlin `WorkoutLabels.decode`.
    public static func decode(_ data: Data) -> [Label] {
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return ordered(file.labels.filter { $0.endMs > $0.startMs }.map(cleaned))
    }

    /// The labels file's bytes, keys sorted. Twin of Kotlin `WorkoutLabels.encode`.
    public static func encode(_ labels: [Label]) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(File(version: 1, labels: ordered(labels)))) ?? Data()
    }

    /// No reps on a stretch that was not an exercise, and none below zero. Twin of Kotlin `WorkoutLabels.cleaned`.
    static func cleaned(_ label: Label) -> Label {
        .init(id: label.id, sessionId: label.sessionId, startMs: label.startMs, endMs: label.endMs,
              exerciseId: label.exerciseId, reps: label.exerciseId == nil ? 0 : max(0, label.reps),
              createdAt: label.createdAt)
    }

    /// By session, then start, then id, so the file and every list read the same way on both platforms.
    /// Twin of Kotlin `WorkoutLabels.ordered`.
    static func ordered(_ labels: [Label]) -> [Label] {
        labels.sorted {
            if $0.sessionId != $1.sessionId { return $0.sessionId < $1.sessionId }
            if $0.startMs != $1.startMs { return $0.startMs < $1.startMs }
            return $0.id < $1.id
        }
    }

    private struct File: Codable {
        let version: Int
        let labels: [Label]
    }
}
