import XCTest
import GRDB
@testable import WhoopStore

/// Coach chat history (`v49-coach-conversations`): every stored turn names its conversation, saving one
/// chat never touches another, and the chat list is titled by each chat's first question. Kotlin twin:
/// `CoachConversationMigrationTest` (the migration SQL) over the same DAO queries.
final class CoachConversationStoreTests: XCTestCase {

    private func row(_ id: String, _ role: String, _ text: String, at createdAt: Int, _ order: Int,
                     in chat: String) -> CoachMessageRow {
        CoachMessageRow(id: id, role: role, text: text, provider: "chatGPT", createdAt: createdAt, orderIndex: order,
                        conversationId: chat)
    }

    func testV49AddsConversationIdColumn() async throws {
        let store = try await WhoopStore.inMemory()
        let cols = try await store.columnNamesForTest(table: "coachMessage")
        XCTAssertEqual(cols.last, "conversationId")
    }

    func testEmptyReplaceIsANoOp() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.replaceCoachMessages([row("a1", "user", "A", at: 100, 0, in: "A")])
        try await store.replaceCoachMessages([])
        let list = try await store.coachConversations()
        XCTAssertEqual(list.map(\.id), ["A"])
    }

    func testReplacingOneChatLeavesTheOthersAlone() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.replaceCoachMessages([row("a1", "user", "Sleep?", at: 100, 0, in: "A"),
                                              row("a2", "assistant", "7h", at: 100, 1, in: "A")])
        try await store.replaceCoachMessages([row("b1", "user", "Train?", at: 200, 0, in: "B")])
        // Re-saving A (a reply streamed in) replaces only A's rows.
        try await store.replaceCoachMessages([row("a1", "user", "Sleep?", at: 300, 0, in: "A"),
                                              row("a2", "assistant", "7h 6m", at: 300, 1, in: "A")])

        let a = try await store.coachMessages(conversationId: "A")
        XCTAssertEqual(a.map(\.text), ["Sleep?", "7h 6m"])
        XCTAssertEqual(a.map(\.conversationId), ["A", "A"])
        let b = try await store.coachMessages(conversationId: "B")
        XCTAssertEqual(b.map(\.text), ["Train?"])
    }

    func testChatListIsNewestFirstAndTitledByTheFirstQuestion() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.replaceCoachMessages([row("a0", "assistant", "Today's brief", at: 100, 0, in: "A"),
                                              row("a1", "user", "How did I sleep?", at: 100, 1, in: "A"),
                                              row("a2", "user", "And today?", at: 100, 2, in: "A")])
        try await store.replaceCoachMessages([row("b1", "assistant", "Brief only", at: 200, 0, in: "B")])

        let list = try await store.coachConversations()
        XCTAssertEqual(list.map(\.id), ["B", "A"])
        XCTAssertEqual(list.map(\.title), ["", "How did I sleep?"])
        XCTAssertEqual(list.map(\.updatedAt), [200, 100])
        XCTAssertEqual(list.map(\.messageCount), [1, 3])
    }

    func testDeleteRemovesOnlyThatChat() async throws {
        let store = try await WhoopStore.inMemory()
        try await store.replaceCoachMessages([row("a1", "user", "A", at: 100, 0, in: "A")])
        try await store.replaceCoachMessages([row("b1", "user", "B", at: 200, 0, in: "B")])
        try await store.deleteCoachConversation("A")
        let list = try await store.coachConversations()
        XCTAssertEqual(list.map(\.id), ["B"])
    }

    func testPruneKeepsTheMostRecentChats() async throws {
        let store = try await WhoopStore.inMemory()
        for (i, id) in ["A", "B", "C"].enumerated() {
            try await store.replaceCoachMessages([row("\(id)1", "user", id, at: 100 * (i + 1), 0, in: id)])
        }
        try await store.pruneCoachConversations(keep: 2)
        let list = try await store.coachConversations()
        XCTAssertEqual(list.map(\.id), ["C", "B"])
    }
}
