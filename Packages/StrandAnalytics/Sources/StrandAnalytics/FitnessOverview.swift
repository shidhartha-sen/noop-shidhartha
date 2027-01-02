import Foundation
import WhoopStore

/// The Fitness tab's pure model: everything its cards state about the last 30 days, worked out from rows
/// the app already stores. Twin of the Kotlin `FitnessOverview` (com.noop.analytics).
///
/// Nothing here is a score, and nothing is stored. Day keys are local `yyyy-MM-dd` strings and all day
/// arithmetic goes through `FitnessDayStrip`, so no time zone or locale enters it. The Kotlin unit test
/// pins this file's own output over a spread of cases.
public enum FitnessOverview {

    /// The page's window: today and the 29 days before it.
    public static let windowDays = 30

    // MARK: - Calendar

    /// What one calendar cell shows. `outside` pads the first and last week of a month.
    public enum DayMark: String, Equatable, Sendable {
        case outside, rest, one, two, many, future
    }

    public struct Cell: Equatable, Sendable {
        /// Empty for an `outside` cell.
        public let key: String
        public let mark: DayMark
        public let isToday: Bool
    }

    public struct Month: Equatable, Sendable {
        public let year: Int
        public let month: Int
        /// Whole weeks, seven cells each, starting on the caller's first weekday.
        public let cells: [Cell]
    }

    /// Last month and this month. `counts` is activities per day key; `firstWeekday` is 0 = Sunday … 6 =
    /// Saturday. Empty when `today` is not a valid key. Twin of Kotlin `FitnessOverview.months`.
    public static func months(today: String, counts: [String: Int], firstWeekday: Int) -> [Month] {
        guard let todayN = FitnessDayStrip.dayNumber(today) else { return [] }
        let (y, m, _) = FitnessDayStrip.civil(todayN)
        let previous = m == 1 ? (y - 1, 12) : (y, m - 1)
        return [previous, (y, m)].map { year, month in
            let first = FitnessDayStrip.daysFromCivil(year, month, 1)
            let length = FitnessDayStrip.daysInMonth(year, month)
            let lead = (((first + 4 - firstWeekday) % 7) + 7) % 7
            let total = (lead + length + 6) / 7 * 7
            let cells = (0..<total).map { i -> Cell in
                let offset = i - lead
                guard offset >= 0, offset < length else { return Cell(key: "", mark: .outside, isToday: false) }
                let n = first + offset
                let key = FitnessDayStrip.key(n)
                return Cell(key: key, mark: mark(count: counts[key] ?? 0, isFuture: n > todayN), isToday: n == todayN)
            }
            return Month(year: year, month: month, cells: cells)
        }
    }

    /// Twin of Kotlin `FitnessOverview.mark`.
    private static func mark(count: Int, isFuture: Bool) -> DayMark {
        if isFuture { return .future }
        switch count {
        case ..<1: return .rest
        case 1: return .one
        case 2: return .two
        default: return .many
        }
    }

    // MARK: - Activity summary

    public struct ActivitySummary: Equatable, Sendable {
        public let startKey: String
        public let endKey: String
        public let totalS: Int
        /// This window minus the one before it. Nil when the earlier window holds no activity at all, so
        /// a first month of use is not reported as a gain.
        public let changeS: Int?
        /// Running total at the end of each day, oldest first.
        public let cumulativeS: [Int]
        /// The same for the window before. Empty when that window holds no activity.
        public let previousCumulativeS: [Int]
        /// Days of the window that had an activity, as indexes into `cumulativeS`.
        public let activeDays: [Int]
    }

    /// Time spent active over the window and the window before it. Nil when `today` is not a valid key.
    /// Twin of Kotlin `FitnessOverview.activitySummary`.
    public static func activitySummary(_ activities: [FitnessDayStrip.Activity], today: String,
                                       days: Int = windowDays) -> ActivitySummary? {
        guard days > 0, let todayN = FitnessDayStrip.dayNumber(today) else { return nil }
        let start = todayN - days + 1
        var current = [Int](repeating: 0, count: days)
        var previous = [Int](repeating: 0, count: days)
        var active = Set<Int>()
        var hadPrevious = false
        for a in activities {
            guard let n = FitnessDayStrip.dayNumber(a.dayKey) else { continue }
            let seconds = max(0, a.durationS)
            let i = n - start
            if i >= 0, i < days {
                current[i] += seconds
                active.insert(i)
            } else if i >= -days, i < 0 {
                previous[i + days] += seconds
                hadPrevious = true
            }
        }
        let now = running(current)
        let before = running(previous)
        return ActivitySummary(startKey: FitnessDayStrip.key(start), endKey: today, totalS: now[days - 1],
                               changeS: hadPrevious ? now[days - 1] - before[days - 1] : nil,
                               cumulativeS: now, previousCumulativeS: hadPrevious ? before : [],
                               activeDays: active.sorted())
    }

