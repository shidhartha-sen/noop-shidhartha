package com.noop.lift

import androidx.room.Room
import com.noop.data.LiftMuscle
import com.noop.data.LiftSetTarget
import com.noop.data.WhoopDatabase
import com.noop.data.WhoopRepository
import com.noop.data.WorkoutRow
import com.noop.data.targets
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** A template from the editor through a session to what is filed, with the real database. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = android.app.Application::class)
class LiftLogModelTest {
    private val db = Room.inMemoryDatabaseBuilder(RuntimeEnvironment.getApplication(), WhoopDatabase::class.java)
        .allowMainThreadQueries().build()
    private var clock = 1_000L
    private val workouts = mutableListOf<WorkoutRow>()
    private val model = LiftLogModel(
        WhoopRepository(db), CoroutineScope(Dispatchers.Unconfined), { "d" }, {}, {}, {},
        saveWorkout = { workouts += it }, deleteWorkout = { workouts -= it }, now = { clock },
    )

    @After fun close() = db.close()

    private val lines = listOf(
        LiftDraftLine("a", "Leg Press", listOf(LiftSetTarget(40.0, 8, 300), LiftSetTarget(45.0, 8, 180)), linkedToNext = false),
        LiftDraftLine("b", "Plank", restTimer = false),
    )

    private suspend fun started(): LiftTemplate {
        val template = model.template(model.save(null, "Legs", lines))!!
        model.remember(LiftKnownExercise("Leg Press", LiftMuscle.quads, listOf(LiftMuscle.glutes)))
        model.start(template)
        return template
    }

    @Test fun aForgottenExerciseIsNoLongerOffered() = runBlocking {
        model.remember(LiftKnownExercise("Leg Press", LiftMuscle.quads, emptyList()))
        model.remember(LiftKnownExercise("Hip Thrust", LiftMuscle.glutes, emptyList()))
        model.forget(LiftKnownExercise("Leg Press", null, emptyList()))
        assertEquals(listOf("Hip Thrust"), model.knownExercises().map { it.name })
    }

    @Test fun whatTheEditorSavesIsWhatItOpensWith() = runBlocking {
        val template = model.template(model.save(null, "Legs", lines))!!
        assertEquals(3, template.setCount)
        val opened = LiftTemplateDraft.lines(template.items)
        assertEquals(lines[0], opened[0])
        assertEquals("no rest timer stores no rest", listOf(LiftSetTarget(reps = 8)), opened[1].sets)
        assertFalse(opened[1].restTimer)
        model.duplicate(template, "Copy")
        assertEquals(setOf("Legs", "Copy"), model.templates().map { it.program.name }.toSet())
        model.delete(template)
        assertEquals(listOf("Copy"), model.templates().map { it.program.name })
        assertEquals(2, model.templates().single().items.size)
    }

    @Test fun aFinishedSessionIsFiledWithItsWorkoutAndCanBeDeleted() = runBlocking {
        started()
        val session = model.session
        assertTrue(session.isPresented)
        session.advance(); clock += 30; session.advance()
        clock += 10; session.togglePause(); clock += 500
        val summary = model.finish(5.0, completingUnfinished = false)!!
        assertNull(session.engine)
        assertEquals("the pause is not part of the workout", 40, summary.seconds)
        assertEquals(1_040L, summary.session.endTs)
        assertEquals(listOf("Leg Press"), summary.exercises.map { it.first })
        assertEquals(30, summary.activeSeconds)
        assertEquals(8, summary.totalReps)
        assertEquals(320.0, summary.totalKg, 0.0)
        assertEquals("quads", summary.sets.first().primaryMuscle)
        assertEquals(40.0, workouts.single().durationS!!, 0.0)
        assertNull("strain only ever comes from heart rate", workouts.single().strain)
        assertEquals(1_000L, model.lastTime("Leg Press")?.startTs)
        assertNull(model.lastTime("Plank"))
        assertEquals(1, model.history("Leg Press").size)
        model.delete(summary)
        assertEquals(emptyList<WorkoutRow>(), workouts)
        assertNull(model.lastTime("Leg Press"))
    }

    @Test fun nothingIsFiledWhenNoSetWasDone() = runBlocking {
        started()
        assertNull(model.finish(5.0, completingUnfinished = false))
        assertEquals(emptyList<WorkoutRow>(), workouts)
        assertFalse(model.session.isActive)
    }

    @Test fun theTemplateKeepsItsShapeUntilItIsUpdated() = runBlocking {
        val template = started()
        val session = model.session
        session.updateSet(LiftSlot(0, 1), 50.0, 6, null, false)
        session.addExercise("Squat", LiftMuscle.quads, emptyList())
        session.moveExercise(2, 0)
        session.start(LiftSlot(0, 1)); clock += 20; session.advance()
        session.start(LiftSlot(1, 1)); clock += 20; session.advance()
        val summary = model.finish(null, completingUnfinished = false)!!
        val kept = model.template(template.program.id)!!
        assertEquals(listOf("Leg Press", "Plank"), kept.items.map { it.exercise })
        assertEquals("done numbers are always learned", 50.0, kept.items[0].targets[0].weightKg!!, 0.0)
        assertTrue(model.canUpdateTemplate(summary))
        model.updateTemplate(summary)
        assertEquals(listOf("Squat", "Leg Press", "Plank"), model.template(template.program.id)!!.items.map { it.exercise })
        assertFalse(model.canUpdateTemplate(summary))
    }

    @Test fun aSecondStartShowsTheSessionAlreadyRunning() = runBlocking {
        val template = started()
        val first = model.session.engine
        model.session.isPresented = false
        model.start(template)
        assertEquals(first, model.session.engine)
        assertTrue(model.session.isPresented)
        assertNotNull(first)
    }
}
