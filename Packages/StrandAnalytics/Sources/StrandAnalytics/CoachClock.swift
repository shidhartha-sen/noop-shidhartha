import Foundation

// CoachClock.swift — the "current time" line the AI Coach sends with every request.
//
// A language model has no clock. Without this, "how did I sleep last night?", "what should I do
// tonight?" or "is it too late for coffee?" are answered against whatever date the model assumes, and a
// question asked at 23:00 gets a morning plan. The device knows the time, so the coach is told: weekday,
// date, 24-hour local time, and the time zone with its UTC offset.
//
// Pure: the caller passes the instant and the zone; nothing here reads a clock or a Calendar. The date
// is computed arithmetically from the epoch (no locale, no calendar settings), so the line is the same
// bytes on every device and byte-identical to the Android twin `com.noop.analytics.CoachClock`.
// English on purpose: it is an instruction to the model, like the rest of the coach context, not text
// the wearer reads.

/// Builds the coach's "current time" context line. Byte-twin of Android `com.noop.analytics.CoachClock`.
public enum CoachClock {

    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let months = ["January", "February", "March", "April", "May", "June", "July",
                                 "August", "September", "October", "November", "December"]

    /// `Current time: Monday, 30 November 2026, 13:24 (America/Chicago, UTC-06:00).` plus one sentence
    /// telling the model to use it. `offsetSeconds` is the zone's offset from UTC AT that instant
    /// (daylight saving included), so the local time is `epochSeconds + offsetSeconds`.
    public static func nowLine(epochSeconds: Int, zoneId: String, offsetSeconds: Int) -> String {
        let local = epochSeconds + offsetSeconds
        // Floor division (Swift `/` truncates toward zero; an instant before 1970 must still land on the
        // right day). Kotlin uses Math.floorDiv / Math.floorMod for the same two values.
        let days = local >= 0 ? local / 86_400 : -((-local + 86_399) / 86_400)
        let secondOfDay = local - days * 86_400
        let (y, m, d) = civil(fromDays: days)
        let weekday = weekdays[((days + 4) % 7 + 7) % 7]   // 1970-01-01 was a Thursday
        let time = pad2(secondOfDay / 3600) + ":" + pad2((secondOfDay % 3600) / 60)
        let zone = zoneId.isEmpty ? "" : zoneId + ", "
        return "Current time: \(weekday), \(d) \(months[m - 1]) \(y), \(time) (\(zone)\(utcOffset(offsetSeconds))). "
            + "Use this for today, tonight, last night and how long ago things happened."
    }

    /// `UTC+05:30`, `UTC-06:00`, `UTC+00:00`.
    public static func utcOffset(_ seconds: Int) -> String {
        let sign = seconds < 0 ? "-" : "+"
        let a = abs(seconds)
        return "UTC" + sign + pad2(a / 3600) + ":" + pad2((a % 3600) / 60)
    }

    /// Year, month (1-12), day from days since 1970-01-01 — Howard Hinnant's `civil_from_days`, exact
    /// for every proleptic Gregorian date.
    public static func civil(fromDays days: Int) -> (year: Int, month: Int, day: Int) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return (y, m, d)
    }

    private static func pad2(_ v: Int) -> String {
        v < 10 ? "0\(v)" : "\(v)"
    }
}
