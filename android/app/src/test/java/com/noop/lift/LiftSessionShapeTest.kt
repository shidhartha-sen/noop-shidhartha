package com.noop.lift

import com.noop.data.LiftProgramItemRow
import com.noop.data.LiftSetPlan
import com.noop.data.LiftSetTarget
import com.noop.data.targets
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Supersets, a plan for each set, pausing, and changing the order of a running session.
 * Same cases as Swift `LiftSessionShapeTests`.
 */
class LiftSessionShapeTest {
    private fun slot(e: Int, s: Int) = LiftSlot(e, s)

    private fun line(name: String, sets: Int = 2, rest: Int = 60, linked: Boolean = false, plan: List<LiftSetTarget> = emptyList()) =
        LiftPlanItem(name, targetSets = sets, restSec = rest, programItemId = name, setPlan = plan, linkedToNext = linked)

    private fun engine(vararg plan: LiftPlanItem) = LiftSessionEngine(plan.toList(), 1000)

    // MARK: Supersets

    @Test fun aSupersetGoesRoundItsLinesAndRestsOncePerRound() {
        var e = engine(line("A", linked = true), line("B"), line("C", sets = 1)).advance(1000)
        val order = ArrayList<LiftSlot?>()
        val rests = ArrayList<Int?>()
        for (t in 1L..5L) {
            order += e.currentSlot
            e = e.advance(1000 + t * 100)
            rests += e.restRemaining(1000 + t * 100)
            e = e.advance(1000 + t * 100 + 10)
        }
        assertEquals(listOf(slot(0, 1), slot(1, 1), slot(0, 2), slot(1, 2), slot(2, 1)), order)
        assertEquals(listOf(0, 60, 0, 60, 60), rests)
    }

    @Test fun aLineWithSetsLeftWhenItsPartnerIsDoneRestsAsPlanned() {
        var e = engine(line("A", linked = true), line("B", sets = 1))
        for (t in 0L until 5L) e = e.advance(1000 + t)
        assertEquals(LiftStage.Working(slot(0, 2)), e.stage)
        assertEquals(60, e.advance(1100).restRemaining(1100))
    }

    // MARK: A plan for each set

    @Test fun eachSetShowsItsOwnPlanAndRestsItsOwnRest() {
        var e = engine(line("A", sets = 3, plan = listOf(
            LiftSetTarget(40.0, 8, 300), LiftSetTarget(45.0, 8, 180), LiftSetTarget(45.0, 6),
        )))
        fun shown(set: Int) = e.values(slot(0, set), mapOf(1 to LiftSetCarry(99.0, 99)))
        assertEquals(listOf(LiftSetCarry(40.0, 8), LiftSetCarry(45.0, 8), LiftSetCarry(45.0, 6)), (1..3).map(::shown))
        e = e.advance(1000).advance(1010)
        assertEquals(300, e.restRemaining(1010))
        e = e.updateSet(slot(0, 1), 50.0, 8, null, false)
        assertEquals(45.0, shown(2).weightKg)
        e = e.advance(1100).advance(1110).updateSet(slot(0, 2), 47.5, null, null, false)
        assertEquals(LiftSetCarry(47.5, 6), shown(3))
        assertEquals("a set with no rest of its own takes the line's", 60, e.advance(1200).advance(1210).restRemaining(1210))
    }

    @Test fun anAddedSetIsPlannedLikeTheOneBeforeItAndRemovingItTakesItsPlan() {
        val e = engine(line("A", sets = 1, plan = listOf(LiftSetTarget(40.0, 8, 90, isWarmup = true)))).addSet(0)
        assertEquals(LiftSetTarget(40.0, 8, 90), e.plan[0].setPlan[1])
        assertEquals(1, e.removeSet(0).plan[0].setPlan.size)
    }

    @Test fun changingARestMovesTheOneRunning() {
        var e = engine(line("A")).advance(1000).advance(1010).setRest(200, slot(0, 1))
        assertEquals(190, e.restRemaining(1020))
        assertEquals(60, e.plan[0].plannedRest(2))
        e = e.setRestTimer(false, 0)
        assertEquals(0, e.restRemaining(1020))
        assertEquals(0, e.plan[0].plannedRest(1))
        assertEquals(50, e.undo().undo().restRemaining(1020))
    }

    // MARK: Pausing

