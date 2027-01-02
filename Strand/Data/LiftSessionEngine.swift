import Foundation
import WhoopStore

// The session state machine: the heart of the Lift Log.
//
// A GYM IS NOT A QUEUE. The first version walked the plan strictly in order, one set at a time, and
// the first real session killed that: when a machine is occupied you move on and come back. So the
// plan is a SHEET of slots — every set of every exercise, all visible — and any pending slot can be
// started at any time. Order is a suggestion the session follows by default, not a rail.
//
// PURE (no timers, no store, no SwiftUI): it is the piece most likely to be wrong in a way that
// costs someone a logged set, and the only part testable with no strap, no database, no simulator.
//
// TIME ENTERS ONLY AS A PARAMETER, so a test can drive a whole session through a known timeline.
// Rest is an ABSOLUTE end instant, never a decrementing counter — a phone that sleeps through a rest
// must wake up telling the truth.
//
// THERE IS NO COOL-DOWN STAGE. Warm-up is the time before the first set and cool-down the time after
// the last; both fall out of the timestamps, so neither needs a stage of its own. The session ends
// when the user says it does.

/// One set of one exercise — a position on the sheet. `setIndex` is 1-based within its exercise.
struct LiftSlot: Hashable {
    var exerciseIndex: Int
    var setIndex: Int
}

/// One planned exercise line, flattened from a program for the session to run.
struct LiftPlanItem: Equatable {
    var exercise: String
    var primaryMuscle: LiftMuscle?
    var secondaryMuscles: [LiftMuscle]
    /// Planned working sets. Always >= 1 — a line scheduling zero sets could not be tapped through.
    var targetSets: Int
    /// Intended rest after each set, in seconds.
    var restSec: Int
    var targetRepsLow: Int?
    var targetRepsHigh: Int?
    var targetRpe: Double?
    /// The weight the program plans, in kilograms.
    var targetWeightKg: Double?
    var note: String?
    /// The `liftProgramItem.id` this line was flattened from, so a set count changed during the session
    /// can be offered back to the program when it is finished. Nil for a line with no program behind
    /// it, which is then never offered. A line added during the session carries the id its program
    /// line will have if finishing adds it (`addedInSession`).
    var programItemId: String?
    /// Added while the session ran (`LiftSessionEngine.addExercise`), so the program has no line for it
    /// yet; finishing offers to add one.
    var addedInSession: Bool
    /// What the template plans for each set on its own, by position. Empty, or shorter than the line, where
    /// a set simply follows the targets above.
    var setPlan: [LiftSetTarget]
    /// Done back to back with the line after it: a superset.
    var linkedToNext: Bool

    /// Rest used when a program line does not specify one. Two minutes sits in the middle of the
    /// range the hypertrophy literature uses for compound work, and is only a starting value: what
    /// is actually rested is measured from the taps.
    static let defaultRestSec = 120

    init(exercise: String,
         primaryMuscle: LiftMuscle? = nil,
         secondaryMuscles: [LiftMuscle] = [],
         targetSets: Int? = nil,
         restSec: Int? = nil,
         targetRepsLow: Int? = nil,
         targetRepsHigh: Int? = nil,
         targetRpe: Double? = nil,
         targetWeightKg: Double? = nil,
         note: String? = nil,
         programItemId: String? = nil,
         addedInSession: Bool = false,
         setPlan: [LiftSetTarget] = [],
         linkedToNext: Bool = false) {
        self.exercise = exercise
        self.primaryMuscle = primaryMuscle
        self.secondaryMuscles = secondaryMuscles
        self.targetSets = max(1, targetSets ?? max(1, setPlan.count))
        self.restSec = max(0, restSec ?? LiftPlanItem.defaultRestSec)
        self.targetRepsLow = targetRepsLow
        self.targetRepsHigh = targetRepsHigh
        self.targetRpe = targetRpe
        self.targetWeightKg = targetWeightKg
        self.note = note
        self.programItemId = programItemId
        self.addedInSession = addedInSession
        self.setPlan = setPlan
        self.linkedToNext = linkedToNext
    }

