package com.noop.analytics

import com.noop.analytics.FitnessOverview.StrainDay
import com.noop.analytics.FitnessOverview.StrengthSet
import com.noop.analytics.FitnessOverview.TemplateItem
import com.noop.data.LiftMuscle
import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Locale

/**
 * Oracle twin of the Apple `FitnessOverviewTests`. [EXPECTED] is the output of the Swift
 * `FitnessOverview.swift` over the same cases [render] walks, pasted verbatim, so a drift in either
 * implementation fails here.
 */
class FitnessOverviewTest {
    private fun num(v: Double) = String.format(Locale.US, "%.6f", v)
    private fun list(v: List<Int>) = v.joinToString(" ")

    /** The Swift spelling of a Kotlin enum name: LOW_AEROBIC -> lowAerobic. */
    private fun swift(e: Enum<*>?): String {
        if (e == null) return "nil"
        val parts = e.name.lowercase(Locale.US).split("_")
        return parts.first() + parts.drop(1).joinToString("") { p -> p.replaceFirstChar { it.uppercase(Locale.US) } }
    }

    private fun lift(
        id: String, ts: Long, ex: String, w: Double?, r: Int?, p: LiftMuscle?,
        s: List<LiftMuscle> = emptyList(), warm: Boolean = false,
    ) = StrengthSet(id, ts, ex, warm, w, r, p, s)

    private fun render(): List<String> {
        val out = mutableListOf<String>()
        val counts = mapOf("2026-12-01" to 1, "2027-01-01" to 2, "2027-01-02" to 4, "2024-02-29" to 1, "2024-03-31" to 3)
        for ((today, first) in listOf("2027-01-02" to 0, "2024-03-15" to 1, "2026-03-01" to 6, "nope" to 0)) {
            for (m in FitnessOverview.months(today, counts, first)) {
                val marks = m.cells.joinToString("") { c ->
                    val mark = when (c.mark) {
                        FitnessOverview.DayMark.OUTSIDE -> "_"
                        FitnessOverview.DayMark.REST -> "0"
                        FitnessOverview.DayMark.ONE -> "1"
                        FitnessOverview.DayMark.TWO -> "2"
                        FitnessOverview.DayMark.MANY -> "3"
                        FitnessOverview.DayMark.FUTURE -> "."
                    }
                    if (c.isToday) "[$mark]" else mark
                }
                out += "$today/$first ${m.year}-${m.month} $marks"
            }
        }

        val acts = listOf(
            "2027-01-02" to 1800, "2026-12-04" to 600, "2026-12-03" to 900, "2026-11-04" to 50,
            "2026-11-03" to 7777, "2026-12-20" to 1200, "2026-12-20" to 300, "2026-12-25" to -60,
            "2027-01-03" to 999, "bad" to 5,
        ).map { FitnessDayStrip.Activity(it.first, it.second, null, null) }
        for (set in listOf(acts, listOf(acts[0]), emptyList())) {
            val s = FitnessOverview.activitySummary(set, "2027-01-02")!!
            out += "${s.startKey} ${s.totalS} ${s.changeS ?: "nil"} | ${list(s.cumulativeS)} | " +
                "${list(s.previousCumulativeS)} | ${list(s.activeDays)}"
        }

        val base = listOf(
            StrainDay("2026-12-31", 9.0, 10.0, 14.0), StrainDay("2026-12-04", 16.0, 14.0, 18.0),
            StrainDay("2026-12-03", 1.0, 4.0, 10.0), StrainDay("2026-12-10", 3.0, 10.0, 10.0),
        )
        for (extra in listOf(null, 5.0, 18.4, 12.0)) {
            val days = base + listOfNotNull(extra?.let { StrainDay("2027-01-02", it, 10.0, 14.0) })
            val p = FitnessOverview.strainPerformance(days, "2027-01-02")!!
            out += "strain ${swift(p.latest)} ${p.percent} " + p.points.joinToString(" ") { "${it.index}:${num(it.position)}" }
        }

        for ((a, c) in listOf(11.1 to 10.0, 11.0 to 10.0, 8.9 to 10.0, 9.5 to 10.0, 5.0 to 0.0)) {
            out += "load $a/$c ${swift(FitnessOverview.loadAgainstUsual(a, c))}"
        }
        for (z in listOf(
            listOf(10.0, 20.0, 30.0, 5.0, 2.5), List(5) { 0.0 }, listOf(1.0, 1.0, 1.0, 1.0, 2.0),
            List(4) { 5.0 }, listOf(-4.0, 0.0, 0.0, 0.0, 3.0),
        )) {
            out += "focus " + FitnessOverview.cardioFocus(z).joinToString(" ") { "${swift(it.focus)}:${num(it.share)}:${it.percent}" }
        }
        for (b in listOf(emptyList(), listOf(30), listOf(30, 34), listOf(30, 33), listOf(30, 32, 20))) {
            out += "hrr ${list(b)} ${swift(FitnessOverview.recoveryAgainstUsual(b))}"
        }

        val sets = listOf(
            lift("a", 100, "Bench Press", 60.0, 10, LiftMuscle.chest, listOf(LiftMuscle.triceps, LiftMuscle.frontDelts, LiftMuscle.biceps)),
            lift("a", 100, "Bench Press", 40.0, 10, LiftMuscle.chest, listOf(LiftMuscle.triceps), warm = true),
            lift("a", 100, "Bench Press", 62.5, 8, LiftMuscle.chest, listOf(LiftMuscle.triceps)),
            lift("b", 300, "Bench Press", 65.0, 8, LiftMuscle.chest, listOf(LiftMuscle.triceps)),
            lift("c", 200, "Bench Press", 65.0, 0, LiftMuscle.chest),
            lift("c", 200, "Bench Press", 61.25, 9, LiftMuscle.chest),
            lift("a", 100, "Plank", null, 1, LiftMuscle.abs), lift("b", 300, "Plank", null, null, LiftMuscle.abs),
            lift("a", 100, "Pullups", null, 8, LiftMuscle.lats, listOf(LiftMuscle.biceps)),
            lift("b", 300, "Pullups", null, 10, LiftMuscle.lats, listOf(LiftMuscle.biceps, LiftMuscle.upperBack)),
            lift("b", 300, "Squat", 100.0, 5, LiftMuscle.quads, listOf(LiftMuscle.glutes, LiftMuscle.lowerBack)),
            lift("c", 200, "Squat", 102.5, 5, LiftMuscle.quads),
            lift("c", 200, "Neck curl", 10.0, 10, LiftMuscle.neck, listOf(LiftMuscle.traps)),
            lift("c", 200, "Mystery", 10.0, 10, null, listOf(LiftMuscle.calves)),
        )
        val stats = FitnessOverview.regionStats(sets)
        out += "regions " + stats.joinToString(" ") { "${swift(it.region)}:${num(it.volumeKg)}:${it.sessions}:${num(it.sets)}" }
        out += "levels " + listOf(stats.map { it.volumeKg }, listOf(0.0, 25.0, 25.01, 75.0, 100.0), listOf(0.0, 0.0))
            .joinToString(" / ") { list(FitnessOverview.ringLevels(it)) }
        for (p in FitnessOverview.progression(sets, limit = 9)) {
            out += "prog ${p.exercise} ${p.sessions} " + p.values.joinToString(" ") { num(it) }
        }

        for (items in listOf(
            listOf(TemplateItem(3, 8, 60.0), TemplateItem(null, 10, null)), listOf(TemplateItem(0, null, 20.0)), emptyList(),
        )) {
            val t = FitnessOverview.templateSummary(items)
            out += "template ${t.exercises} ${t.sets} ${t.volumeKg?.let { num(it) } ?: "nil"}"
        }
        for ((ids, pins) in listOf(
            listOf("a", "b", "c", "d") to emptyList(), listOf("a", "b", "c", "d", "e") to emptyList(),
            listOf("a", "b", "c") to listOf("c", "x", "a"), emptyList<String>() to listOf("a"),
        )) {
            out += "visible " + FitnessOverview.visibleTemplates(ids, pins).joinToString(",")
        }
        return out
    }

