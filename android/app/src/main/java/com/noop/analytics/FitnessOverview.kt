package com.noop.analytics

import com.noop.data.LiftMuscle
import kotlin.math.ceil
import kotlin.math.floor

/**
 * The Fitness tab's pure model: everything its cards state about the last 30 days, worked out from rows
 * the app already stores. Twin of the Swift `FitnessOverview` (Packages/StrandAnalytics).
 *
 * Nothing here is a score, and nothing is stored. Day keys are local `yyyy-MM-dd` strings and all day
 * arithmetic goes through [FitnessDayStrip], so no time zone or locale enters it. The unit test pins the
 * Swift file's own output over a spread of cases.
 */
object FitnessOverview {

    /** The page's window: today and the 29 days before it. */
    const val WINDOW_DAYS = 30

    // MARK: - Calendar

    /** What one calendar cell shows. [OUTSIDE] pads the first and last week of a month. */
    enum class DayMark { OUTSIDE, REST, ONE, TWO, MANY, FUTURE }

    /** [key] is empty for an [DayMark.OUTSIDE] cell. */
    data class Cell(val key: String, val mark: DayMark, val isToday: Boolean)

    /** [cells] is whole weeks, seven cells each, starting on the caller's first weekday. */
    data class Month(val year: Int, val month: Int, val cells: List<Cell>)

    /**
     * Last month and this month. [counts] is activities per day key; [firstWeekday] is 0 = Sunday … 6 =
     * Saturday. Empty when [today] is not a valid key. Twin of Swift `FitnessOverview.months`.
     */
    fun months(today: String, counts: Map<String, Int>, firstWeekday: Int): List<Month> {
        val todayN = FitnessDayStrip.dayNumber(today) ?: return emptyList()
        val (y, m, _) = FitnessDayStrip.civil(todayN)
        val previous = if (m == 1) y - 1 to 12 else y to m - 1
        return listOf(previous, y to m).map { (year, month) ->
            val first = FitnessDayStrip.daysFromCivil(year, month, 1)
            val length = FitnessDayStrip.daysInMonth(year, month)
            val lead = (((first + 4 - firstWeekday) % 7) + 7) % 7
            val total = (lead + length + 6) / 7 * 7
            val cells = (0 until total).map { i ->
                val offset = i - lead
                if (offset < 0 || offset >= length) {
                    Cell("", DayMark.OUTSIDE, false)
                } else {
                    val n = first + offset
                    val key = FitnessDayStrip.key(n)
                    Cell(key, mark(counts[key] ?: 0, n > todayN), n == todayN)
                }
            }
            Month(year, month, cells)
        }
    }

    /** Twin of Swift `FitnessOverview.mark`. */
    private fun mark(count: Int, isFuture: Boolean): DayMark = when {
        isFuture -> DayMark.FUTURE
        count < 1 -> DayMark.REST
        count == 1 -> DayMark.ONE
        count == 2 -> DayMark.TWO
        else -> DayMark.MANY
    }

    // MARK: - Activity summary

    data class ActivitySummary(
        val startKey: String,
        val endKey: String,
        val totalS: Int,
        /**
         * This window minus the one before it. Null when the earlier window holds no activity at all, so a
         * first month of use is not reported as a gain.
         */
        val changeS: Int?,
        /** Running total at the end of each day, oldest first. */
        val cumulativeS: List<Int>,
        /** The same for the window before. Empty when that window holds no activity. */
        val previousCumulativeS: List<Int>,
        /** Days of the window that had an activity, as indexes into [cumulativeS]. */
        val activeDays: List<Int>,
    )

