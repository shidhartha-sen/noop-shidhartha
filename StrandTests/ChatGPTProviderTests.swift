import XCTest
import StrandAnalytics
@testable import Strand

/// The ChatGPT (plan usage) provider's app-side wiring. The protocol rules themselves are pinned in
/// `StrandAnalytics.ChatGPTPlanTests` (and their Kotlin twin); this covers what the app layer adds on
/// top: where requests go, that no API key is ever involved, and what each documented failure tells
/// the wearer. Pure, no network, no Keychain.
final class ChatGPTProviderTests: XCTestCase {

    func testEndpointsArePublicApiNotChatGPTBackend() {
        XCTAssertEqual(AIProvider.chatGPT.endpoint.absoluteString, "https://api.openai.com/v1/responses")
        XCTAssertEqual(AIProvider.chatGPT.modelsEndpoint.absoluteString, "https://api.openai.com/v1/models")
        XCTAssertFalse(AIProvider.chatGPT.endpoint.absoluteString.contains("backend-api"))
    }

    func testHasNoBuiltInModelsOrDefault() {
        // The account's own /v1/models list is the only authority; a hard-coded id would go stale.
        XCTAssertTrue(AIProvider.chatGPT.modelOptions.isEmpty)
        XCTAssertEqual(AIProvider.chatGPT.defaultModel, "")
    }

    func testErrorKindsMapToTheirOwnMessages() {
        XCTAssertEqual(ChatGPTClient.error(kind: .planLimit, status: 429, message: "").errorDescription,
                       AICoachError.planLimit("").errorDescription)
        XCTAssertEqual(ChatGPTClient.error(kind: .signInAgain, status: 401, message: "").errorDescription,
                       AICoachError.signInRequired.errorDescription)
        XCTAssertEqual(ChatGPTClient.error(kind: .notEligible, status: 403, message: "x").errorDescription,
                       AICoachError.planNotEligible("x").errorDescription)
        XCTAssertEqual(ChatGPTClient.error(kind: .temporarilyUnavailable, status: 503, message: "").errorDescription,
                       AICoachError.planUnavailable("").errorDescription)
        // A mid-stream "unsupported" has no status of its own; it still reads as the request's fault.
        XCTAssertEqual(ChatGPTClient.error(kind: .unsupported, status: 0, message: "m").errorDescription,
                       AICoachError.server(400, "m").errorDescription)
    }

    func testPlanFailuresNeverAskForAnApiKey() {
        // The key-repair panel opens on `.badKey`. No plan failure may become one: there is no key.
        for kind in [ChatGPTPlan.ErrorKind.planLimit, .temporarilyUnavailable, .notEligible, .unsupported,
                     .signInAgain, .other] {
            if case .badKey = ChatGPTClient.error(kind: kind, status: 401, message: "") {
                XCTFail("\(kind) mapped to badKey")
            }
        }
    }
}