    /// The template's own plan for one set (1-based). Nil where it has none.
    func planned(set setIndex: Int) -> LiftSetTarget? {
        setPlan.indices.contains(setIndex - 1) ? setPlan[setIndex - 1] : nil
    }

    /// The rest planned after one set: its own, else the line's. Zero is no rest timer.
    func plannedRest(set setIndex: Int) -> Int { planned(set: setIndex)?.restSec ?? restSec }

    /// Grow the per-set plan to cover the whole line, so a single set of it can be changed.
    mutating func expandSetPlan() {
        while setPlan.count < targetSets { setPlan.append(LiftSetTarget()) }
    }
}

/// The order of a template's or a session's lines, and which of them are supersets. One set of rules for the
/// template editor and the running session. `links[i]` says line `i` is done back to back with line `i + 1`.
enum LiftPlanOrder {
    /// The lines done back to back with `index`, itself included.
    static func group(of index: Int, links: [Bool]) -> ClosedRange<Int> {
        var low = index, high = index
        while low > 0, links[low - 1] { low -= 1 }
        while high + 1 < links.count, links[high] { high += 1 }
        return low...high
    }

    /// The line positions after moving one line, as old positions in their new order.
    static func moving(_ from: Int, to: Int, count: Int) -> [Int] {
        var order = Array(0..<count)
        order.insert(order.remove(at: from), at: to)
        return order
    }

    /// Links after moving one line. It leaves the superset it was in, and joins one it is dropped inside.
    static func links(_ links: [Bool], moving from: Int, to: Int) -> [Bool] {
        var out = self.links(links, removing: from)
        out.insert(to > 0 && out[to - 1], at: to)
        out[out.count - 1] = false
        return out
    }

    /// Links after taking one line out. What is left of its superset stays one.
    static func links(_ links: [Bool], removing index: Int) -> [Bool] {
        var out = links
        if index > 0, !out[index] { out[index - 1] = false }
        out.remove(at: index)
        if !out.isEmpty { out[out.count - 1] = false }
        return out
    }
}

/// One set as actually performed.
struct LiftRecordedSet: Equatable {
    var exerciseIndex: Int
    var setIndex: Int
    var weightKg: Double?
    var reps: Int?
    var rpe: Double?
    var isWarmup: Bool
    var startTs: Int
    var endTs: Int
    /// Rest actually taken after this set. Nil while the rest is still running, or when the user
    /// moved on without resting.
    var restSec: Int?

    var slot: LiftSlot { LiftSlot(exerciseIndex: exerciseIndex, setIndex: setIndex) }
}

/// The numbers a set shows in grey: what it would save if completed without anything typed.
///
/// Only weight and reps. RPE is deliberately absent — see `carry(for:lastSession:)`.
struct LiftSetCarry: Equatable {
    var weightKg: Double?
    var reps: Int?

    static let none = LiftSetCarry(weightKg: nil, reps: nil)
}

struct LiftSessionEngine: Equatable {

    enum Stage: Equatable {
        /// Before the first set — the warm-up.
        case warmup
        /// Performing a set.
        case working(LiftSlot)
        /// Resting after a set. `endsAt` is an absolute unix second.
        case resting(LiftSlot, endsAt: Int)
        /// Ended; ready to save.
        case finished
    }

    /// The lines being worked: the template as it was at start, plus what the lifter changed since. A gym
    /// decides these as it goes — how many sets a line holds, how long a set is rested, the order of the
    /// exercises, which are supersets, and an exercise the template does not have.
    private(set) var plan: [LiftPlanItem]
    /// When the session began (unix seconds).
    let startTs: Int
    private(set) var stage: Stage
    /// Completed sets in COMPLETION order — which is the order they happened, not the plan's order,
    /// and is what `ord` is written from.
    private(set) var sets: [LiftRecordedSet]
    /// When the current stage began, so a set's duration is measurable.
    private(set) var stageStartedAt: Int
    /// When the running pause began (unix seconds). Nil while the session runs.
    private(set) var pausedAt: Int?
    /// Seconds spent in pauses already over.
    private(set) var pausedSec = 0