    /**
     * Time spent active over the window and the window before it. Null when [today] is not a valid key.
     * Twin of Swift `FitnessOverview.activitySummary`.
     */
    fun activitySummary(
        activities: List<FitnessDayStrip.Activity>,
        today: String,
        days: Int = WINDOW_DAYS,
    ): ActivitySummary? {
        if (days <= 0) return null
        val todayN = FitnessDayStrip.dayNumber(today) ?: return null
        val start = todayN - days + 1
        val current = IntArray(days)
        val previous = IntArray(days)
        val active = sortedSetOf<Int>()
        var hadPrevious = false
        for (a in activities) {
            val n = FitnessDayStrip.dayNumber(a.dayKey) ?: continue
            val seconds = maxOf(0, a.durationS)
            val i = n - start
            if (i in 0 until days) {
                current[i] += seconds
                active += i
            } else if (i in -days until 0) {
                previous[i + days] += seconds
                hadPrevious = true
            }
        }
        val now = running(current)
        val before = running(previous)
        return ActivitySummary(
            startKey = FitnessDayStrip.key(start),
            endKey = today,
            totalS = now[days - 1],
            changeS = if (hadPrevious) now[days - 1] - before[days - 1] else null,
            cumulativeS = now,
            previousCumulativeS = if (hadPrevious) before else emptyList(),
            activeDays = active.toList(),
        )
    }

    /** Twin of Swift `FitnessOverview.running`. */
    private fun running(values: IntArray): List<Int> {
        var sum = 0
        return values.map { sum += it; sum }
    }

    // MARK: - Strain performance

    /** One scored day with the target band its recovery earned. All three numbers share one axis. */
    data class StrainDay(val day: String, val strain: Double, val targetLow: Double, val targetHigh: Double)

    enum class Against { BELOW, WITHIN, ABOVE }

    /**
     * [index] 0 is the window's first day. [position] is where the day landed against its own band: 0 is
     * the band's lower edge, 1 its upper edge.
     */
    data class StrainPoint(val index: Int, val position: Double)

    /**
     * [latest] is the last plotted day's standing, and [percent] how far past the nearer edge it fell, as
     * a percentage of that edge. 0 inside the band.
     */
    data class StrainPerformance(val points: List<StrainPoint>, val latest: Against, val percent: Int)

    /**
     * Each day's strain against that day's own target. Today joins once it has reached the lower edge:
     * until then the day is unfinished, not below target. Null when no day can be placed.
     * Twin of Swift `FitnessOverview.strainPerformance`.
     */
    fun strainPerformance(days: List<StrainDay>, today: String, window: Int = WINDOW_DAYS): StrainPerformance? {
        val todayN = FitnessDayStrip.dayNumber(today) ?: return null
        val start = todayN - window + 1
        val placed = days.mapNotNull { d ->
            val n = FitnessDayStrip.dayNumber(d.day) ?: return@mapNotNull null
            if (n < start || n > todayN || d.targetLow <= 0 || d.targetHigh <= d.targetLow) return@mapNotNull null
            if (n == todayN && d.strain < d.targetLow) return@mapNotNull null
            (n - start) to d
        }.sortedBy { it.first }
        val last = placed.lastOrNull()?.second ?: return null
        val points = placed.map { (i, d) -> StrainPoint(i, (d.strain - d.targetLow) / (d.targetHigh - d.targetLow)) }
        return when {
            last.strain > last.targetHigh ->
                StrainPerformance(points, Against.ABOVE, percent((last.strain - last.targetHigh) / last.targetHigh))
            last.strain < last.targetLow ->
                StrainPerformance(points, Against.BELOW, percent((last.targetLow - last.strain) / last.targetLow))
            else -> StrainPerformance(points, Against.WITHIN, 0)
        }
    }

    /** A non-negative fraction as a whole percentage. Twin of Swift `FitnessOverview.percent`. */
    private fun percent(fraction: Double): Int = floor(fraction * 100 + 0.5).toInt()

    // MARK: - Cardio

    /**
     * The last week's load against the long-run load, as a description and not a warning: within a tenth
     * either way reads as steady. Null without a long-run load to compare with.
     * Twin of Swift `FitnessOverview.loadAgainstUsual`.
     */
    fun loadAgainstUsual(acute: Double, chronic: Double): Against? = when {
        chronic <= 0 -> null
        acute > chronic * 1.1 -> Against.ABOVE
        acute < chronic * 0.9 -> Against.BELOW
        else -> Against.WITHIN
    }

    enum class Focus { LOW_AEROBIC, HIGH_AEROBIC, ANAEROBIC }

    /** [share] is 0…1 of the time spent in any zone. */
    data class FocusShare(val focus: Focus, val share: Double, val percent: Int)