    /// Twin of Kotlin `FitnessOverview.running`.
    private static func running(_ values: [Int]) -> [Int] {
        var sum = 0
        return values.map { sum += $0; return sum }
    }

    // MARK: - Strain performance

    /// One scored day with the target band its recovery earned. All three numbers share one axis.
    public struct StrainDay: Equatable, Sendable {
        public let day: String
        public let strain: Double
        public let targetLow: Double
        public let targetHigh: Double
        public init(day: String, strain: Double, targetLow: Double, targetHigh: Double) {
            self.day = day; self.strain = strain; self.targetLow = targetLow; self.targetHigh = targetHigh
        }
    }

    public enum Against: String, Equatable, Sendable { case below, within, above }

    public struct StrainPoint: Equatable, Sendable {
        /// 0 = the window's first day.
        public let index: Int
        /// Where the day landed against its own band: 0 is the band's lower edge, 1 its upper edge.
        public let position: Double
    }

    public struct StrainPerformance: Equatable, Sendable {
        public let points: [StrainPoint]
        /// The last plotted day's standing, and how far past the nearer edge it fell, as a percentage of
        /// that edge. 0 inside the band.
        public let latest: Against
        public let percent: Int
    }

    /// Each day's strain against that day's own target. Today joins once it has reached the lower edge:
    /// until then the day is unfinished, not below target. Nil when no day can be placed.
    /// Twin of Kotlin `FitnessOverview.strainPerformance`.
    public static func strainPerformance(_ days: [StrainDay], today: String,
                                         window: Int = windowDays) -> StrainPerformance? {
        guard let todayN = FitnessDayStrip.dayNumber(today) else { return nil }
        let start = todayN - window + 1
        var placed: [(index: Int, day: StrainDay)] = []
        for d in days {
            guard let n = FitnessDayStrip.dayNumber(d.day), n >= start, n <= todayN,
                  d.targetLow > 0, d.targetHigh > d.targetLow else { continue }
            if n == todayN, d.strain < d.targetLow { continue }
            placed.append((n - start, d))
        }
        placed.sort { $0.index < $1.index }
        guard let last = placed.last?.day else { return nil }
        let points = placed.map {
            StrainPoint(index: $0.index,
                        position: ($0.day.strain - $0.day.targetLow) / ($0.day.targetHigh - $0.day.targetLow))
        }
        if last.strain > last.targetHigh {
            return StrainPerformance(points: points, latest: .above,
                                     percent: percent((last.strain - last.targetHigh) / last.targetHigh))
        }
        if last.strain < last.targetLow {
            return StrainPerformance(points: points, latest: .below,
                                     percent: percent((last.targetLow - last.strain) / last.targetLow))
        }
        return StrainPerformance(points: points, latest: .within, percent: 0)
    }

    /// A non-negative fraction as a whole percentage. Twin of Kotlin `FitnessOverview.percent`.
    private static func percent(_ fraction: Double) -> Int { Int((fraction * 100 + 0.5).rounded(.down)) }

    // MARK: - Cardio

    /// The last week's load against the long-run load, as a description and not a warning: within a tenth
    /// either way reads as steady. Nil without a long-run load to compare with.
    /// Twin of Kotlin `FitnessOverview.loadAgainstUsual`.
    public static func loadAgainstUsual(acute: Double, chronic: Double) -> Against? {
        guard chronic > 0 else { return nil }
        if acute > chronic * 1.1 { return .above }
        if acute < chronic * 0.9 { return .below }
        return .within
    }

    public enum Focus: String, CaseIterable, Equatable, Sendable { case lowAerobic, highAerobic, anaerobic }

    public struct FocusShare: Equatable, Sendable {
        public let focus: Focus
        /// 0…1 of the time spent in any zone.
        public let share: Double
        public let percent: Int
    }

