package com.noop.lift

import com.noop.data.LiftProgramItemRow
import com.noop.data.LiftSetTarget
import com.noop.data.targets
import org.junit.Assert.assertEquals
import org.junit.Test

/** Swift twin: `LiftTemplateDraftTests`. */
class LiftTemplateDraftTest {
    private val stored = listOf(
        LiftProgramItemRow(id = "a", deviceId = "d", programId = "p", ord = 0, exercise = "A", targetSets = 2, targetRepsLow = 8, targetRepsHigh = 12, targetRpe = 8.0, restSec = 90, note = "slow", linkedToNext = true),
        LiftProgramItemRow(id = "b", deviceId = "d", programId = "p", ord = 1, exercise = "B", targetSets = 1, restSec = 0),
        LiftProgramItemRow(id = "c", deviceId = "d", programId = "p", ord = 2, exercise = "C", targetSets = 1, linkedToNext = true),
    )
    private val lines = LiftTemplateDraft.lines(stored)

    @Test fun openingAndSavingKeepsWhatTheEditorDoesNotShow() {
        assertEquals(listOf(true, false, false), lines.map { it.linkedToNext })
        assertEquals(listOf(true, false, true), lines.map { it.restTimer })
        val rows = LiftTemplateDraft.items(lines, stored, "p", "d")
        assertEquals("slow", rows[0].note)
        assertEquals(8.0, rows[0].targetRpe!!, 0.0)
        assertEquals(lines, LiftTemplateDraft.lines(rows))
        assertEquals(listOf(0, 1, 2), rows.map { it.ord })
    }

    @Test fun setsAreAddedLikeTheLastAndOneAlwaysStays() {
        val line = LiftDraftLine("x", "X", listOf(LiftSetTarget(20.0, 10, 60, isWarmup = true)))
        assertEquals(line, line.removingSet(0))
        assertEquals(LiftSetTarget(20.0, 10, 60), line.addingSet().sets[1])
        assertEquals(line.sets, line.addingSet().removingSet(1).sets)
        var full = line
        repeat(99) { full = full.addingSet() }
        assertEquals(LiftSessionEngine.MAX_SETS_PER_EXERCISE, full.sets.size)
        assertEquals(LiftPlanItem.DEFAULT_REST_SEC, LiftDraftLine("y", "Y").rest(0))
    }

    @Test fun theTimerDecidesWhetherRestsAreStored() {
        val line = LiftDraftLine("x", "X", listOf(LiftSetTarget(20.0, 10, 60)))
        assertEquals(60, LiftTemplateDraft.items(listOf(line), emptyList(), "p", "d")[0].targets[0].restSec)
        val off = LiftTemplateDraft.items(listOf(line.copy(restTimer = false)), emptyList(), "p", "d")[0]
        assertEquals(0, off.restSec)
        val reopened = LiftTemplateDraft.lines(listOf(off))[0]
        assertEquals(false, reopened.restTimer)
        assertEquals("back on starts from the usual rest", LiftPlanItem.DEFAULT_REST_SEC, reopened.copy(restTimer = true).rest(0))
    }

    @Test fun movingAndRemovingCarryTheLinks() {
        assertEquals(listOf("C", "A", "B"), LiftTemplateDraft.moving(lines, 2, 0).map { it.exercise })
        assertEquals(listOf("B", "C"), LiftTemplateDraft.removing(lines, 0).map { it.exercise })
        assertEquals(false, LiftTemplateDraft.removing(lines, 1).any { it.linkedToNext && it.exercise == "C" })
        assertEquals(lines, LiftTemplateDraft.moving(lines, 0, 9))
    }
}