    /// Undo stack: whole-state snapshots rather than inverse operations. A gym is a bad place to be
    /// one tap ahead of yourself, and restoring a snapshot cannot get the arithmetic wrong the way a
    /// hand-written inverse can.
    private var history: [Snapshot] = []

    /// The plan travels in the snapshot with the stage and the sets, and is restored with them.
    ///
    /// It has to. Once the set count can move, a stage saved under one count is only meaningful
    /// under that count: undoing back past a removed set would otherwise leave the session working
    /// a slot the sheet no longer draws — and completing it would write a set nobody could see.
    private struct Snapshot: Equatable {
        var plan: [LiftPlanItem]
        var stage: Stage
        var sets: [LiftRecordedSet]
        var stageStartedAt: Int
    }

    init(plan: [LiftPlanItem], startTs: Int) {
        self.plan = plan
        self.startTs = startTs
        self.stage = .warmup
        self.sets = []
        self.stageStartedAt = startTs
    }

    /// Rebuild an interrupted session — see `LiftSessionPersistence`.
    ///
    /// The undo history is deliberately NOT restored: it is a within-sitting convenience, and a
    /// stack that survives a relaunch invites reaching back past a save boundary.
    init(restoring plan: [LiftPlanItem], startTs: Int, stage: Stage,
         sets: [LiftRecordedSet], stageStartedAt: Int, pausedAt: Int? = nil, pausedSec: Int = 0) {
        self.plan = plan
        self.startTs = startTs
        self.stage = stage
        self.sets = sets
        self.stageStartedAt = stageStartedAt
        self.pausedAt = pausedAt
        self.pausedSec = pausedSec
    }

    // MARK: - The sheet

    /// Every slot of one exercise, in order — the rows the sheet draws.
    func slots(forExercise index: Int) -> [LiftSlot] {
        guard plan.indices.contains(index) else { return [] }
        return (1...plan[index].targetSets).map { LiftSlot(exerciseIndex: index, setIndex: $0) }
    }

    /// Every slot in the whole session, in plan order.
    var allSlots: [LiftSlot] { plan.indices.flatMap { slots(forExercise: $0) } }

    func recordedSet(for slot: LiftSlot) -> LiftRecordedSet? {
        sets.first { $0.slot == slot }
    }

    func isCompleted(_ slot: LiftSlot) -> Bool { recordedSet(for: slot) != nil }

    /// The slot being worked or rested from.
    var currentSlot: LiftSlot? {
        switch stage {
        case .working(let s): return s
        case .resting(let s, _): return s
        case .warmup, .finished: return nil
        }
    }

    /// The next slot the plan would suggest — the first uncompleted one in plan order. Nil when the
    /// whole sheet is done.
    ///
    /// This is the SHEET's answer, used to open a session and to know when everything is done. It is
    /// deliberately NOT what `advance` follows after a set — see `slotAfter(_:)`.
    var nextPendingSlot: LiftSlot? {
        allSlots.first { !isCompleted($0) }
    }

    /// Where the session goes after finishing `slot`: the next uncompleted set of the SAME exercise,
    /// and only once that exercise is finished, the first uncompleted slot in plan order.
    ///
    /// Plan order alone is wrong, and wrong in a way that costs sets. A gym is not a queue — the
    /// whole point of being able to start any pending set is that machines get occupied — so a user
    /// who skips exercise 1 and starts exercise 3 has an EARLIER slot still uncompleted. Following
    /// plan order then throws them back to the machine they just walked away from, mid-exercise,
    /// after every single set. Reported from a real session: "when I double-tap for the next set, it
    /// reverts to the first set of the exercise I couldn't do earlier."
    ///
    /// Staying on the current exercise until it is finished is also simply what lifting is: you do
    /// your sets on the machine you are standing at. The skipped exercise is not forgotten — it is
    /// still pending, and it is what you get once the current one is done.
    ///
    /// A superset is one exercise for this purpose: the session goes round its lines, one set of each.
    func slotAfter(_ slot: LiftSlot) -> LiftSlot? { pendingSlot(after: slot, leavingOut: nil) }