    /// How time in heart-rate zones divides: zones 1–2 low aerobic, 3–4 high aerobic, 5 anaerobic.
    /// Largest first. Empty without five zones of usable minutes. Twin of Kotlin `FitnessOverview.cardioFocus`.
    public static func cardioFocus(zoneMinutes: [Double]) -> [FocusShare] {
        guard zoneMinutes.count == 5 else { return [] }
        let z = zoneMinutes.map { max(0, $0) }
        let parts = [z[0] + z[1], z[2] + z[3], z[4]]
        let total = parts[0] + parts[1] + parts[2]
        guard total > 0 else { return [] }
        let shares = Focus.allCases.enumerated().map { i, f in
            FocusShare(focus: f, share: parts[i] / total, percent: percent(parts[i] / total))
        }
        return shares.enumerated().sorted {
            $0.element.share == $1.element.share ? $0.offset < $1.offset : $0.element.share > $1.element.share
        }.map(\.element)
    }

    /// The newest heart-rate recovery against the average of the ones before it, in beats: within 3 reads
    /// as typical. Nil with fewer than two readings. Twin of Kotlin `FitnessOverview.recoveryAgainstUsual`.
    public static func recoveryAgainstUsual(_ beats: [Int]) -> Against? {
        guard beats.count >= 2, let latest = beats.last else { return nil }
        let earlier = beats.dropLast()
        let mean = Double(earlier.reduce(0, +)) / Double(earlier.count)
        if Double(latest) > mean + 3 { return .above }
        if Double(latest) < mean - 3 { return .below }
        return .within
    }

    // MARK: - Strength

    /// The wheel's six sectors, clockwise from the top.
    public enum BodyRegion: String, CaseIterable, Equatable, Sendable {
        case chest, back, legs, shoulders, core, arms
    }

    /// The sector a muscle belongs to. The neck has none. Twin of Kotlin `FitnessOverview.region`.
    public static func region(of muscle: LiftMuscle) -> BodyRegion? {
        switch muscle {
        case .chest: return .chest
        case .lats, .upperBack, .traps, .lowerBack: return .back
        case .quads, .hamstrings, .glutes, .adductors, .abductors, .calves: return .legs
        case .frontDelts, .sideDelts, .rearDelts: return .shoulders
        case .abs, .obliques: return .core
        case .triceps, .biceps, .forearms: return .arms
        case .neck: return nil
        }
    }

    /// The fields of a logged set the strength cards need.
    public struct StrengthSet: Equatable, Sendable {
        public let sessionId: String
        /// The session's start, unix seconds.
        public let sessionTs: Int
        public let exercise: String
        public let isWarmup: Bool
        public let weightKg: Double?
        public let reps: Int?
        public let primary: LiftMuscle?
        public let secondary: [LiftMuscle]
        public init(sessionId: String, sessionTs: Int, exercise: String, isWarmup: Bool, weightKg: Double?,
                    reps: Int?, primary: LiftMuscle?, secondary: [LiftMuscle]) {
            self.sessionId = sessionId; self.sessionTs = sessionTs; self.exercise = exercise
            self.isWarmup = isWarmup; self.weightKg = weightKg; self.reps = reps
            self.primary = primary; self.secondary = secondary
        }
    }

    public struct RegionStat: Equatable, Sendable {
        public let region: BodyRegion
        /// Weight times reps of the working sets whose main muscle is here.
        public let volumeKg: Double
        /// Sessions with at least one of those sets.
        public let sessions: Int
        /// Sets, a main muscle counting 1 and a helping one 0.5, at most once per set.
        public let sets: Double
    }

    /// All six regions in wheel order. Warm-ups and sets with zero reps are left out everywhere.
    /// Twin of Kotlin `FitnessOverview.regionStats`.
    public static func regionStats(_ sets: [StrengthSet]) -> [RegionStat] {
        var volume: [BodyRegion: Double] = [:]
        var sessions: [BodyRegion: Set<String>] = [:]
        var credit: [BodyRegion: Double] = [:]
        for s in sets where isWorking(s) {
            let main = s.primary.flatMap(region(of:))
            if let main {
                if let w = s.weightKg, let r = s.reps, w > 0, r > 0 { volume[main, default: 0] += w * Double(r) }
                sessions[main, default: []].insert(s.sessionId)
                credit[main, default: 0] += LiftMuscle.directSetCredit
            }
            for helped in Set(s.secondary.compactMap(region(of:))) where helped != main {
                credit[helped, default: 0] += LiftMuscle.indirectSetCredit
            }
        }
        return BodyRegion.allCases.map {
            RegionStat(region: $0, volumeKg: volume[$0] ?? 0, sessions: sessions[$0]?.count ?? 0, sets: credit[$0] ?? 0)
        }
    }

    /// Twin of Kotlin `FitnessOverview.isWorking`.
    private static func isWorking(_ s: StrengthSet) -> Bool { !s.isWarmup && s.reps != 0 }

