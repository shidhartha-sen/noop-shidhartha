package com.noop.analytics

/**
 * The Fitness tab's pure model: the strip of day pills across its top, and what one day's activity adds
 * up to. Twin of the Apple `FitnessDayStrip` (Packages/StrandAnalytics).
 *
 * Day keys are local `yyyy-MM-dd` strings, and the arithmetic on them is plain civil-calendar arithmetic
 * over the proleptic Gregorian calendar (Howard Hinnant's days-from-civil). No time zone or locale enters
 * it, so a DST change or a locale switch cannot move a pill, and the output is byte-identical to the
 * Swift twin. The Kotlin unit test for this object pins a literal pasted from the Swift file compiled
 * standalone.
 */
object FitnessDayStrip {

    /** One pill in the strip. [weekday] is 0 = Sunday … 6 = Saturday. */
    data class Day(
        val key: String,
        val weekday: Int,
        val dayOfMonth: Int,
        /** True when the day has at least one workout or lift session; false shows the rest glyph. */
        val isActive: Boolean,
        val isSelected: Boolean,
        val isToday: Boolean,
        /** A day after today: nothing can have happened on it yet. */
        val isFuture: Boolean,
    )

    /**
     * The pills either side of [selected], [radius] days each way (7 at the default), oldest first.
     * Null when either key is not a valid `yyyy-MM-dd` date.
     * Swift twin: `FitnessDayStrip.days(centeredOn:)`.
     */
    fun days(selected: String, today: String, activeDays: Set<String>, radius: Int = 3): List<Day>? {
        val center = dayNumber(selected) ?: return null
        val todayN = dayNumber(today) ?: return null
        val r = maxOf(0, radius)
        return (-r..r).map { offset ->
            val n = center + offset
            val (y, m, d) = civil(n)
            val key = format(y, m, d)
            Day(
                key = key,
                weekday = weekdayOf(n),
                dayOfMonth = d,
                isActive = key in activeDays,
                isSelected = offset == 0,
                isToday = n == todayN,
                isFuture = n > todayN,
            )
        }
    }

    /**
     * [key] moved by [days] (negative = earlier). Null for an invalid key.
     * Swift twin: `FitnessDayStrip.shift`.
     */
    fun shift(key: String, days: Int): String? {
        val n = dayNumber(key) ?: return null
        val (y, m, d) = civil(n + days)
        return format(y, m, d)
    }

    /**
     * Whole days from [from] to [to] (positive when [to] is later). Null for an invalid key.
     * Swift twin: `FitnessDayStrip.distance`.
     */
    fun distance(from: String, to: String): Int? {
        val a = dayNumber(from) ?: return null
        val b = dayNumber(to) ?: return null
        return b - a
    }

    /** One workout as the summary needs it. [strain] is NOOP's HR-derived Effort when scored. */
    data class Activity(val dayKey: String, val durationS: Int, val strain: Double?, val energyKcal: Double?)

    /** What one day's sessions add up to. */
    data class Summary(
        val count: Int,
        val totalDurationS: Int,
        /** Sum of the sessions that carry an energy figure; null when none does (never a fabricated 0). */
        val totalEnergyKcal: Double?,
        /** The highest session Effort that day; null when no session was scored. */
        val peakStrain: Double?,
    ) {
        /** True when the day has nothing to show, which draws the "Metrics will appear…" state. */
        val isEmpty: Boolean get() = count == 0
    }

    /**
     * The day's totals. Negative durations (a corrupt row) count as zero rather than subtracting.
     * Swift twin: `FitnessDayStrip.summarize`.
     */
    fun summarize(activities: List<Activity>, dayKey: String): Summary {
        val todays = activities.filter { it.dayKey == dayKey }
        val energies = todays.mapNotNull { it.energyKcal }
        val strains = todays.mapNotNull { it.strain }
        return Summary(
            count = todays.size,
            totalDurationS = todays.fold(0) { acc, a -> acc + maxOf(0, a.durationS) },
            totalEnergyKcal = if (energies.isEmpty()) null else energies.fold(0.0) { acc, e -> acc + e },
            peakStrain = strains.maxOrNull(),
        )
    }

    // ---- Civil-calendar arithmetic ----

    /**
     * Days since 1970-01-01 for a strict `yyyy-MM-dd` key; null when malformed or not a real date.
     * Swift twin: `FitnessDayStrip.dayNumber`.
     */
    internal fun dayNumber(key: String): Int? {
        val parts = key.split("-")
        if (parts.size != 3 || parts[0].length != 4 || parts[1].length != 2 || parts[2].length != 2) return null
        if (!parts.all { p -> p.all { it in '0'..'9' } }) return null
        val y = parts[0].toInt()
        val m = parts[1].toInt()
        val d = parts[2].toInt()
        if (m !in 1..12 || d < 1 || d > daysInMonth(y, m)) return null
        return daysFromCivil(y, m, d)
    }

    /** Swift twin: `FitnessDayStrip.daysInMonth`. */
    internal fun daysInMonth(y: Int, m: Int): Int = when (m) {
        2 -> if ((y % 4 == 0 && y % 100 != 0) || y % 400 == 0) 29 else 28
        4, 6, 9, 11 -> 30
        else -> 31
    }

    /** Swift twin: `FitnessDayStrip.floorDiv`. */
    private fun floorDiv(a: Int, b: Int): Int = Math.floorDiv(a, b)

    /** Swift twin: `FitnessDayStrip.daysFromCivil`. */
    internal fun daysFromCivil(y0: Int, m: Int, d: Int): Int {
        val y = if (m <= 2) y0 - 1 else y0
        val era = floorDiv(y, 400)
        val yoe = y - era * 400
        val mp = (m + 9) % 12
        val doy = (153 * mp + 2) / 5 + d - 1
        val doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    /** Swift twin: `FitnessDayStrip.civil`. */
    internal fun civil(z0: Int): Triple<Int, Int, Int> {
        val z = z0 + 719_468
        val era = floorDiv(z, 146_097)
        val doe = z - era * 146_097
        val yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        val doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        val mp = (5 * doy + 2) / 153
        val d = doy - (153 * mp + 2) / 5 + 1
        val m = if (mp < 10) mp + 3 else mp - 9
        val y = yoe + era * 400 + if (m <= 2) 1 else 0
        return Triple(y, m, d)
    }

    /** 1970-01-01 was a Thursday (4). Swift twin: `FitnessDayStrip.weekdayOf`. */
    private fun weekdayOf(n: Int): Int = Math.floorMod(n + 4, 7)

    /** The day key of a [dayNumber]. Swift twin: `FitnessDayStrip.key`. */
    internal fun key(n: Int): String {
        val (y, m, d) = civil(n)
        return format(y, m, d)
    }

    /** Swift twin: `FitnessDayStrip.format`. */
    private fun format(y: Int, m: Int, d: Int): String =
        String.format(java.util.Locale.US, "%04d-%02d-%02d", y, m, d)
}