    private func pendingSlot(after slot: LiftSlot, leavingOut skipped: LiftSlot?) -> LiftSlot? {
        func open(_ candidate: LiftSlot) -> Bool { !isCompleted(candidate) && candidate != skipped }
        for index in round(after: slot.exerciseIndex) {
            if let next = slots(forExercise: index).first(where: open) { return next }
        }
        return allSlots.first(where: open)
    }

    /// The superset a line is in — itself alone when it is in none.
    func superset(of index: Int) -> ClosedRange<Int> {
        LiftPlanOrder.group(of: index, links: plan.map(\.linkedToNext))
    }

    /// The lines of a superset in the order they come up after `index`, ending with `index` itself.
    private func round(after index: Int) -> [Int] {
        guard plan.indices.contains(index) else { return [] }
        let group = superset(of: index)
        return Array(group).filter { $0 > index } + Array(group).filter { $0 <= index }
    }

    /// The rest the session takes after a set. None while a later line of the same superset still has a
    /// set to do: the whole round is done first, then rested from.
    func restSec(after slot: LiftSlot) -> Int {
        guard let item = planItem(for: slot) else { return LiftPlanItem.defaultRestSec }
        let group = superset(of: slot.exerciseIndex)
        let roundGoesOn = Array(group).contains { index in
            index > slot.exerciseIndex
                && slots(forExercise: index).contains { !isCompleted($0) }
        }
        return roundGoesOn ? 0 : item.plannedRest(set: slot.setIndex)
    }

    /// The set the session is heading to after the current one — what the minimised bar and the Lock
    /// Screen name as "next". During the warm-up it is the set `advance` starts; while a set is worked
    /// or rested from, it is where `advance` goes once that set is done: `slotAfter(_:)`, with the
    /// current set counted as done. Never a rest, which sits between sets rather than being one of
    /// them. Nil when nothing is left to do after the current set.
    var upcomingSlot: LiftSlot? {
        switch stage {
        case .warmup:
            return nextPendingSlot
        case .working(let slot), .resting(let slot, _):
            return pendingSlot(after: slot, leavingOut: slot)
        case .finished:
            return nil
        }
    }

    var allCompleted: Bool { nextPendingSlot == nil }
    var isFinished: Bool { stage == .finished }
    var canUndo: Bool { !history.isEmpty }

    var plannedWorkingSets: Int { plan.reduce(0) { $0 + $1.targetSets } }
    var completedWorkingSets: Int { sets.filter { !$0.isWarmup }.count }

    func planItem(for slot: LiftSlot) -> LiftPlanItem? {
        plan.indices.contains(slot.exerciseIndex) ? plan[slot.exerciseIndex] : nil
    }

    /// Seconds left in the current rest, floored at zero. Nil when not resting.
    ///
    /// Floored rather than negative so an overrun rest reads "0:00" and waits, which is what it
    /// actually means: the user has not moved on yet.
    func restRemaining(now: Int) -> Int? {
        guard case .resting(_, let endsAt) = stage else { return nil }
        return max(0, endsAt - (pausedAt ?? now))
    }

    var isPaused: Bool { pausedAt != nil }

    /// Seconds the session has run, without its pauses.
    func elapsed(now: Int) -> Int { max(0, (pausedAt ?? now) - startTs - pausedSec) }

    /// Seconds in the current stage, without its pauses.
    func stageElapsed(now: Int) -> Int { max(0, (pausedAt ?? now) - stageStartedAt) }