    /// How many of the wheel's four rings each value fills, against the largest one. Any value above zero
    /// fills at least one. Twin of Kotlin `FitnessOverview.ringLevels`.
    public static func ringLevels(_ values: [Double]) -> [Int] {
        guard let top = values.max(), top > 0 else { return values.map { _ in 0 } }
        return values.map { v in
            v <= 0 ? 0 : min(4, max(1, Int((v / top * 4).rounded(.up))))
        }
    }

    public struct Progression: Equatable, Sendable {
        public let exercise: String
        public let sessions: Int
        /// One value per session, oldest first: the best estimated one-rep max in kilograms, or the most
        /// reps for an exercise never logged with a weight.
        public let values: [Double]
    }

    /// The exercises trained in the most sessions, with how each one moved. An exercise needs two
    /// sessions to have a line. Twin of Kotlin `FitnessOverview.progression`.
    public static func progression(_ sets: [StrengthSet], limit: Int = 3) -> [Progression] {
        struct Session { let id: String; let ts: Int; var oneRepMax: Double?; var reps: Int }
        var byExercise: [String: [String: Session]] = [:]
        for s in sets where isWorking(s) {
            var session = byExercise[s.exercise]?[s.sessionId]
                ?? Session(id: s.sessionId, ts: s.sessionTs, oneRepMax: nil, reps: 0)
            if let e = LiftMetrics.estimatedOneRepMaxKg(weightKg: s.weightKg, reps: s.reps) {
                session.oneRepMax = max(session.oneRepMax ?? e, e)
            }
            session.reps = max(session.reps, s.reps ?? 0)
            byExercise[s.exercise, default: [:]][s.sessionId] = session
        }
        var out: [(latest: Int, row: Progression)] = []
        for (exercise, found) in byExercise {
            let sessions = found.values.sorted { $0.ts == $1.ts ? precedes($0.id, $1.id) : $0.ts < $1.ts }
            let weighted = sessions.compactMap(\.oneRepMax)
            let values = weighted.isEmpty ? sessions.filter { $0.reps > 0 }.map { Double($0.reps) } : weighted
            guard values.count >= 2 else { continue }
            out.append((sessions.last?.ts ?? 0, Progression(exercise: exercise, sessions: sessions.count, values: values)))
        }
        out.sort {
            if $0.row.sessions != $1.row.sessions { return $0.row.sessions > $1.row.sessions }
            if $0.latest != $1.latest { return $0.latest > $1.latest }
            return precedes($0.row.exercise, $1.row.exercise)
        }
        return out.prefix(max(0, limit)).map(\.row)
    }

    /// UTF-16 order, which is what a Kotlin string comparison uses. Twin of Kotlin `FitnessOverview.precedes`.
    private static func precedes(_ a: String, _ b: String) -> Bool { a.utf16.lexicographicallyPrecedes(b.utf16) }

    // MARK: - Templates

    public struct TemplateItem: Equatable, Sendable {
        public let sets: Int?
        public let reps: Int?
        public let weightKg: Double?
        public init(sets: Int?, reps: Int?, weightKg: Double?) {
            self.sets = sets; self.reps = reps; self.weightKg = weightKg
        }
    }

    public struct TemplateSummary: Equatable, Sendable {
        public let exercises: Int
        public let sets: Int
        /// Planned weight times reps over the items that state both. Nil when none does.
        public let volumeKg: Double?
    }

    /// What a template plans. An item with no set count is one set.
    /// Twin of Kotlin `FitnessOverview.templateSummary`.
    public static func templateSummary(_ items: [TemplateItem]) -> TemplateSummary {
        var sets = 0
        var volume = 0.0
        for item in items {
            let n = max(1, item.sets ?? 1)
            sets += n
            if let r = item.reps, let w = item.weightKg, r > 0, w > 0 { volume += Double(n) * Double(r) * w }
        }
        return TemplateSummary(exercises: items.count, sets: sets, volumeKg: volume > 0 ? volume : nil)
    }

    /// Which templates the page shows: the pinned ones in pin order, or, with nothing pinned, all of them
    /// up to four, else the first three so a "see more" tile completes the grid.
    /// Twin of Kotlin `FitnessOverview.visibleTemplates`.
    public static func visibleTemplates(_ ids: [String], pinned: [String]) -> [String] {
        let known = Set(ids)
        let pins = pinned.filter { known.contains($0) }
        if !pins.isEmpty { return pins }
        return ids.count <= 4 ? ids : Array(ids.prefix(3))
    }
}