    @Test fun aPauseStopsEveryClockAndCountsInNone() {
        var e = engine(line("A")).advance(1010).advance(1040).pause(1050)
        assertEquals(50, e.elapsed(1300))
        assertEquals(50, e.restRemaining(1300))
        assertEquals(10, e.stageElapsed(1300))
        assertEquals("a paused session takes no step", slot(0, 1), e.advance(1300).start(slot(0, 2), 1300).currentSlot)
        e = e.resume(1350)
        assertEquals(50, e.restRemaining(1350))
        assertEquals(60, e.elapsed(1360))
        e = e.advance(1370)
        assertEquals(30, e.recordedSet(slot(0, 1))?.restSec)
        assertEquals("an undone step does not bring the pause back into the rest", 30, e.undo().restRemaining(1370))
    }

    @Test fun finishingWhilePausedClosesTheRestWithoutThePause() {
        val e = engine(line("A")).advance(1000).advance(1010).pause(1030).finish(2000)
        assertEquals(20, e.recordedSet(slot(0, 1))?.restSec)
        assertFalse(e.isPaused)
        assertEquals(30, e.elapsed(2000))
    }

    // MARK: Order

    @Test fun movingALineTakesItsSetsAndTheStageWithIt() {
        val moved = engine(line("A"), line("B"), line("C")).start(slot(1, 1), 1000).advance(1010).moveExercise(1, 0)!!
        assertEquals(mapOf(1 to 0, 0 to 1, 2 to 2), moved.moved)
        val e = moved.engine
        assertEquals(listOf("B", "A", "C"), e.plan.map { it.exercise })
        assertEquals(listOf(slot(0, 1)), e.sets.map { it.slot })
        assertEquals(slot(0, 1), e.currentSlot)
        assertFalse(e.canUndo)
        assertNull(e.moveExercise(1, 1))
    }

    @Test fun onlyAnUntouchedLineCanBeTakenOut() {
        val e = engine(line("A"), line("B")).advance(1000)
        assertNull(e.removeExercise(0))
        val left = e.removeExercise(1)!!
        assertEquals(mapOf(0 to 0), left.moved)
        assertNull("the only line stays", left.engine.removeExercise(0))
    }

    @Test fun linksWhenLinesMove() {
        val links = listOf(true, true, false, false)
        assertEquals(0..2, LiftPlanOrder.group(1, links))
        assertEquals(3..3, LiftPlanOrder.group(3, links))
        assertEquals(listOf(true, false, false, false), LiftPlanOrder.links(links, 1, 3))
        assertEquals(listOf(true, true, true, false), LiftPlanOrder.links(links, 3, 1))
        assertEquals(listOf(true, false, false, false), LiftPlanOrder.links(links, 2, 3))
        assertEquals(listOf(true, false, false), LiftPlanOrder.linksRemoving(links, 0))
    }

    // MARK: What a template keeps

    private fun row(id: String, ord: Int, plan: List<LiftSetTarget> = emptyList()) = LiftProgramItemRow(
        id = id, deviceId = "d", programId = "p", ord = ord, exercise = id, targetSets = 2, targetRepsLow = 8,
        targetWeightKg = 40.0, restSec = 60, setPlan = LiftSetPlan.encode(plan),
    )

    @Test fun aLinePlannedSetBySetTakesEachDoneSet() {
        val items = listOf(row("A", 0, listOf(LiftSetTarget(40.0, 8), LiftSetTarget(45.0, 8))))
        val done = LiftSessionController.FinishedSet(slot(0, 2), 50.0, 6, startTs = 1, endTs = 2)
        val out = LiftSessionController.programAfterSession(listOf(done), listOf(line("A")), items, false, "p", "d")
        assertEquals(listOf(LiftSetTarget(40.0, 8), LiftSetTarget(50.0, 6)), LiftSetPlan.decode(out[0].setPlan))
        assertEquals(50.0, out[0].targetWeightKg)
    }

    @Test fun updatingATemplateKeepsOrderSupersetsAndEachSet() {
        val targets = listOf(
            listOf(LiftSetTarget(20.0, 10, 30, isWarmup = true), LiftSetTarget(60.0, 5, 180)),
            listOf(LiftSetTarget(40.0, 8, 60)),
        )
        val out = LiftSessionController.programAfterSession(
            emptyList(), listOf(line("B", linked = true), line("A", sets = 1)),
            listOf(row("A", 0), row("X", 1), row("B", 2)), true, "p", "d", targets,
        )
        assertEquals(listOf("B", "A", "X"), out.map { it.id })
        assertEquals(listOf(0, 1, 2), out.map { it.ord })
        assertEquals(listOf(true, false, false), out.map { it.linkedToNext })
        assertEquals(targets[0], out[0].targets)
        assertEquals("the line keeps the heaviest working set", 60.0, out[0].targetWeightKg)
        assertEquals(1, out[1].targetSets)
    }

