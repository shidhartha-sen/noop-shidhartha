import Foundation
import StrandAnalytics

/// The coach on the wearer's ChatGPT plan: OpenAI's public Responses API, authorised with the access
/// token from Sign in with ChatGPT (`ChatGPTSession`) where the other providers take a pasted key. The
/// `key` the engine passes in IS that access token.
///
/// Plan-usage rules from OpenAI's docs, all applied here: every request sets `store: false` and
/// `stream: true`; it sends no `temperature` or `max_output_tokens`; the system prompt goes in
/// `instructions` (a `system` message item is rejected); there is no `previous_response_id`, so the
/// whole windowed chat is resent as `input`; and only `response.completed` counts as success. Kotlin
/// twin: `AiCoach.callChatGptStream`.
struct ChatGPTClient: AIProviderClient {

    func send(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession
    ) async throws -> String {
        // Plan usage only streams, so the one-shot path (the brief, the history summary) collects it.
        var out = ""
        try await stream(key: key, model: model, systemPrompt: systemPrompt, messages: messages,
                         session: session) { out += $0 }
        return out
    }

    func stream(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession,
        onDelta: (String) -> Void
    ) async throws {
        guard !model.isEmpty else {
            throw AICoachError.emptyReply("Pick a ChatGPT model first. Tap Refresh to load the models your plan offers.")
        }
        let input: [[String: Any]] = messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        let body: [String: Any] = [
            "model": model,
            "instructions": systemPrompt,
            "input": input,
            "store": false,
            "stream": true,
        ]
        var req = URLRequest(url: AIProvider.chatGPT.endpoint)
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let bytes: (URLSession.AsyncBytes, URLResponse)
        do {
            bytes = try await session.bytes(for: req)
        } catch {
            throw AICoachError.network(error.localizedDescription)
        }
        let status = (bytes.1 as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            var text = ""
            for try await line in bytes.0.lines { text += line }
            throw Self.error(kind: ChatGPTPlan.classify(code: ChatGPTPlan.errorCode(text), status: status),
                             status: status, message: ChatGPTPlan.errorMessage(text))
        }

        var completed = false
        for try await line in bytes.0.lines {
            guard let payload = SseDeltas.dataPayload(fromLine: line) else { continue }
            switch ChatGPTPlan.streamEvent(payload) {
            case .delta(let text):
                onDelta(text)
            case .completed:
                completed = true
            case let .failed(code, message):
                // A usage limit can arrive here, after streaming has started.
                throw Self.error(kind: ChatGPTPlan.classify(code: code, status: 0), status: 0, message: message)
            case .incomplete(let reason):
                throw AICoachError.emptyReply("ChatGPT stopped before finishing the reply\(reason.isEmpty ? "" : " (\(reason))").")
            case .other:
                continue
            }
        }
        guard completed else { throw AICoachError.network("the reply stopped before it finished") }
    }

    func fetchModels(key: String, session: URLSession) async throws -> [String] {
        var req = URLRequest(url: AIProvider.chatGPT.modelsEndpoint)
        req.httpMethod = "GET"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw AICoachError.network(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let text = String(decoding: data, as: UTF8.self)
        guard (200...299).contains(status) else {
            throw Self.error(kind: ChatGPTPlan.classify(code: ChatGPTPlan.errorCode(text), status: status),
                             status: status, message: ChatGPTPlan.errorMessage(text))
        }
        return ChatGPTPlan.parseModels(text)
    }

    /// One mapping from the documented error kinds to what the wearer is told.
    static func error(kind: ChatGPTPlan.ErrorKind, status: Int, message: String) -> AICoachError {
        switch kind {
        case .planLimit: return .planLimit(message)
        case .temporarilyUnavailable: return .planUnavailable(message)
        case .notEligible: return .planNotEligible(message)
        case .signInAgain: return .signInRequired
        case .unsupported: return .server(status == 0 ? 400 : status, message)
        case .other: return .server(status, message)
        }
    }
}
