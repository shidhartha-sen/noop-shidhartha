package com.noop.lift

import com.noop.data.LiftSetTarget
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The running session as the screens and the strap drive it. Cases from Swift's `LiftSession…Tests`. */
@OptIn(ExperimentalCoroutinesApi::class)
class LiftSessionControllerTest {
    private val buzzes = ArrayList<Int>()
    private val logged = ArrayList<String>()
    private var saved: String? = null

    private fun TestScope.controller() = LiftSessionController(
        backgroundScope, buzz = { buzzes += it }, store = { saved = it }, log = { logged += it },
        now = { START + currentTime / 1000 },
    )

    private fun TestScope.started(vararg plan: LiftPlanItem) = controller().apply { start(plan.toList(), "p", "P") }

    private fun slot(e: Int, s: Int) = LiftSlot(e, s)
    private val bench = LiftPlanItem("Bench", targetSets = 3, restSec = 60, targetRepsLow = 8, targetWeightKg = 40.0)

    @Test fun aStrapTapIsConfirmedAndAKnockIsNot() = runTest {
        val c = started(bench)
        assertTrue(c.advance(fromStrap = true))
        advanceTimeBy(3_000)
        assertTrue("held back, but still the session's tap", c.advance(fromStrap = true))
        assertEquals(LiftStage.Working(slot(0, 1)), c.engine?.stage)
        assertEquals(listOf(1), buzzes)
        advanceTimeBy(3_000)
        c.advance(fromStrap = true)
        assertEquals(slot(0, 1), c.engine?.sets?.single()?.slot)
        c.discard()
        assertFalse("with no session the tap is free for the user's own action", c.advance(fromStrap = true))
        assertNull(saved)
    }

    @Test fun aRestWarnsOnceFiveSecondsBeforeItsEnd() = runTest {
        val c = started(bench)
        c.advance(); c.advance()
        advanceTimeBy(54_500)
        assertEquals(emptyList<Int>(), buzzes)
        advanceTimeBy(1_000)
        assertEquals(listOf(3), buzzes)
        c.setWarmup(slot(0, 3), true)
        advanceTimeBy(60_000)
        assertEquals("a change during the rest does not warn again", listOf(3), buzzes)
    }

    @Test fun aPausedRestDoesNotWarnUntilItGoesOn() = runTest {
        val c = started(bench)
        c.advance(); c.advance()
        advanceTimeBy(30_000)
        c.togglePause()
        advanceTimeBy(600_000)
        assertEquals(emptyList<Int>(), buzzes)
        c.advance(fromStrap = true)
        assertEquals(1, c.engine?.sets?.size)
        assertEquals(1, logged.size)
        c.togglePause()
        advanceTimeBy(24_500)
        assertEquals(emptyList<Int>(), buzzes)
        advanceTimeBy(1_000)
        assertEquals(listOf(3), buzzes)
    }

    @Test fun numbersTypedInAdvanceAreWhatTheSetRecords() = runTest {
        val c = started(bench)
        c.updateSet(slot(0, 1), 42.5, null, null, false)
        c.setWarmup(slot(0, 2), true)
        assertEquals(LiftSetCarry(42.5, 8), c.shown(slot(0, 1)))
        c.advance(); c.advance()
        assertEquals(42.5, c.engine?.recordedSet(slot(0, 1))?.weightKg)
        assertNull("reps stay grey", c.engine?.recordedSet(slot(0, 1))?.reps)
        assertTrue(c.pendingValues.isEmpty())
        assertEquals("the next set follows the corrected one", LiftSetCarry(42.5, 8), c.shown(slot(0, 2)))
        c.advance(); c.advance()
        assertEquals(true, c.engine?.recordedSet(slot(0, 2))?.isWarmup)
    }

    @Test fun lastSessionFillsALineWithoutItsOwnPlan() = runTest {
        val c = started(bench)
        c.learnLastSession(mapOf("Bench" to mapOf(1 to LiftSetCarry(50.0, 6))))
        assertEquals(LiftSetCarry(50.0, 6), c.shown(slot(0, 1)))
        assertEquals(LiftSetCarry(40.0, 8), c.shown(slot(0, 2)))
    }

