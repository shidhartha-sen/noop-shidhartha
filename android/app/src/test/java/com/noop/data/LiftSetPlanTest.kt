package com.noop.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The stored text a template's per-set plan is kept in. Same literals as Swift `LiftSetPlanTests`. */
class LiftSetPlanTest {
    private val sets = listOf(
        LiftSetTarget(20.0, 10, 60, isWarmup = true),
        LiftSetTarget(102.05828, 8, 300),
        LiftSetTarget(reps = 12),
        LiftSetTarget(),
    )
    private val text = "20000:10:60:1|102058:8:300:0|:12::0|:::0"

    @Test fun encodesTheSharedText() {
        assertEquals(text, LiftSetPlan.encode(sets))
        assertNull(LiftSetPlan.encode(emptyList()))
    }

    @Test fun decodesTheSharedText() {
        assertEquals(sets.map { s -> s.copy(weightKg = s.weightKg?.let { if (it > 100) 102.058 else it }) }, LiftSetPlan.decode(text))
        assertEquals(emptyList<LiftSetTarget>(), LiftSetPlan.decode(null))
        assertEquals(emptyList<LiftSetTarget>(), LiftSetPlan.decode(""))
    }

    /** A damaged entry is an empty one, and the sets after it keep their places. */
    @Test fun damagedEntriesKeepTheirPlace() {
        assertEquals(listOf(LiftSetTarget(), LiftSetTarget(reps = 5), LiftSetTarget(40.0)),
            LiftSetPlan.decode("x:-3:99999999999|:5|40000"))
    }

    @Test fun migrationAddsTheTwoColumns() {
        assertEquals(43, WhoopDatabase.MIGRATION_43_44.startVersion)
        assertEquals(44, WhoopDatabase.MIGRATION_43_44.endVersion)
        assertEquals(listOf(
            "ALTER TABLE liftProgramItem ADD COLUMN setPlan TEXT",
            "ALTER TABLE liftProgramItem ADD COLUMN linkedToNext INTEGER NOT NULL DEFAULT 0",
        ), WhoopDatabase.LIFT_SET_PLAN_MIGRATION_SQL)
    }
}
