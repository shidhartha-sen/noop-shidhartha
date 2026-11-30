package com.noop.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Guards the v42 -> v43 Room migration that gives every stored Coach turn a conversation id (chat
 * history), the Android twin of the Swift WhoopStore `v49-coach-conversations` GRDB migration, which
 * runs the same two statements. Room's own shape check for the result is `WhoopDatabaseUpgradeTest`
 * (it opens the committed v42 schema through the chain and byte-matches the v43 export), and the
 * column itself is pinned against GRDB by `SchemaOracleTest`.
 *
 * Swift twin: `CoachConversationStoreTests`, which exercises the conversation-scoped queries against a
 * real database.
 */
class CoachConversationMigrationTest {

    @Test
    fun migration_addsTheColumnAndFoldsExistingRowsIntoOneChat() {
        assertEquals(
            listOf(
                "ALTER TABLE coachMessage ADD COLUMN conversationId TEXT",
                "UPDATE coachMessage SET conversationId = 'legacy' WHERE conversationId IS NULL",
            ),
            WhoopDatabase.COACH_CONVERSATIONS_MIGRATION_SQL,
        )
    }

    @Test
    fun migration_neverDeletesAStoredTurn() {
        for (s in WhoopDatabase.COACH_CONVERSATIONS_MIGRATION_SQL) {
            val up = s.uppercase()
            for (banned in listOf("DROP ", "DELETE ")) {
                assertTrue("chat-history migration must not contain '$banned': $s", !up.contains(banned))
            }
        }
    }

    @Test
    fun migration_versionPair_is42to43() {
        assertEquals(42, WhoopDatabase.MIGRATION_42_43.startVersion)
        assertEquals(43, WhoopDatabase.MIGRATION_42_43.endVersion)
    }
}
