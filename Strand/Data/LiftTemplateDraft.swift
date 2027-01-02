import Foundation
import WhoopStore

/// One exercise of a template while it is being edited: every set written out. Twin of Android's `LiftDraftLine`.
struct LiftDraftLine: Identifiable, Equatable {
    /// The stored line's id, or a new one for an exercise added here.
    var id: String
    var exercise: String
    var sets: [LiftSetTarget] = [LiftSetTarget(reps: 8)]
    var restTimer = true
    var linkedToNext = false
    /// Shown above the sets while training.
    var note: String?

    /// The rest planned after a set, counted from 0. Twin of Kotlin `LiftDraftLine.rest`.
    func rest(_ set: Int) -> Int {
        (sets.indices.contains(set) ? sets[set].restSec : nil) ?? LiftPlanItem.defaultRestSec
    }

    /// Twin of Kotlin `LiftDraftLine.updating`.
    func updating(_ set: Int, _ change: (inout LiftSetTarget) -> Void) -> LiftDraftLine {
        guard sets.indices.contains(set) else { return self }
        var line = self
        change(&line.sets[set])
        return line
    }

    /// One more set, like the last one but never a warm-up. Twin of Kotlin `LiftDraftLine.addingSet`.
    func addingSet() -> LiftDraftLine {
        guard sets.count < LiftSessionEngine.maxSetsPerExercise else { return self }
        var line = self
        var set = sets.last ?? LiftSetTarget(reps: 8)
        set.isWarmup = false
        line.sets.append(set)
        return line
    }

    /// Without one set. The last one left stays: the exercise itself is what gets removed then. Twin of Kotlin
    /// `LiftDraftLine.removingSet`.
    func removingSet(_ set: Int) -> LiftDraftLine {
        guard sets.count > 1, sets.indices.contains(set) else { return self }
        var line = self
        line.sets.remove(at: set)
        return line
    }
}

/// What the template editor does with its lines. Twin of Android's `LiftTemplateDraft`.
enum LiftTemplateDraft {
    /// Twin of Kotlin `LiftTemplateDraft.lines`.
    static func lines(_ items: [LiftProgramItemRow]) -> [LiftDraftLine] {
        items.enumerated().map { i, row in
            var sets = row.targets.map { target -> LiftSetTarget in
                var set = target
                set.restSec = target.restSec ?? row.restSec ?? LiftPlanItem.defaultRestSec
                return set
            }
            let timed = sets.contains { ($0.restSec ?? 0) > 0 }
            // Without a timer no set keeps a rest, so turning it back on starts from the usual one, not from 0:00.
            if !timed { for s in sets.indices { sets[s].restSec = nil } }
            return LiftDraftLine(id: row.id, exercise: row.exercise, sets: sets, restTimer: timed,
                                 linkedToNext: row.linkedToNext && i < items.count - 1, note: row.note)
        }
    }

    /// The lines as they are stored. What the editor does not show (RPE, rep range) is kept from `stored`.
    /// Twin of Kotlin `LiftTemplateDraft.items`.
    static func items(_ lines: [LiftDraftLine], stored: [LiftProgramItemRow], programId: String,
                      deviceId: String) -> [LiftProgramItemRow] {
        lines.enumerated().map { i, line in
            var row = stored.first { $0.id == line.id }
                ?? LiftProgramItemRow(id: line.id, deviceId: deviceId, programId: programId, ord: i, exercise: line.exercise,
                                      targetSets: nil, targetRepsLow: nil, targetRepsHigh: nil, targetRpe: nil,
                                      targetWeightKg: nil, restSec: nil, note: nil)
            row.ord = i
            row.exercise = line.exercise
            row.restSec = line.restTimer ? LiftPlanItem.defaultRestSec : 0
            row.linkedToNext = line.linkedToNext && i < lines.count - 1
            let note = line.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            row.note = note.isEmpty ? nil : note
            return row.planning(line.sets.enumerated().map { s, set in
                var target = set
                target.restSec = line.restTimer ? line.rest(s) : nil
                return target
            })
        }
    }

    /// Twin of Kotlin `LiftTemplateDraft.moving`.
    static func moving(_ lines: [LiftDraftLine], from: Int, to: Int) -> [LiftDraftLine] {
        guard lines.indices.contains(from), lines.indices.contains(to), from != to else { return lines }
        return relinked(LiftPlanOrder.moving(from, to: to, count: lines.count).map { lines[$0] },
                        LiftPlanOrder.links(lines.map(\.linkedToNext), moving: from, to: to))
    }

    /// Twin of Kotlin `LiftTemplateDraft.removing`.
    static func removing(_ lines: [LiftDraftLine], at index: Int) -> [LiftDraftLine] {
        guard lines.indices.contains(index) else { return lines }
        var left = lines
        left.remove(at: index)
        return relinked(left, LiftPlanOrder.links(lines.map(\.linkedToNext), removing: index))
    }

    private static func relinked(_ lines: [LiftDraftLine], _ links: [Bool]) -> [LiftDraftLine] {
        lines.enumerated().map { i, old in
            var line = old
            line.linkedToNext = links[i]
            return line
        }
    }
}