    @Test fun finishingSavesDoneSetsAndZeroesOrCompletesTheRest() = runTest {
        val c = started(bench.copy(targetRpe = 9.0, targetSets = 2))
        c.advance(); advanceTimeBy(30_000); c.advance()
        c.updateSet(slot(0, 2), 45.0, null, null, false)
        c.finish()
        val done = LiftSessionController.FinishedSet(slot(0, 1), 40.0, 8, 9.0, false, START, START + 30, 0)
        assertEquals(listOf(done, LiftSessionController.FinishedSet(slot(0, 2), 0.0, 0)), c.setsToSave(false))
        assertEquals(listOf(done, LiftSessionController.FinishedSet(slot(0, 2), 45.0, 8, 9.0)), c.setsToSave(true))
        assertFalse(LiftSessionController.anyPerformed(c.setsToSave(false).drop(1)))
    }

    @Test fun plannedWarmupsAreMarkedFromTheStartAndFollowAMove() = runTest {
        val c = started(bench, LiftPlanItem("B", setPlan = listOf(LiftSetTarget(isWarmup = true))))
        c.updateSet(slot(0, 2), 70.0, null, null, false)
        assertTrue(c.isWarmup(slot(1, 1)))
        c.moveExercise(1, 0)
        assertTrue(c.isWarmup(slot(0, 1)))
        assertEquals(70.0, c.enteredValues(slot(1, 2)).weightKg)
        c.removeExercise(1)
        assertTrue(c.pendingValues.isEmpty())
    }

    @Test fun setTargetsAreWhatTheSheetShows() = runTest {
        val c = started(bench.copy(targetSets = 2))
        c.advance(); c.advance()
        c.updateSet(slot(0, 1), 42.5, null, null, false)
        c.setRest(90, slot(0, 2))
        assertEquals(listOf(listOf(LiftSetTarget(42.5, 8, 60), LiftSetTarget(42.5, 8, 90))), c.setTargets)
    }

    @Test fun aSessionComesBackAfterARestart() = runTest {
        val c = started(bench.copy(linkedToNext = true, setPlan = listOf(LiftSetTarget(40.0, 8, 300, true))), LiftPlanItem("B"))
        c.advance(); c.advance()
        c.updateSet(slot(0, 3), 47.5, 5, 8.5, false)
        advanceTimeBy(10_000)
        c.togglePause()
        val back = controller().apply { resumeSaved(saved) }
        assertEquals(c.engine?.copy(history = emptyList()), back.engine)
        assertEquals(c.pendingValues, back.pendingValues)
        assertEquals(c.pendingWarmups, back.pendingWarmups)
        assertEquals("P", back.programName)
        assertFalse("it comes back as the bar, not as the sheet", back.isPresented)
        for (bad in listOf(null, "", "{}", "nonsense", saved!!.replace("\"startSec\":$START", "\"startSec\":5"))) {
            assertNull(LiftSessionPersistence.decode(bad, START))
        }
    }

    @Test fun formats() {
        assertEquals(listOf("05:00", "00:45"), listOf(300, 45).map(LiftFormat::rest))
        assertEquals(listOf("00:04", "59:59", "1:02:09"), listOf(4, 3599, 3729).map(LiftFormat::clock))
        assertEquals(listOf(90, 90, 45, 300, null, null), listOf("1:30", "130", "45", "500", "", "1x").map(LiftFormat::restSeconds))
        assertEquals(listOf("8", "7.5", "12.25", "45.5"), listOf(8.0, 7.5, 12.25, 45.50).map(LiftFormat::trim))
        assertEquals(listOf(7.5, 7.5, null), listOf("7,5", " 7.5 ", "x").map(LiftFormat::number))
    }

    private companion object { const val START = 1_800_000_000L }
}
