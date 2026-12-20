// ExerciseLibrary.swift — the user's own sets, named and not yet named, that `ExerciseMatcher` learns from.
//
// Every set the workout-motion detector finishes is kept here with its fingerprint, first unnamed. When
// the user names it, it becomes an example for that exercise. Each exercise keeps at most
// `ExerciseMatcher.examplesPerExercise` examples (the most recently named win) and at most
// `pendingLimit` sets wait to be named, so the library levels off at a few megabytes however long it is
// used. Only fingerprints and set times are kept here; the raw motion stays in the raw-data session the
// set came from, where the user can export or delete it.
//
// Twin of Kotlin `com.noop.analytics.ExerciseLibrary`; both read and write the same JSON.

import Foundation

/// The user's set library and the edits made to it. Twin of Kotlin `ExerciseLibrary`.
public enum ExerciseLibrary {
    /// One detected set.
    public struct Entry: Codable, Equatable {
        public let id: String
        /// Catalog id once named, nil while waiting.
        public var exerciseId: String?
        /// Unix seconds the set ended.
        public let createdAt: Int64
        /// Unix seconds it was named, nil while waiting.
        public var namedAt: Int64?
        /// The raw-data session holding this set's motion.
        public let sessionId: String
        public let startMs: Int64
        public let endMs: Int64
        public let reps: Int
        public let vector: [Double]

        public init(id: String, exerciseId: String?, createdAt: Int64, namedAt: Int64?, sessionId: String,
                    startMs: Int64, endMs: Int64, reps: Int, vector: [Double]) {
            self.id = id; self.exerciseId = exerciseId; self.createdAt = createdAt; self.namedAt = namedAt
            self.sessionId = sessionId; self.startMs = startMs; self.endMs = endMs
            self.reps = reps; self.vector = vector
        }
    }

    /// Unnamed sets kept waiting. The oldest go first.
    public static let pendingLimit = 200

    /// Add a newly detected set, unnamed. Twin of Kotlin `ExerciseLibrary.adding`.
    public static func adding(_ entry: Entry, to entries: [Entry]) -> [Entry] {
        var out = entries.filter { $0.id != entry.id }
        var fresh = entry
        fresh.exerciseId = nil
        fresh.namedAt = nil
        out.append(fresh)
        return capped(out)
    }

    /// Name (or rename) a set. Passing nil puts it back to waiting. Twin of Kotlin `ExerciseLibrary.naming`.
    public static func naming(_ id: String, as exerciseId: String?, at now: Int64, in entries: [Entry]) -> [Entry] {
        capped(entries.map { e in
            guard e.id == id else { return e }
            var named = e
            named.exerciseId = exerciseId
            named.namedAt = exerciseId == nil ? nil : now
            return named
        })
    }

    /// Drop a set. Twin of Kotlin `ExerciseLibrary.removing`.
    public static func removing(_ id: String, from entries: [Entry]) -> [Entry] {
        entries.filter { $0.id != id }
    }

    /// The named sets as matcher examples. Twin of Kotlin `ExerciseLibrary.examples`.
    public static func examples(_ entries: [Entry]) -> [ExerciseMatcher.Example] {
        entries.compactMap { e in e.exerciseId.map { ExerciseMatcher.Example(exerciseId: $0, vector: e.vector) } }
    }

    /// Exercise ids by when the user last named one, most recent first, each once.
    /// Twin of Kotlin `ExerciseLibrary.recentExerciseIds`.
    public static func recentExerciseIds(_ entries: [Entry]) -> [String] {
        var latest: [String: Int64] = [:]
        for e in entries {
            guard let ex = e.exerciseId, let at = e.namedAt else { continue }
            if let current = latest[ex], current >= at { continue }
            latest[ex] = at
        }
        return latest.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    /// Keep the newest `examplesPerExercise` per exercise and the newest `pendingLimit` unnamed sets,
    /// in their original order. Twin of Kotlin `ExerciseLibrary.capped`.
    public static func capped(_ entries: [Entry]) -> [Entry] {
        var groups: [String: [Entry]] = [:]
        for e in entries { groups[e.exerciseId ?? "", default: []].append(e) }
        var keep = Set<String>()
        for (key, group) in groups {
            let limit = key.isEmpty ? pendingLimit : ExerciseMatcher.examplesPerExercise
            let newest = group.sorted {
                let a = $0.namedAt ?? $0.createdAt, b = $1.namedAt ?? $1.createdAt
                return a != b ? a > b : $0.id > $1.id
            }
            for e in newest.prefix(limit) { keep.insert(e.id) }
        }
        return entries.filter { keep.contains($0.id) }
    }

    /// Read the library file; a missing or damaged file is an empty library.
    /// Twin of Kotlin `ExerciseLibrary.decode`.
    public static func decode(_ data: Data) -> [Entry] {
        (try? JSONDecoder().decode(File.self, from: data))?.sets ?? []
    }

    /// The library file's bytes. Twin of Kotlin `ExerciseLibrary.encode`.
    public static func encode(_ entries: [Entry]) -> Data {
        (try? JSONEncoder().encode(File(version: 1, sets: entries))) ?? Data()
    }

    private struct File: Codable {
        let version: Int
        let sets: [Entry]
    }
}