    /// The nearest earlier set of this exercise already performed in THIS session. Nil for the first
    /// set, or when nothing before it has been done yet.
    func previousSetInSession(for slot: LiftSlot) -> LiftRecordedSet? {
        (1..<max(1, slot.setIndex)).reversed()
            .compactMap { recordedSet(for: LiftSlot(exerciseIndex: slot.exerciseIndex, setIndex: $0)) }
            .first
    }

    /// The numbers a slot shows in grey, in order of preference: this exercise earlier in THIS
    /// session, then the same set number LAST session, then the program's target.
    ///
    /// "Earlier in this session" means what that set COUNTS AS (`values(of:lastSession:)`), so set 2
    /// follows set 1 whether or not anything was typed there, and moves again if set 1 is corrected.
    ///
    /// GREY STAYS GREY. Finishing a set records its timing and nothing else; a number becomes the
    /// set's own only when it is typed. What a set without typed numbers is worth is decided once,
    /// when the session is finished: the user completes all of them with these numbers or discards
    /// them (`LiftSessionController.setsToSave`). Both earlier rules lost something. Recording nothing
    /// let 19 sets from a real session save with no numbers at all, and writing the grey numbers in at
    /// "set done" turned a suggestion into an entry the user then had to type over.
    ///
    /// A template that plans THIS set on its own is followed as written: set 2's 45 kg is not replaced by what
    /// set 1 was. Where it plans the same number for both sets, the two still move together, so a weight
    /// corrected on set 1 corrects the ones planned like it.
    ///
    /// RPE is NOT carried. Weight and reps are a plan, knowable in advance; RPE is how hard a set
    /// FELT, knowable only afterwards, and carrying one forward would invent the one figure nobody
    /// can guess for you. It would also silently corrupt the coverage the RPE card reports — every
    /// set would read as rated, and "14 of 19 sets unrated" could never be shown again.
    ///
    /// `lastSession` is this exercise's previous session by set number — the one layer the engine
    /// cannot know. The caller supplies it; a set number it lacks falls through to the target.
    func carry(for slot: LiftSlot, lastSession: [Int: LiftSetCarry]) -> LiftSetCarry {
        let earlier = previousSetInSession(for: slot)
        let previous = earlier.map { values(of: $0.slot, lastSession: lastSession) }
        let last = lastSession[slot.setIndex]
        let item = planItem(for: slot)
        let planned = item?.planned(set: slot.setIndex)
        let plannedEarlier = earlier.flatMap { item?.planned(set: $0.setIndex) }

        func pick<Value: Equatable>(_ own: Value?, _ earlierPlan: Value?, _ earlierValue: Value?,
                                    _ lastValue: Value?, _ target: Value?) -> Value? {
            guard let own else { return earlierValue ?? lastValue ?? target }
            return own == earlierPlan ? earlierValue ?? own : own
        }
        return LiftSetCarry(
            weightKg: pick(planned?.weightKg, plannedEarlier?.weightKg, previous?.weightKg,
                           last?.weightKg, item?.targetWeightKg),
            reps: pick(planned?.reps, plannedEarlier?.reps, previous?.reps, last?.reps, item?.targetRepsLow))
    }

    /// What a slot counts as: each number typed into it, else its grey number.
    func values(of slot: LiftSlot, lastSession: [Int: LiftSetCarry]) -> LiftSetCarry {
        let grey = carry(for: slot, lastSession: lastSession)
        guard let set = recordedSet(for: slot) else { return grey }
        return LiftSetCarry(weightKg: set.weightKg ?? grey.weightKg, reps: set.reps ?? grey.reps)
    }

    /// Slots never performed. Finishing the session asks once what happens to all of them; a set that
    /// was performed is complete whether or not anything was typed into it (Utku, 21 Sep 2026).
    var unperformedSlots: [LiftSlot] {
        allSlots.filter { !isCompleted($0) }
    }

    // MARK: - Actions

