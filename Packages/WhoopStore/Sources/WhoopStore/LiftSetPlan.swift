import Foundation

/// What a template plans for ONE set of an exercise line. Any value left out falls back to the line's own
/// target, so a line with no per-set plan behaves as it always did.
public struct LiftSetTarget: Equatable, Codable, Sendable {
    public var weightKg: Double?
    public var reps: Int?
    public var restSec: Int?
    public var isWarmup: Bool

    public init(weightKg: Double? = nil, reps: Int? = nil, restSec: Int? = nil, isWarmup: Bool = false) {
        self.weightKg = weightKg
        self.reps = reps
        self.restSec = restSec
        self.isWarmup = isWarmup
    }
}

/// The text stored in `liftProgramItem.setPlan`: one entry per set, joined by `|`, each entry
/// `grams:reps:restSec:warmup`. A missing number is an empty field.
///
/// THE TEXT IS A STORED-DATA CONTRACT shared with Android's `LiftSetPlan`. Weight is written as whole
/// grams because the two platforms print the same fraction differently, and a gram is finer than any plate.
public enum LiftSetPlan {
    /// The heaviest weight an entry can hold, in grams. Anything above it is a damaged value.
    static let maxGrams = 10_000_000.0

    /// Nil for a line that plans nothing per set. Twin of Kotlin `LiftSetPlan.encode`.
    public static func encode(_ sets: [LiftSetTarget]) -> String? {
        guard !sets.isEmpty else { return nil }
        return sets.map { set in
            let grams = set.weightKg.flatMap { kg -> String? in
                let value = (kg * 1000).rounded()
                return value >= 0 && value <= maxGrams ? String(Int(value)) : nil
            }
            return [grams ?? "", set.reps.map(String.init) ?? "", set.restSec.map(String.init) ?? "",
                    set.isWarmup ? "1" : "0"].joined(separator: ":")
        }.joined(separator: "|")
    }

    /// An entry this build cannot read becomes an empty one, so the sets after it keep their places.
    /// Twin of Kotlin `LiftSetPlan.decode`.
    public static func decode(_ text: String?) -> [LiftSetTarget] {
        guard let text, !text.isEmpty else { return [] }
        return text.split(separator: "|", omittingEmptySubsequences: false).map { entry in
            let fields = entry.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            let number = { (i: Int) -> Int? in
                guard i < fields.count, let n = Int(fields[i]), n >= 0, n <= Int(maxGrams) else { return nil }
                return n
            }
            return LiftSetTarget(weightKg: number(0).map { Double($0) / 1000 }, reps: number(1),
                                 restSec: number(2), isWarmup: number(3) == 1)
        }
    }
}

extension LiftProgramItemRow {
    /// What this line plans for each of its sets: the set's own plan, else the line's targets.
    public var targets: [LiftSetTarget] {
        (0..<max(1, targetSets ?? max(1, setPlan.count))).map { index in
            let own = setPlan.indices.contains(index) ? setPlan[index] : LiftSetTarget()
            return LiftSetTarget(weightKg: own.weightKg ?? targetWeightKg, reps: own.reps ?? targetRepsLow,
                                 restSec: own.restSec ?? restSec, isWarmup: own.isWarmup)
        }
    }

    /// The line planning exactly `sets`. Its own weight and reps become those of the heaviest working set, so
    /// whatever reads only the line still reads the working weight. Twin of Kotlin `planning`.
    public func planning(_ sets: [LiftSetTarget]) -> LiftProgramItemRow {
        var row = self
        row.setPlan = sets
        row.targetSets = max(1, sets.count)
        let working = sets.filter { !$0.isWarmup }
        if let top = (working.isEmpty ? sets : working).max(by: {
            ($0.weightKg ?? -1, $0.reps ?? -1) < ($1.weightKg ?? -1, $1.reps ?? -1)
        }) {
            row.targetWeightKg = top.weightKg
            row.targetRepsLow = top.reps
            if let high = row.targetRepsHigh, high < (top.reps ?? 0) { row.targetRepsHigh = nil }
        }
        return row
    }
}