    @Test fun anExerciseAddedInTheSessionReachesTheTemplateOnlyWhenKept() {
        val plan = listOf(line("A"), LiftPlanItem("New", programItemId = "n", addedInSession = true, targetWeightKg = 0.0, targetRepsLow = 0))
        val done = LiftSessionController.FinishedSet(slot(1, 1), 30.0, 12, startTs = 1, endTs = 2)
        fun after(keep: Boolean) = LiftSessionController.programAfterSession(listOf(done), plan, listOf(row("A", 4)), keep, "p", "d")
        assertEquals(listOf("A"), after(false).map { it.id })
        val added = after(true)[1]
        assertEquals(listOf<Any?>("n", 5, 30.0, 12, null), listOf(added.id, added.ord, added.targetWeightKg, added.targetRepsLow, added.restSec))
    }

    // MARK: The same session on both platforms

    /**
     * Two thousand steps drawn from one generator, and one number for everything they left behind. Swift
     * `testTheSameStepsLeaveTheSameSessionOnBothPlatforms` takes the same steps and expects the same number.
     */
    @Test fun theSameStepsLeaveTheSameSessionOnBothPlatforms() {
        var seed = 20270102L
        fun draw(n: Int): Int { seed = (seed * 1103515245 + 12345) and 0x7fffffff; return ((seed shr 8) % n).toInt() }
        var hash = 2166136261L
        fun mix(text: String) { for (c in text) hash = ((hash xor c.code.toLong()) * 16777619) and 0xffffffffL }
        fun fresh() = engine(
            line("A", sets = 3, linked = true, plan = listOf(LiftSetTarget(40.0, 8, 300), LiftSetTarget(45.0, 8, 180), LiftSetTarget(45.0, 6))),
            line("B", linked = true), line("C", sets = 1, rest = 0),
            line("D", plan = listOf(LiftSetTarget(20.0, 10, 30, isWarmup = true))),
        )
        var e = fresh()
        var now = 1000L
        repeat(2000) {
            now += draw(40)
            val x = draw(e.plan.size)
            val s = slot(x, 1 + draw(e.plan[x].targetSets))
            e = when (draw(16)) {
                0, 1, 2, 3, 4, 5 -> e.advance(now)
                6 -> e.start(s, now)
                7 -> e.updateSet(s, 20.0 + draw(80), if (draw(3) == 0) null else draw(12), null, false)
                8 -> e.addSet(x)
                9 -> e.removeSet(x)
                10 -> e.setRest(draw(300), s)
                11 -> e.setLinkedToNext(draw(2) == 0, x)
                12 -> e.moveExercise(x, draw(e.plan.size))?.engine ?: e
                13 -> if (e.isPaused) e.resume(now) else e.pause(now)
                14 -> e.undo()
                else -> when (draw(12)) { 0 -> e.removeExercise(x)?.engine ?: e; 1 -> fresh().also { now = 1000 }; else -> e }
            }
            val at = e.currentSlot
            val next = e.upcomingSlot
            mix("${at?.exerciseIndex ?: -1}.${at?.setIndex ?: -1}>${next?.exerciseIndex ?: -1}.${next?.setIndex ?: -1}")
            mix("|${e.elapsed(now)},${e.stageElapsed(now)},${e.restRemaining(now) ?: -1}|")
            for (set in e.sets) mix("${set.exerciseIndex}.${set.setIndex}:${set.endTs - set.startTs}:${set.restSec ?: -1};")
            for (slot in e.allSlots) { val v = e.values(slot, emptyMap()); mix("${v.weightKg?.toInt() ?: -1}x${v.reps ?: -1},") }
            mix(e.plan.joinToString("") { it.exercise + it.targetSets + (if (it.linkedToNext) "+" else "-") + LiftSetPlan.encode(it.setPlan).orEmpty() })
        }
        assertEquals(DIGEST, hash)
    }

    private companion object { const val DIGEST = 3172097574L }

    @Test fun aFinishedOrEmptySheetHasNoNextSet() {
        val e = engine(line("A", sets = 1)).advance(1000).advance(1010)
        assertTrue(e.allCompleted)
        assertNull(e.upcomingSlot)
        val stayed = e.advance(1100)
        assertEquals(LiftStage.Resting(slot(0, 1), 1100), stayed.stage)
        assertEquals(stayed.finish(1200), stayed.finish(1200).advance(1300))
    }
}
