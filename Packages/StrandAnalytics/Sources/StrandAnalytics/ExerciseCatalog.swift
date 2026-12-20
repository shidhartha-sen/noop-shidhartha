// ExerciseCatalog.swift — the names a user can give a detected set, and the search over them.
//
// The list is bundled with the app (`ExerciseCatalog.json`, built by `Tools/exercise_catalog.py` from the
// public-domain free-exercise-db). It is only names and tags: having a name here does not mean the app can
// recognise that exercise. `ExerciseMatcher` only knows what the user has named at least once.

import Foundation

/// The bundled exercise names and how the picker searches them. Twin of Kotlin `ExerciseCatalog`.
public enum ExerciseCatalog {
    /// One exercise as the picker lists it.
    public struct Entry: Codable, Equatable, Hashable {
        public let id: String
        public let name: String
        public let category: String
        public let equipment: String
        public let muscle: String

        public init(id: String, name: String, category: String, equipment: String, muscle: String) {
            self.id = id; self.name = name; self.category = category
            self.equipment = equipment; self.muscle = muscle
        }
    }

    /// Read the bundled JSON. Malformed input gives an empty list rather than a crash.
    /// Twin of Kotlin `ExerciseCatalog.parse`.
    public static func parse(_ data: Data) -> [Entry] {
        (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    /// The picker's list for what has been typed. With nothing typed: `recentIds` first, in that order,
    /// then everything else by name. Otherwise the entries whose name holds the query with spaces and
    /// punctuation ignored (so "push up" finds "Pushups"), or has a word holding each typed word, names starting with the query first, then names
    /// with a word starting with it, then the rest; each group by name.
    /// Twin of Kotlin `ExerciseCatalog.search`.
    public static func search(_ query: String, in entries: [Entry], recentIds: [String] = []) -> [Entry] {
        let words = splitWords(query)
        if words.isEmpty {
            var byId: [String: Entry] = [:]
            for e in entries { byId[e.id] = e }
            var out: [Entry] = []
            var used = Set<String>()
            for id in recentIds {
                if let e = byId[id], !used.contains(id) { out.append(e); used.insert(id) }
            }
            for e in entries.sorted(by: nameOrder) where !used.contains(e.id) { out.append(e) }
            return out
        }
        let joined = words.joined()
        var ranked: [(rank: Int, entry: Entry)] = []
        for e in entries {
            let compact = compactForm(e.name)
            let nameWords = splitWords(e.name)
            guard compact.contains(joined)
                || words.allSatisfy({ w in nameWords.contains { $0.contains(w) } }) else { continue }
            let rank = compact.hasPrefix(joined) ? 0 : (nameWords.contains { $0.hasPrefix(words[0]) } ? 1 : 2)
            ranked.append((rank, e))
        }
        return ranked.sorted {
            if $0.rank != $1.rank { return $0.rank < $1.rank }
            return nameOrder($0.entry, $1.entry)
        }.map { $0.entry }
    }

    /// Lower-case letters and digits only. Twin of Kotlin `ExerciseCatalog.compactForm`.
    public static func compactForm(_ text: String) -> String {
        String(text.lowercased().filter(isWordCharacter))
    }

    /// The lower-case runs of letters and digits in `text`. Twin of Kotlin `ExerciseCatalog.splitWords`.
    private static func splitWords(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !isWordCharacter($0) }).map(String.init)
    }

    /// ASCII letter or digit. Twin of Kotlin `ExerciseCatalog.isWordCharacter`.
    private static func isWordCharacter(_ c: Character) -> Bool {
        guard let a = c.asciiValue else { return false }
        return (a >= 97 && a <= 122) || (a >= 48 && a <= 57)
    }

    /// By name ignoring case, then by id. Twin of Kotlin `ExerciseCatalog.nameOrder`.
    private static func nameOrder(_ a: Entry, _ b: Entry) -> Bool {
        let x = a.name.lowercased(), y = b.name.lowercased()
        return x != y ? x < y : a.id < b.id
    }
}
