import Foundation

// The Fitness tab's pure model: the strip of day pills across its top, and what one day's activity
// adds up to.
//
// Day keys are local `yyyy-MM-dd` strings (`Repository.localDayKey` on Apple, the same key on
// Android), and the arithmetic on them is plain civil-calendar arithmetic over the proleptic
// Gregorian calendar (Howard Hinnant's days-from-civil). No `Calendar`, no time zone and no locale
// enter it, so the strip cannot shift a day across a DST change or a device-locale switch, and the
// Kotlin twin (`com.noop.analytics.FitnessDayStrip`) produces byte-identical output by construction.
// The oracle in `FitnessDayStripTest.kt` was pasted from this file compiled standalone.

public enum FitnessDayStrip {

    /// One pill in the strip.
    public struct Day: Equatable, Sendable {
        /// `yyyy-MM-dd`.
        public let key: String
        /// 0 = Sunday … 6 = Saturday.
        public let weekday: Int
        public let dayOfMonth: Int
        /// True when the day has at least one workout or lift session; false shows the rest glyph.
        public let isActive: Bool
        public let isSelected: Bool
        public let isToday: Bool
        /// A day after today: nothing can have happened on it yet.
        public let isFuture: Bool
    }

    /// The pills either side of `selected`, `radius` days each way (7 pills at the default radius),
    /// oldest first. Nil when either key is not a valid `yyyy-MM-dd` date.
    public static func days(centeredOn selected: String,
                            today: String,
                            activeDays: Set<String>,
                            radius: Int = 3) -> [Day]? {
        guard let center = dayNumber(selected), let todayN = dayNumber(today) else { return nil }
        let r = max(0, radius)
        return (-r...r).map { offset in
            let n = center + offset
            let (y, m, d) = civil(n)
            let key = format(y, m, d)
            return Day(key: key,
                       weekday: weekdayOf(n),
                       dayOfMonth: d,
                       isActive: activeDays.contains(key),
                       isSelected: offset == 0,
                       isToday: n == todayN,
                       isFuture: n > todayN)
        }
    }

    /// `key` moved by `days` (negative = earlier). Nil for an invalid key.
    public static func shift(_ key: String, by days: Int) -> String? {
        guard let n = dayNumber(key) else { return nil }
        let (y, m, d) = civil(n + days)
        return format(y, m, d)
    }

    /// Whole days from `from` to `to` (positive when `to` is later). Nil for an invalid key.
    public static func distance(from: String, to: String) -> Int? {
        guard let a = dayNumber(from), let b = dayNumber(to) else { return nil }
        return b - a
    }

    // MARK: - One day's activity

    /// One workout as the summary needs it.
    public struct Activity: Equatable, Sendable {
        public let dayKey: String
        public let durationS: Int
        /// Effort (NOOP's HR-derived strain, 0–21) when the session was scored.
        public let strain: Double?
        public let energyKcal: Double?

        public init(dayKey: String, durationS: Int, strain: Double?, energyKcal: Double?) {
            self.dayKey = dayKey
            self.durationS = durationS
            self.strain = strain
            self.energyKcal = energyKcal
        }
    }

    /// What one day's sessions add up to.
    public struct Summary: Equatable, Sendable {
        public let count: Int
        public let totalDurationS: Int
        /// Sum of the sessions that carry an energy figure; nil when none does (never a fabricated 0).
        public let totalEnergyKcal: Double?
        /// The highest session Effort that day; nil when no session was scored.
        public let peakStrain: Double?

        /// True when the day has nothing to show, which is what draws the "Metrics will appear…" state.
        public var isEmpty: Bool { count == 0 }
    }

    /// The day's totals. Negative durations (a corrupt row) count as zero rather than subtracting.
    public static func summarize(_ activities: [Activity], on dayKey: String) -> Summary {
        let todays = activities.filter { $0.dayKey == dayKey }
        let energies = todays.compactMap(\.energyKcal)
        let strains = todays.compactMap(\.strain)
        return Summary(count: todays.count,
                       totalDurationS: todays.reduce(0) { $0 + max(0, $1.durationS) },
                       totalEnergyKcal: energies.isEmpty ? nil : energies.reduce(0, +),
                       peakStrain: strains.max())
    }

    // MARK: - Civil-calendar arithmetic

    /// Days since 1970-01-01 for a strict `yyyy-MM-dd` key; nil when malformed or not a real date.
    static func dayNumber(_ key: String) -> Int? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy { $0 >= "0" && $0 <= "9" } }),
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), d >= 1, d <= daysInMonth(y, m) else { return nil }
        return daysFromCivil(y, m, d)
    }

    static func daysInMonth(_ y: Int, _ m: Int) -> Int {
        switch m {
        case 2: return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    private static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }

    static func daysFromCivil(_ y0: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y0 - 1 : y0
        let era = floorDiv(y, 400)
        let yoe = y - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    static func civil(_ z0: Int) -> (Int, Int, Int) {
        let z = z0 + 719_468
        let era = floorDiv(z, 146_097)
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return (y, m, d)
    }

    /// 1970-01-01 was a Thursday (4).
    private static func weekdayOf(_ n: Int) -> Int {
        let w = (n + 4) % 7
        return w < 0 ? w + 7 : w
    }

    /// The day key of a `dayNumber`. Kotlin twin: `FitnessDayStrip.key`.
    static func key(_ n: Int) -> String {
        let (y, m, d) = civil(n)
        return format(y, m, d)
    }

    private static func format(_ y: Int, _ m: Int, _ d: Int) -> String {
        String(format: "%04d-%02d-%02d", y, m, d)
    }
}
