package com.noop.analytics

// CoachClock.kt — the "current time" line the AI Coach sends with every request.
//
// A language model has no clock. Without this, "how did I sleep last night?", "what should I do
// tonight?" or "is it too late for coffee?" are answered against whatever date the model assumes, and a
// question asked at 23:00 gets a morning plan. The device knows the time, so the coach is told: weekday,
// date, 24-hour local time, and the time zone with its UTC offset.
//
// Pure: the caller passes the instant and the zone; nothing here reads a clock or a Calendar. The date is
// computed arithmetically from the epoch (no locale, no calendar settings), so the line is the same bytes
// on every device and byte-identical to the Swift twin `StrandAnalytics.CoachClock`. English on purpose:
// it is an instruction to the model, like the rest of the coach context, not text the wearer reads.

/** Builds the coach's "current time" context line. Byte-twin of Swift `CoachClock`. */
object CoachClock {

    /** `Current time: Monday, 30 November 2026, 13:24 (America/Chicago, UTC-06:00).` plus one sentence
     *  telling the model to use it. [offsetSeconds] is the zone's offset from UTC AT that instant.
     *  Swift twin: `CoachClock.nowLine`. */
    fun nowLine(epochSeconds: Long, zoneId: String, offsetSeconds: Int): String {
        val weekdays = listOf("Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday")
        val months = listOf(
            "January", "February", "March", "April", "May", "June", "July",
            "August", "September", "October", "November", "December",
        )
        val local = epochSeconds + offsetSeconds
        val days = Math.floorDiv(local, 86_400L)
        val secondOfDay = (local - days * 86_400L).toInt()
        val (y, m, d) = civil(days)
        val weekday = weekdays[Math.floorMod(days + 4, 7L).toInt()]   // 1970-01-01 was a Thursday
        val time = pad2(secondOfDay / 3600) + ":" + pad2((secondOfDay % 3600) / 60)
        val zone = if (zoneId.isEmpty()) "" else "$zoneId, "
        return "Current time: $weekday, $d ${months[m - 1]} $y, $time ($zone${utcOffset(offsetSeconds)}). " +
            "Use this for today, tonight, last night and how long ago things happened."
    }

    /** `UTC+05:30`, `UTC-06:00`, `UTC+00:00`. Swift twin: `CoachClock.utcOffset`. */
    private fun utcOffset(seconds: Int): String {
        val sign = if (seconds < 0) "-" else "+"
        val a = Math.abs(seconds)
        return "UTC" + sign + pad2(a / 3600) + ":" + pad2((a % 3600) / 60)
    }

    /** Year, month (1-12), day from days since 1970-01-01 (Hinnant's `civil_from_days`).
     *  Swift twin: `CoachClock.civil`. */
    fun civil(days: Long): Triple<Long, Int, Int> {
        val z = days + 719_468L
        val era = (if (z >= 0) z else z - 146_096L) / 146_097L
        val doe = z - era * 146_097L
        val yoe = (doe - doe / 1460L + doe / 36_524L - doe / 146_096L) / 365L
        val doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
        val mp = (5L * doy + 2L) / 153L
        val d = (doy - (153L * mp + 2L) / 5L + 1L).toInt()
        val m = (if (mp < 10L) mp + 3L else mp - 9L).toInt()
        val y = yoe + era * 400L + (if (m <= 2) 1L else 0L)
        return Triple(y, m, d)
    }

    /** Swift twin: `CoachClock.pad2`. */
    private fun pad2(v: Int): String = if (v < 10) "0$v" else "$v"
}
