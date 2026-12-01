import Foundation
import GRDB

// MARK: - v39 store: persisted Coach conversation (PRD-K2)
//
// CoachMessageStore.swift — GRDB CRUD over the `coachMessage` table (migration v39), so the AI
// Coach's chat survives relaunch. Mirrors the established `LabMarkerStore` idiom: a plain Codable
// row struct, raw `Row` fetch + manual decode, all GRDB work via the actor's `syncWrite`/`syncRead`.
//
// Stores only the coach's text replies + the user's questions — no raw biometric readings were ever
// in the chat (only the derived summary text sent with the request), so this carries the same
// no-raw-egress posture as the network call itself. NOT part of the `.noopbak` backup whitelist.

/// One persisted turn in the Coach conversation.
public struct CoachMessageRow: Equatable, Codable, Sendable {
    public var id: String
    public var role: String          // "user" | "assistant"
    public var text: String
    public var provider: String
    public var createdAt: Int        // epoch seconds
    public var orderIndex: Int       // monotonic replay order (two streamed turns can share createdAt)
    /// The conversation this turn belongs to (v49). Nil only for a row written before v49 that the
    /// migration has not yet folded into 'legacy'.
    public var conversationId: String?

    public init(id: String, role: String, text: String, provider: String, createdAt: Int, orderIndex: Int,
                conversationId: String? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.provider = provider
        self.createdAt = createdAt
        self.orderIndex = orderIndex
        self.conversationId = conversationId
    }

    static func decode(_ row: Row) -> CoachMessageRow {
        CoachMessageRow(
            id: row["id"], role: row["role"], text: row["text"], provider: row["provider"],
            createdAt: row["createdAt"], orderIndex: row["orderIndex"], conversationId: row["conversationId"]
        )
    }
}

/// One past Coach chat, for the chat list: its id, its title (the opening question), when it was last
/// written, and how many turns it holds.
public struct CoachConversationSummary: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var updatedAt: Int        // epoch seconds
    public var messageCount: Int

    public init(id: String, title: String, updatedAt: Int, messageCount: Int) {
        self.id = id
        self.title = title
        self.updatedAt = updatedAt
        self.messageCount = messageCount
    }
}

extension WhoopStore {

    /// Every stored chat, most recently written first. The title is the conversation's first question
    /// (empty when it has none, e.g. a chat that holds only a brief). Kotlin twin: `WhoopDao.coachConversations`.
    public func coachConversations() async throws -> [CoachConversationSummary] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT m.conversationId AS id,
                       MAX(m.createdAt) AS updatedAt,
                       COUNT(*) AS messageCount,
                       COALESCE((SELECT f.text FROM coachMessage f
                                 WHERE f.conversationId = m.conversationId AND f.role = 'user'
                                 ORDER BY f.orderIndex ASC LIMIT 1), '') AS title
                FROM coachMessage m
                WHERE m.conversationId IS NOT NULL
                GROUP BY m.conversationId
                ORDER BY updatedAt DESC, m.conversationId ASC
                """).map {
                CoachConversationSummary(id: $0["id"], title: $0["title"], updatedAt: $0["updatedAt"],
                                         messageCount: $0["messageCount"])
            }
        }
    }

    /// One stored chat, oldest turn first (by `orderIndex`).
    public func coachMessages(conversationId: String) async throws -> [CoachMessageRow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: "SELECT * FROM coachMessage WHERE conversationId = ? ORDER BY orderIndex ASC",
                             arguments: [conversationId])
                .map(CoachMessageRow.decode)
        }
    }

    /// Replace the stored copy of the chat `rows` belong to (their shared `conversationId`) in one
    /// transaction, leaving every other chat alone. A full replace of that chat is simpler and safer than
    /// incremental bookkeeping across the engine's several streaming-finalization call sites, and each
    /// chat is capped at the caller's `maxStoredMessages`, so it is always cheap. Called once per
    /// completed send/brief, never per streamed chunk. Empty `rows` (or rows with no chat id) is a no-op:
    /// emptying a chat is `deleteCoachConversation`.
    public func replaceCoachMessages(_ rows: [CoachMessageRow]) async throws {
        guard let conversationId = rows.first?.conversationId else { return }
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM coachMessage WHERE conversationId = ?", arguments: [conversationId])
            for row in rows {
                try db.execute(sql: """
                    INSERT INTO coachMessage (id, role, text, provider, createdAt, orderIndex, conversationId)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [row.id, row.role, row.text, row.provider, row.createdAt, row.orderIndex,
                                     conversationId])
            }
        }
    }

    /// Delete one stored chat.
    public func deleteCoachConversation(_ conversationId: String) async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM coachMessage WHERE conversationId = ?", arguments: [conversationId])
        }
    }

    /// Keep only the `keep` most recently written chats, so history stays bounded on a device that is
    /// never cleared. Kotlin twin: `WhoopDao.pruneCoachConversations`.
    public func pruneCoachConversations(keep: Int) async throws {
        try syncWrite { db in
            try db.execute(sql: """
                DELETE FROM coachMessage WHERE conversationId NOT IN (
                    SELECT conversationId FROM coachMessage WHERE conversationId IS NOT NULL
                    GROUP BY conversationId ORDER BY MAX(createdAt) DESC, conversationId ASC LIMIT ?)
                """, arguments: [keep])
        }
    }

    /// Wipe every stored chat.
    public func clearCoachMessages() async throws {
        try syncWrite { db in
            try db.execute(sql: "DELETE FROM coachMessage")
        }
    }
}
