package com.noop.data

import androidx.room.Room
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** Templates, sessions and remembered exercises through the real database. Swift twin: `LiftLogStoreTests`. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = android.app.Application::class)
class LiftStoreTest {
    private val db = Room.inMemoryDatabaseBuilder(RuntimeEnvironment.getApplication(), WhoopDatabase::class.java)
        .allowMainThreadQueries().build()
    private val repo = WhoopRepository(db)

    @After fun close() = db.close()

    private fun item(id: String, ord: Int, program: String = "p") = LiftProgramItemRow(
        id = id, deviceId = "d", programId = program, ord = ord, exercise = id, targetSets = 1,
        setPlan = LiftSetPlan.encode(listOf(LiftSetTarget(40.0, 8, 300))), linkedToNext = ord == 0,
    )

    private fun set(id: String, session: String, ord: Int, reps: Int?) =
        LiftSetEntity(id = id, deviceId = "d", sessionId = session, ord = ord, exercise = "Squat", setIndex = ord + 1, reps = reps)

    @Test fun aTemplateIsSavedReplacedAndDeletedWithItsLines() = runBlocking {
        val program = LiftProgramRow(id = "p", deviceId = "d", name = "Push", createdAt = 1, updatedAt = 1)
        repo.saveLiftProgram(program, listOf(item("a", 0), item("b", 1)))
        repo.saveLiftProgram(program.copy(id = "q", updatedAt = 2), listOf(item("c", 0, "q")))
        repo.saveLiftProgram(program.copy(name = "Push day", updatedAt = 3), listOf(item("b", 0)))
        val log = repo.strengthLog(0, 9)
        assertEquals(listOf("Push day", "Push"), log.programs.map { it.name })
        assertEquals(listOf(item("b", 0), item("c", 0, "q")), log.items)
        repo.deleteLiftProgram("p")
        assertEquals(listOf("c"), repo.strengthLog(0, 9).items.map { it.id })
    }

    @Test fun lastTimeIsTheLatestSessionThatExerciseWasDoneIn() = runBlocking {
        fun session(id: String, at: Long) = LiftSessionRow(id = id, deviceId = "d", startTs = at, endTs = at + 1, sport = "s")
        repo.saveLiftSession(session("one", 100), listOf(set("1", "one", 1, 8), set("2", "one", 0, null), set("3", "one", 2, 0)))
        repo.saveLiftSession(session("two", 200), listOf(set("4", "two", 0, 0)))
        assertEquals("a session where every set was skipped is not the last time", listOf("2", "1"), repo.lastLiftSets("Squat").map { it.id })
        assertEquals(emptyList<LiftSetEntity>(), repo.lastLiftSets("Squat", before = 100))
        repo.deleteLiftSession("one")
        assertEquals(listOf("4"), repo.strengthLog(0, 999).sets.map { it.id })
    }

    @Test fun aRememberedExerciseKeepsItsMusclesAndTheListHasABound() = runBlocking {
        fun row(name: String, id: String = name, primary: String? = null, used: Long = 1) =
            LiftExerciseRow(id = id, deviceId = "d", name = name, primaryMuscle = primary, createdAt = 1, lastUsedTs = used)
        assertTrue(repo.rememberLiftExercise(row("Squat", primary = "quads", used = 5)))
        assertTrue(repo.rememberLiftExercise(row("Squat", id = "other", used = 3)))
        assertEquals(listOf(row("Squat", primary = "quads", used = 5)), repo.liftExercises())
        for (i in 1 until WhoopRepository.MAX_REMEMBERED_EXERCISES) repo.rememberLiftExercise(row("e$i"))
        assertFalse(repo.rememberLiftExercise(row("one more")))
        assertTrue("a known one still saves", repo.rememberLiftExercise(row("Squat", primary = "glutes")))
    }
}