    /// Begin a specific set. Works from any stage, which is the whole point: a machine being busy
    /// must not block the session.
    ///
    /// Starting a set while ANOTHER set is in progress abandons that one — nothing is recorded,
    /// because nothing was finished. Starting an already-completed slot re-opens it for a redo,
    /// dropping its previous record so the set is not counted twice.
    mutating func start(_ slot: LiftSlot, now: Int) {
        guard planItem(for: slot) != nil, !isPaused else { return }
        pushHistory()
        sets.removeAll { $0.slot == slot }
        stage = .working(slot)
        stageStartedAt = now
    }

    /// The big button. Context decides what it means. Does nothing while the session is paused.
    mutating func advance(now: Int) {
        guard !isPaused else { return }
        switch stage {
        case .warmup:
            guard let next = nextPendingSlot else { return }
            start(next, now: now)

        case .working(let slot):
            pushHistory()
            // Timing only: the numbers stay grey until typed (see `carry(for:lastSession:)`).
            sets.append(LiftRecordedSet(
                exerciseIndex: slot.exerciseIndex, setIndex: slot.setIndex,
                weightKg: nil, reps: nil, rpe: nil, isWarmup: false,
                startTs: stageStartedAt, endTs: now, restSec: nil))
            stage = .resting(slot, endsAt: now + restSec(after: slot))
            stageStartedAt = now

        case .resting(let slot, _):
            pushHistory()
            // Record what was ACTUALLY rested — the figure each set row shows, and the one thing
            // only the taps can know.
            if let i = sets.firstIndex(where: { $0.slot == slot }) {
                sets[i].restSec = max(0, now - stageStartedAt)
            }
            if let next = slotAfter(slot) {
                stage = .working(next)
                stageStartedAt = now
            } else {
                // Sheet complete: stay put rather than inventing a stage. The user finishes when
                // they are ready, and the time until then is the cool-down.
                stage = .resting(slot, endsAt: now)
                stageStartedAt = now
            }

        case .finished:
            break
        }
    }

    /// Fill in (or correct) what a set actually was. Editing, never appending — the set already
    /// exists, so typing can never create a phantom. No-op for a slot that has not been completed.
    mutating func updateSet(_ slot: LiftSlot,
                            weightKg: Double?, reps: Int?, rpe: Double?, isWarmup: Bool) {
        guard let i = sets.firstIndex(where: { $0.slot == slot }) else { return }
        sets[i].weightKg = weightKg
        sets[i].reps = reps
        sets[i].rpe = rpe
        sets[i].isWarmup = isWarmup
    }

    // MARK: - Changing how many sets a line holds
    //
    // A program is what you INTENDED, and a gym argues with it. Five sets when the program says four
    // is ordinary; so is stopping at three because the tank is empty. Until this existed the fifth
    // set simply could not be recorded — the sheet drew exactly `1...targetSets` and there was no
    // way past it — so the set was done and then lost, which is the failure this feature exists to
    // prevent.

    /// The most sets one line may hold. A bound against a stuck finger, not a recommendation: every
    /// added set is a row on the sheet and a slot in the crash snapshot.
    static let maxSetsPerExercise = 20

    /// Append one set to an exercise's line. Returns false when the line is already at the bound, so
    /// a caller can tell "did nothing" from "done" without re-deriving the rule.
    @discardableResult
    mutating func addSet(toExercise index: Int) -> Bool {
        guard plan.indices.contains(index),
              plan[index].targetSets < LiftSessionEngine.maxSetsPerExercise else { return false }
        pushHistory()
        plan[index].targetSets += 1
        // A line planned set by set plans the new one like the set before it, as working weight.
        if var target = plan[index].setPlan.last, plan[index].setPlan.count == plan[index].targetSets - 1 {
            target.isWarmup = false
            plan[index].setPlan.append(target)
        }
        return true
    }