    @Test fun matchesTheSwiftOracle() {
        assertEquals(EXPECTED.joinToString("\n"), render().joinToString("\n"))
    }

    @Test fun everyMuscleButTheNeckHasARegion() {
        assertEquals(listOf(LiftMuscle.neck), LiftMuscle.entries.filter { FitnessOverview.region(it) == null })
    }

    private companion object {
        val EXPECTED = listOf(
        "2027-01-02/0 2026-12 __1000000000000000000000000000000__",
        "2027-01-02/0 2027-1 _____2[3].............................______",
        "2024-03-15/1 2024-2 ___00000000000000000000000000001___",
        "2024-03-15/1 2024-3 ____00000000000000[0]................",
        "2026-03-01/6 2026-2 _0000000000000000000000000000______",
        "2026-03-01/6 2026-3 _[0]..............................___",
        "2026-12-04 3900 2950 | 600 600 600 600 600 600 600 600 600 600 600 600 600 600 600 600 2100 2100 2100 2100 2100 2100 2100 2100 2100 2100 2100 2100 2100 3900 | 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 950 | 0 16 21 29",
        "2026-12-04 1800 nil | 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1800 |  | 29",
        "2026-12-04 0 nil | 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 |  | ",
        "strain below 10 0:0.500000 27:-0.250000",
        "strain below 10 0:0.500000 27:-0.250000",
        "strain above 31 0:0.500000 27:-0.250000 29:2.100000",
        "strain within 0 0:0.500000 27:-0.250000 29:0.500000",
        "load 11.1/10.0 above",
        "load 11.0/10.0 within",
        "load 8.9/10.0 below",
        "load 9.5/10.0 within",
        "load 5.0/0.0 nil",
        "focus highAerobic:0.518519:52 lowAerobic:0.444444:44 anaerobic:0.037037:4",
        "focus ",
        "focus lowAerobic:0.333333:33 highAerobic:0.333333:33 anaerobic:0.333333:33",
        "focus ",
        "focus anaerobic:1.000000:100 lowAerobic:0.000000:0 highAerobic:0.000000:0",
        "hrr  nil",
        "hrr 30 nil",
        "hrr 30 34 above",
        "hrr 30 33 within",
        "hrr 30 32 20 below",
        "regions chest:2171.250000:3:4.000000 back:0.000000:2:3.000000 legs:1012.500000:2:2.500000 shoulders:0.000000:0:0.500000 core:0.000000:2:2.000000 arms:0.000000:0:2.500000",
        "levels 4 0 2 0 0 0 / 0 1 2 3 4 / 0 0",
        "prog Bench Press 3 80.000000 79.625000 82.333333",
        "prog Pullups 2 8.000000 10.000000",
        "prog Squat 2 119.583333 116.666667",
        "template 2 4 1440.000000",
        "template 1 1 nil",
        "template 0 0 nil",
        "visible a,b,c,d",
        "visible a,b,c",
        "visible c,a",
        "visible ",
        )
    }
}
