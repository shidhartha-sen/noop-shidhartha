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
///
/// With `tools` set, the model is offered `get_current_time` and `get_health_data` and the client runs
/// the tool loop: a round that ends in tool calls is answered on the device and the request repeated
/// with the calls and their results, so the time and the wearer's data leave the phone only when a
/// question needs them.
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

    /// Answers a tool call on the device: (name, JSON arguments) → the text sent back to the model.
    /// Nil means no tools are offered (the history summariser, the brief).
    typealias ToolHandler = (_ name: String, _ arguments: String) async -> String

    var tools: ToolHandler? = nil

    /// A file sent with the newest question: it joins that user item as an extra content part.
    var attachment: CoachAttachment? = nil

    /// The history as Responses input items, with `attachment` (if any) on the last user item.
    private func historyItems(_ messages: [(role: ChatMessage.Role, content: String)]) -> [[String: Any]] {
        var items: [[String: Any]] = messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        guard let attachment, let i = messages.lastIndex(where: { $0.role == .user }) else { return items }
        let part: [String: Any]
        switch attachment.kind {
        case .image:
            part = ["type": "input_image", "image_url": "data:image/jpeg;base64,\(attachment.payload)"]
        case .pdf:
            part = ["type": "input_file", "filename": attachment.name,
                    "file_data": "data:application/pdf;base64,\(attachment.payload)"]
        case .text:
            part = ["type": "input_text", "text": attachment.inlineText]
        }
        items[i]["content"] = [["type": "input_text", "text": messages[i].content], part]
        return items
    }

    /// The two coach tools in Responses-API form. Parameterless, so the schema is an empty object.
    private static var toolDefinitions: [[String: Any]] {
        [(ChatGPTPlan.toolTimeName, ChatGPTPlan.toolTimeDescription),
         (ChatGPTPlan.toolDataName, ChatGPTPlan.toolDataDescription)].map { name, description in
            [
                "type": "function",
                "name": name,
                "description": description,
                "parameters": ["type": "object", "properties": [String: Any](), "additionalProperties": false],
                "strict": true,
            ]
        }
    }

    /// At most this many tool rounds before the model must answer with what it has.
    private static let maxToolRounds = 3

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
        let history = historyItems(messages)
        // Tool calls and their results from earlier rounds of THIS turn. Stateless (`store: false`, no
        // `previous_response_id`), so each round resends them after the history. The call items carry no
        // `id`, only `call_id`: an item id would point at a stored reasoning item that does not exist.
        var toolItems: [[String: Any]] = []

        for round in 0...Self.maxToolRounds {
            var body: [String: Any] = [
                "model": model,
                "instructions": systemPrompt,
                "input": history + toolItems,
                "store": false,
                "stream": true,
            ]
            // Offered until the last round, which must produce the answer.
            if tools != nil && round < Self.maxToolRounds { body["tools"] = Self.toolDefinitions }

            let calls = try await streamOnce(key: key, body: body, session: session, onDelta: onDelta)
            guard let tools, !calls.isEmpty else { return }
            for call in calls {
                toolItems.append(["type": "function_call", "call_id": call.callId,
                                  "name": call.name, "arguments": call.arguments])
                let output = await tools(call.name, call.arguments)
                toolItems.append(["type": "function_call_output", "call_id": call.callId, "output": output])
            }
        }
    }

    /// One streamed request. Text deltas go to `onDelta`; returns the tool calls the model made (empty
    /// when it answered). Only `response.completed` counts as success.
    private func streamOnce(
        key: String,
        body: [String: Any],
        session: URLSession,
        onDelta: (String) -> Void
    ) async throws -> [(callId: String, name: String, arguments: String)] {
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
        var calls: [(callId: String, name: String, arguments: String)] = []
        for try await line in bytes.0.lines {
            guard let payload = SseDeltas.dataPayload(fromLine: line) else { continue }
            switch ChatGPTPlan.streamEvent(payload) {
            case .delta(let text):
                onDelta(text)
            case .completed:
                completed = true
            case let .functionCall(callId, name, arguments):
                calls.append((callId, name, arguments))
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
        return calls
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