    /// Whether the last set of a line can be dropped.
    ///
    /// Only the LAST one, and only while it is still pending. Set numbers are positions — the sheet
    /// draws `1...targetSets` — so removing from the middle would renumber every set after it and
    /// silently re-label what was already recorded. And a completed set is DATA: dropping it here
    /// would delete a set the user actually performed, from a button whose job is to edit a plan.
    /// The set being worked or rested from is excluded for the same reason it cannot be renumbered:
    /// the session is standing on it.
    func canRemoveSet(fromExercise index: Int) -> Bool {
        guard plan.indices.contains(index), plan[index].targetSets > 1 else { return false }
        let last = LiftSlot(exerciseIndex: index, setIndex: plan[index].targetSets)
        return !isCompleted(last) && currentSlot != last
    }

    /// Drop the last (pending) set of an exercise's line. Returns false when the rule above says no.
    @discardableResult
    mutating func removeSet(fromExercise index: Int) -> Bool {
        guard canRemoveSet(fromExercise: index) else { return false }
        pushHistory()
        plan[index].targetSets -= 1
        plan[index].setPlan = Array(plan[index].setPlan.prefix(plan[index].targetSets))
        return true
    }

    // MARK: - Adding an exercise

    /// The most lines one session may hold: the importer's cap on one program, so a session grown during
    /// the workout stays inside the bound its crash snapshot (written on every change) was sized for.
    static let maxExercises = 200

    /// Append an exercise the program does not have, as ONE set at the end of the sheet (Utku, 21 Sep
    /// 2026). Any set count the caller gives is ignored: a line starts with one set, and ⊕/⊖ change it
    /// like any other. Undoable, like adding a set. Returns false when nothing was added — the session
    /// is finished, or already at `maxExercises`.
    @discardableResult
    mutating func addExercise(_ item: LiftPlanItem) -> Bool {
        guard stage != .finished, plan.count < LiftSessionEngine.maxExercises else { return false }
        pushHistory()
        var line = item
        line.targetSets = 1
        plan.append(line)
        return true
    }

    // MARK: - Rests, supersets and order

    /// Plan the rest after one set. A rest running after that very set ends by the new number.
    mutating func setRest(_ seconds: Int, after slot: LiftSlot) {
        guard planItem(for: slot) != nil, slot.setIndex <= plan[slot.exerciseIndex].targetSets else { return }
        pushHistory()
        plan[slot.exerciseIndex].expandSetPlan()
        plan[slot.exerciseIndex].setPlan[slot.setIndex - 1].restSec = max(0, seconds)
        followPlannedRest(ofExercise: slot.exerciseIndex)
    }

    /// Turn a line's rest timer off, or back on at the default rest.
    mutating func setRestTimer(_ on: Bool, forExercise index: Int) {
        guard plan.indices.contains(index) else { return }
        pushHistory()
        plan[index].restSec = on ? LiftPlanItem.defaultRestSec : 0
        for i in plan[index].setPlan.indices { plan[index].setPlan[i].restSec = nil }
        followPlannedRest(ofExercise: index)
    }

    private mutating func followPlannedRest(ofExercise index: Int) {
        guard case .resting(let slot, _) = stage, slot.exerciseIndex == index, !allCompleted else { return }
        stage = .resting(slot, endsAt: stageStartedAt + restSec(after: slot))
    }

    /// File an exercise under other muscles, wherever the plan has it.
    mutating func setMuscles(_ exercise: String, primary: LiftMuscle?, secondary: [LiftMuscle]) {
        for i in plan.indices where plan[i].exercise == exercise {
            plan[i].primaryMuscle = primary
            plan[i].secondaryMuscles = secondary
        }
    }

    /// Make a line a superset with the one after it, or end that.
    mutating func setLinkedToNext(_ linked: Bool, exercise index: Int) {
        guard index >= 0, index + 1 < plan.count else { return }
        pushHistory()
        plan[index].linkedToNext = linked
    }