    /**
     * How time in heart-rate zones divides: zones 1–2 low aerobic, 3–4 high aerobic, 5 anaerobic.
     * Largest first. Empty without five zones of usable minutes. Twin of Swift `FitnessOverview.cardioFocus`.
     */
    fun cardioFocus(zoneMinutes: List<Double>): List<FocusShare> {
        if (zoneMinutes.size != 5) return emptyList()
        val z = zoneMinutes.map { maxOf(0.0, it) }
        val parts = listOf(z[0] + z[1], z[2] + z[3], z[4])
        val total = parts[0] + parts[1] + parts[2]
        if (total <= 0) return emptyList()
        return Focus.entries.mapIndexed { i, f -> FocusShare(f, parts[i] / total, percent(parts[i] / total)) }
            .sortedByDescending { it.share }
    }

    /**
     * The newest heart-rate recovery against the average of the ones before it, in beats: within 3 reads
     * as typical. Null with fewer than two readings. Twin of Swift `FitnessOverview.recoveryAgainstUsual`.
     */
    fun recoveryAgainstUsual(beats: List<Int>): Against? {
        if (beats.size < 2) return null
        val earlier = beats.dropLast(1)
        val mean = earlier.sum().toDouble() / earlier.size
        return when {
            beats.last() > mean + 3 -> Against.ABOVE
            beats.last() < mean - 3 -> Against.BELOW
            else -> Against.WITHIN
        }
    }

    // MARK: - Strength

    /** The wheel's six sectors, clockwise from the top. */
    enum class BodyRegion { CHEST, BACK, LEGS, SHOULDERS, CORE, ARMS }

    /** The sector a muscle belongs to. The neck has none. Twin of Swift `FitnessOverview.region`. */
    fun region(muscle: LiftMuscle): BodyRegion? = when (muscle) {
        LiftMuscle.chest -> BodyRegion.CHEST
        LiftMuscle.lats, LiftMuscle.upperBack, LiftMuscle.traps, LiftMuscle.lowerBack -> BodyRegion.BACK
        LiftMuscle.quads, LiftMuscle.hamstrings, LiftMuscle.glutes,
        LiftMuscle.adductors, LiftMuscle.abductors, LiftMuscle.calves -> BodyRegion.LEGS
        LiftMuscle.frontDelts, LiftMuscle.sideDelts, LiftMuscle.rearDelts -> BodyRegion.SHOULDERS
        LiftMuscle.abs, LiftMuscle.obliques -> BodyRegion.CORE
        LiftMuscle.triceps, LiftMuscle.biceps, LiftMuscle.forearms -> BodyRegion.ARMS
        LiftMuscle.neck -> null
    }

    /** The fields of a logged set the strength cards need. [sessionTs] is the session's start, unix seconds. */
    data class StrengthSet(
        val sessionId: String,
        val sessionTs: Long,
        val exercise: String,
        val isWarmup: Boolean,
        val weightKg: Double?,
        val reps: Int?,
        val primary: LiftMuscle?,
        val secondary: List<LiftMuscle>,
    )

    data class RegionStat(
        val region: BodyRegion,
        /** Weight times reps of the working sets whose main muscle is here. */
        val volumeKg: Double,
        /** Sessions with at least one of those sets. */
        val sessions: Int,
        /** Sets, a main muscle counting 1 and a helping one 0.5, at most once per set. */
        val sets: Double,
    )

    /**
     * All six regions in wheel order. Warm-ups and sets with zero reps are left out everywhere.
     * Twin of Swift `FitnessOverview.regionStats`.
     */
    fun regionStats(sets: List<StrengthSet>): List<RegionStat> {
        val volume = HashMap<BodyRegion, Double>()
        val sessions = HashMap<BodyRegion, MutableSet<String>>()
        val credit = HashMap<BodyRegion, Double>()
        for (s in sets) {
            if (!isWorking(s)) continue
            val main = s.primary?.let(::region)
            if (main != null) {
                val w = s.weightKg
                val r = s.reps
                if (w != null && r != null && w > 0 && r > 0) volume[main] = (volume[main] ?: 0.0) + w * r
                sessions.getOrPut(main) { HashSet() } += s.sessionId
                credit[main] = (credit[main] ?: 0.0) + LiftMuscle.directSetCredit
            }
            for (helped in s.secondary.mapNotNull(::region).toSet()) {
                if (helped != main) credit[helped] = (credit[helped] ?: 0.0) + LiftMuscle.indirectSetCredit
            }
        }
        return BodyRegion.entries.map {
            RegionStat(it, volume[it] ?: 0.0, sessions[it]?.size ?: 0, credit[it] ?: 0.0)
        }
    }

    /** Twin of Swift `FitnessOverview.isWorking`. */
    private fun isWorking(s: StrengthSet): Boolean = !s.isWarmup && s.reps != 0

    /**
     * How many of the wheel's four rings each value fills, against the largest one. Any value above zero
     * fills at least one. Twin of Swift `FitnessOverview.ringLevels`.
     */
    fun ringLevels(values: List<Double>): List<Int> {
        val top = values.maxOrNull() ?: 0.0
        if (top <= 0) return values.map { 0 }
        return values.map { v -> if (v <= 0) 0 else ceil(v / top * 4).toInt().coerceIn(1, 4) }
    }

    data class Progression(
        val exercise: String,
        val sessions: Int,
        /**
         * One value per session, oldest first: the best estimated one-rep max in kilograms, or the most
         * reps for an exercise never logged with a weight.
         */
        val values: List<Double>,
    )

    /**
     * The exercises trained in the most sessions, with how each one moved. An exercise needs two sessions
     * to have a line. Twin of Swift `FitnessOverview.progression`.
     */
    fun progression(sets: List<StrengthSet>, limit: Int = 3): List<Progression> {
        class Session(val id: String, val ts: Long) { var oneRepMax: Double? = null; var reps = 0 }
        val byExercise = LinkedHashMap<String, LinkedHashMap<String, Session>>()
        for (s in sets) {
            if (!isWorking(s)) continue
            val session = byExercise.getOrPut(s.exercise) { LinkedHashMap() }
                .getOrPut(s.sessionId) { Session(s.sessionId, s.sessionTs) }
            LiftMetrics.estimatedOneRepMaxKg(s.weightKg, s.reps)?.let { e ->
                session.oneRepMax = maxOf(session.oneRepMax ?: e, e)
            }
            session.reps = maxOf(session.reps, s.reps ?: 0)
        }
        val out = ArrayList<Pair<Long, Progression>>()
        for ((exercise, found) in byExercise) {
            val sessions = found.values.sortedWith(compareBy({ it.ts }, { it.id }))
            val weighted = sessions.mapNotNull { it.oneRepMax }
            val values = weighted.ifEmpty { sessions.filter { it.reps > 0 }.map { it.reps.toDouble() } }
            if (values.size < 2) continue
            out += sessions.last().ts to Progression(exercise, sessions.size, values)
        }
        return out.sortedWith(
            compareByDescending<Pair<Long, Progression>> { it.second.sessions }
                .thenByDescending { it.first }
                .thenBy { it.second.exercise },
        ).take(maxOf(0, limit)).map { it.second }
    }

    // MARK: - Templates

    data class TemplateItem(val sets: Int?, val reps: Int?, val weightKg: Double?)

    /** [volumeKg] is planned weight times reps over the items that state both, null when none does. */
    data class TemplateSummary(val exercises: Int, val sets: Int, val volumeKg: Double?)

    /** What a template plans. An item with no set count is one set. Twin of Swift `FitnessOverview.templateSummary`. */
    fun templateSummary(items: List<TemplateItem>): TemplateSummary {
        var sets = 0
        var volume = 0.0
        for (item in items) {
            val n = maxOf(1, item.sets ?: 1)
            sets += n
            val r = item.reps
            val w = item.weightKg
            if (r != null && w != null && r > 0 && w > 0) volume += n.toDouble() * r.toDouble() * w
        }
        return TemplateSummary(items.size, sets, if (volume > 0) volume else null)
    }

    /**
     * Which templates the page shows: the pinned ones in pin order, or, with nothing pinned, all of them
     * up to four, else the first three so a "see more" tile completes the grid.
     * Twin of Swift `FitnessOverview.visibleTemplates`.
     */
    fun visibleTemplates(ids: List<String>, pinned: List<String>): List<String> {
        val known = ids.toSet()
        val pins = pinned.filter { it in known }
        if (pins.isNotEmpty()) return pins
        return if (ids.size <= 4) ids else ids.take(3)
    }
}