    /// Put a line somewhere else in the order, at any point in the session. Returns where each line went
    /// (old position to new), for a caller holding slots of its own; nil when nothing moved.
    @discardableResult
    mutating func moveExercise(from: Int, to: Int) -> [Int: Int]? {
        guard plan.indices.contains(from), plan.indices.contains(to), from != to else { return nil }
        let links = LiftPlanOrder.links(plan.map(\.linkedToNext), moving: from, to: to)
        return rearrange(LiftPlanOrder.moving(from, to: to, count: plan.count), links: links)
    }

    /// Whether a line can be taken out: no set of it is done or being done, and it is not the only one.
    func canRemoveExercise(_ index: Int) -> Bool {
        plan.indices.contains(index) && plan.count > 1 && currentSlot?.exerciseIndex != index
            && !sets.contains { $0.exerciseIndex == index }
    }

    /// Take a line out of the session. Returns where the others went, as `moveExercise` does.
    @discardableResult
    mutating func removeExercise(_ index: Int) -> [Int: Int]? {
        guard canRemoveExercise(index) else { return nil }
        let links = LiftPlanOrder.links(plan.map(\.linkedToNext), removing: index)
        return rearrange(plan.indices.filter { $0 != index }, links: links)
    }

    /// Every recorded set and the current stage follow their line to its new position. The undo steps
    /// before this are dropped: they hold slots of the old order, which now name other exercises.
    private mutating func rearrange(_ order: [Int], links: [Bool]) -> [Int: Int] {
        let moved = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        func follow(_ slot: LiftSlot) -> LiftSlot {
            LiftSlot(exerciseIndex: moved[slot.exerciseIndex] ?? slot.exerciseIndex, setIndex: slot.setIndex)
        }
        plan = zip(order, links).map { old, linked in
            var line = plan[old]
            line.linkedToNext = linked
            return line
        }
        for i in sets.indices { sets[i].exerciseIndex = follow(sets[i].slot).exerciseIndex }
        switch stage {
        case .working(let slot): stage = .working(follow(slot))
        case .resting(let slot, let endsAt): stage = .resting(follow(slot), endsAt: endsAt)
        case .warmup, .finished: break
        }
        history = []
        return moved
    }

    // MARK: - Pausing

    /// Stop every clock of the session: its own, the running set's or rest's.
    mutating func pause(now: Int) {
        guard !isPaused, stage != .finished else { return }
        pausedAt = now
    }

    /// Go on where the pause began. The running set's start and the running rest's start and end move by the
    /// length of the pause, here and in every undo step, so no clock ever counts it.
    mutating func resume(now: Int) {
        guard let began = pausedAt else { return }
        let length = max(0, now - began)
        pausedAt = nil
        pausedSec += length
        stageStartedAt += length
        stage = Self.shifted(stage, by: length)
        for i in history.indices {
            history[i].stageStartedAt += length
            history[i].stage = Self.shifted(history[i].stage, by: length)
        }
    }

    private static func shifted(_ stage: Stage, by seconds: Int) -> Stage {
        guard case .resting(let slot, let endsAt) = stage else { return stage }
        return .resting(slot, endsAt: endsAt + seconds)
    }

    /// End the session. The rest that was running is closed out first, so its measured duration is
    /// not silently lost.
    mutating func finish(now: Int) {
        guard stage != .finished else { return }
        resume(now: now)
        pushHistory()
        if case .resting(let slot, _) = stage,
           let i = sets.firstIndex(where: { $0.slot == slot }), sets[i].restSec == nil {
            sets[i].restSec = max(0, now - stageStartedAt)
        }
        stage = .finished
        stageStartedAt = now
    }

    mutating func undo() {
        guard let previous = history.popLast() else { return }
        plan = previous.plan
        stage = previous.stage
        sets = previous.sets
        stageStartedAt = previous.stageStartedAt
    }

    private mutating func pushHistory() {
        history.append(Snapshot(plan: plan, stage: stage,
                                sets: sets, stageStartedAt: stageStartedAt))
    }
}
