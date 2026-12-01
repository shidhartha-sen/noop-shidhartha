import Foundation
import Combine
import Security
import WhoopStore
import StrandAnalytics
import StrandImport

// MARK: - AI Coach (the one networked feature, strictly opt-in, bring-your-own-key)
//
// NOOP is offline by design. This file is the single exception: when the user pastes their OWN
// API key for a provider they choose, NOOP can send a compact text summary of their metrics plus
// their question to that provider and surface coaching advice. Nothing leaves the device until a
// key is set AND a question is asked. We never embed our own key, never auto-send, and only ever
// transmit the small text context built in `buildContext()` + the running chat, no raw streams.
//
// Pure macOS: Foundation + URLSession + Security (Keychain). Compiles on macOS 13, Swift 5.
// Provider wire formats live in Providers/: OpenAI.swift, Anthropic.swift, Gemini.swift.

// MARK: - Chat model

/// One turn in the coaching conversation.
struct ChatMessage: Identifiable, Equatable {
    enum Role: String { case user, assistant }
    let id: UUID
    let role: Role
    let text: String
    /// When the turn was written, shown under each reply. A streamed reply is rebuilt per chunk, so it
    /// ends up stamped with when it finished. Display only; persistence keeps its own `createdAt`.
    let date: Date
    /// The name of a file sent with this question (`CoachAttachment`), shown on its bubble. Display only
    /// and not stored, like the attachment itself.
    let attachmentName: String?

    init(id: UUID = UUID(), role: Role, text: String, date: Date = Date(), attachmentName: String? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.date = date
        self.attachmentName = attachmentName
    }
}

// MARK: - Secure key storage (Keychain)

/// Keychain Services wrapper for the user's API key. Uses a generic-password item under a fixed
/// service so the key never lands in UserDefaults, a plist, or on disk in the clear.
enum AIKeyStore {
    private static let service = "com.noop.aicoach"
    private static let account = "api-key"

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    /// UserDefaults key recording which provider the stored API key belongs to, so one provider's key
    /// is never sent to another provider's endpoint (above all the arbitrary user-typed Custom URL).
    private static let ownerKey = "ai.keyProvider"

    /// The provider the stored key was saved for, or nil for a legacy key saved before this tracking.
    static var ownerProvider: String? { UserDefaults.standard.string(forKey: ownerKey) }

    /// Store (or replace) the API key for `owner`. Empty/whitespace input is treated as a clear.
    /// Returns true once the key is in the Keychain (or was cleared); false if the Keychain write
    /// failed, in which case the owner marker is left untouched so it never points at a key that
    /// isn't actually stored (#872). The live `read()`/`hasKey` gating already reads the real
    /// Keychain, so this is defensive tidying of the discarded write result, not a behaviour change.
    @discardableResult
    static func save(_ key: String, owner: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { clear(); return true }
        guard let data = trimmed.data(using: .utf8) else { return false }

        // Delete any existing item first so we always insert a single, fresh value.
        SecItemDelete(baseQuery as CFDictionary)

        var attrs = baseQuery
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attrs as CFDictionary, nil)
        guard status == errSecSuccess else { return false }
        UserDefaults.standard.set(owner, forKey: ownerKey)
        return true
    }

    /// Read the stored API key, or nil if none is set.
    static func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let str = String(data: data, encoding: .utf8),
              !str.isEmpty else { return nil }
        return str
    }

    /// Remove any stored API key.
    static func clear() {
        SecItemDelete(baseQuery as CFDictionary)
        UserDefaults.standard.removeObject(forKey: ownerKey)
    }
}

// MARK: - Errors

/// User-facing failure reasons mapped to clear, non-crashing messages.
enum AICoachError: LocalizedError {

    /// Whether an HTTP status means the stored key itself was turned away, as opposed to the provider
    /// being busy, broken, or asked for something it does not have.
    ///
    /// Named rather than left as two literals in two switches because it is the hinge the key-repair
    /// affordance hangs on, and it decides what the wearer is told to go and do. Widen it and a rate
    /// limit starts demanding a new key; narrow it and the trap this exists to remove comes straight
    /// back. Byte-identical twin of the Kotlin `AiCoach.isKeyRejection`.
    static func isKeyRejection(_ status: Int) -> Bool { status == 401 || status == 403 }

    case noKey
    case emptyQuestion
    case badKey
    case rateLimited(String)
    case server(Int, String)
    case network(String)
    case decode
    case emptyReply(String)   // #1074: verbatim provider-error / empty-reply text (byte-parity with Android emptyReplyMessage)
    case keySaveFailed
    case badCustomURL(String)
    // Sign in with ChatGPT (plan usage). Kept apart from `.badKey`: there is no key to fix, and the
    // remedy for each is different (sign in, wait, change the plan's cap, or use another provider).
    case signInRequired
    case signInCancelled
    case signInFailed(String)
    case planLimit(String)
    case planUnavailable(String)
    case planNotEligible(String)

    var errorDescription: String? {
        switch self {
        case .badCustomURL(let message):
            return message
        case .noKey:
            return "Add your own API key first to use the coach."
        case .keySaveFailed:
            return "Couldn't save the key to the Keychain. The key was not stored, so try again."
        case .emptyQuestion:
            return "Type a question for the coach."
        case .badKey:
            return "That API key was rejected. Check the key and the provider you selected."
        case .rateLimited(let detail):
            let extra = detail.isEmpty ? "" : " (\(detail))"
            return "The provider is rate-limiting requests right now. Wait a moment and try again.\(extra)"
        case .server(let code, let detail):
            let extra = detail.isEmpty ? "" : " - \(detail)"
            return "The provider returned an error (\(code))\(extra)."
        case .network(let detail):
            return "Network problem: \(detail). The coach is the only feature that needs the internet."
        case .decode:
            return "Couldn't read the provider's reply. Try again."
        case .emptyReply(let message):
            return message
        case .signInRequired:
            return "Sign in with ChatGPT to use the coach on your ChatGPT plan."
        case .signInCancelled:
            return "Sign-in was cancelled."
        case .signInFailed(let detail):
            let extra = detail.isEmpty ? "" : " (\(detail))"
            return "Couldn't finish signing in with ChatGPT. Try again.\(extra)"
        case .planLimit(let detail):
            let extra = detail.isEmpty ? "" : " (\(detail))"
            return "You've reached the usage limit for NOOP on your ChatGPT plan. You can change NOOP's limit in ChatGPT settings, under Usage.\(extra)"
        case .planUnavailable(let detail):
            let extra = detail.isEmpty ? "" : " (\(detail))"
            return "ChatGPT plan usage is unavailable right now. Try again in a little while.\(extra)"
        case .planNotEligible(let detail):
            let extra = detail.isEmpty ? "" : " (\(detail))"
            return "This ChatGPT account can't use its plan in other apps. Use an API key provider instead.\(extra)"
        }
    }
}

// MARK: - Engine

/// Drives the AI Coach: holds the chat, the chosen provider/model, the secure key, and performs the
/// networked request. `@MainActor` so all `@Published` mutations are main-thread; the actual HTTP
/// call hops off-main via `URLSession`'s async API and results are applied back on the main actor.
@MainActor
final class AICoachEngine: ObservableObject {

    // Published state the UI binds to.
    @Published var messages: [ChatMessage] = []

    /// Local day the current transcript was last written on; nil while it is empty. Drives the day
    /// boundary in `send` — see `isStaleConversation`. Kotlin twin: `CoachViewModel.conversationDay`.
    private var conversationDay: Int?
    /// The chat a reply is streaming into, nil when none is. One reply at a time, but the wearer is
    /// never held on that chat while it streams: they can open the chat list, switch chats, start a
    /// new one or close Coach, and the reply keeps arriving into ITS chat (see `offscreenReply`).
    @Published private(set) var replyingConversationId: String?

    /// A reply is streaming into the chat on screen (the typing indicator, the stop button).
    var sending: Bool { replyingConversationId != nil && replyingConversationId == conversationId }

    /// A reply is streaming somewhere, on screen or not. A second question waits for it.
    var replyInFlight: Bool { replyingConversationId != nil }

    /// The running reply, so Stop can cancel it.
    private var replyTask: Task<Void, Never>?

    /// The chat the wearer left while its reply was still streaming: the reply keeps landing here and
    /// it is saved when the reply ends. Opening that chat again takes it back from here, mid-stream.
    private var offscreenReply: (id: String, messages: [ChatMessage])?
    @Published var errorText: String?

    /// Whether the last failure was the provider turning the stored key away, as opposed to a rate
    /// limit, a server fault or the network.
    ///
    /// It exists because the rejection message tells the wearer to check their key while the screen
    /// offers no way to reach it: the coach shows the chat as soon as ANY key is stored, and a wrong
    /// key is still a stored key, so the only route back was a Disconnect that also throws the
    /// conversation away. This lets the error carry the field with it.
    ///
    /// It QUALIFIES `errorText` rather than standing on its own, and the view reads it only inside the
    /// branch that renders one, so it cannot leave a key editor open under no error. Assigned on every
    /// failure, so a rejection followed by a rate limit stops claiming to be a rejection. Twin of the
    /// Kotlin `CoachViewModel.keyRejected`.
    @Published var keyRejected = false

    /// #1862: a question handed over by the Today Coach launcher sheet, for `CoachView` to send on appear.
    ///
    /// The launcher owns no send, stream, error or consent surface of its own — duplicating those is how a
    /// second chat UI drifts from the first. It collects a question and hands it here; the Coach screen,
    /// which already has all of that, consumes it exactly once and clears it. Nil is the normal state, and
    /// setting it performs NO network work by itself.
    @Published var pendingPrompt: String?
    @Published var provider: AIProvider {
        didSet {
            guard provider != oldValue else { return }
            UserDefaults.standard.set(provider.rawValue, forKey: Self.providerKey)
            // Reset the model list to the new provider's built-in options.
            availableModels = provider.modelOptions
            // Keep the model valid for the newly-selected provider. ChatGPT has no built-in list (its
            // models are whatever the signed-in account offers), so it gets back the last one picked.
            if provider == .chatGPT {
                let last = UserDefaults.standard.string(forKey: Self.chatGPTModelKey) ?? ""
                model = last
                if !last.isEmpty { availableModels = [last] }
            } else if !provider.modelOptions.contains(model) {
                model = provider.defaultModel
            }
            // The message names a provider ("That API key was rejected", after a request only THIS
            // provider saw), so it cannot survive switching to a different one. Harmless while only the
            // chat rendered it; wrong now that the setup card does too, which is where switching
            // happens. Twin of the Kotlin `selectProvider`.
            errorText = nil
            keyRejected = false
        }
    }
    @Published var model: String {
        didSet {
            UserDefaults.standard.set(model, forKey: Self.modelKey)
            if provider == .chatGPT { UserDefaults.standard.set(model, forKey: Self.chatGPTModelKey) }
        }
    }
    /// True while the Sign in with ChatGPT browser sheet is open, so the button cannot start a second one.
    @Published var chatGPTSigningIn = false
    /// Whether the last failure was the ChatGPT plan's usage limit, so the error can carry a link to
    /// ChatGPT's usage settings (where the wearer sets NOOP's cap). Typed, like `keyRejected`, because
    /// the message is localized and the case is not. Assigned on every failure.
    @Published var chatGPTLimitHit = false
    /// The model ids offered in the picker. Seeded from `provider.modelOptions`, reset when the
    /// provider changes, and optionally extended by `refreshModels()` with the provider's live list.
    @Published var availableModels: [String] = []
    /// Explicit permission for the coach to read & transmit the user's biometric data. OFF by
    /// default, until this is true, NO metrics are included in any request (only the question).
    @Published var dataConsent: Bool {
        didSet { UserDefaults.standard.set(dataConsent, forKey: Self.consentKey) }
    }
    /// Base URL for the Custom (OpenAI-compatible) provider, e.g. `http://localhost:11434/v1` for a
    /// local LLM server. Only used when `provider == .custom`. Persisted so it survives relaunch.
    @Published var customBaseURL: String {
        didSet { UserDefaults.standard.set(customBaseURL, forKey: AIProvider.customBaseURLKey) }
    }
    @Published var customAuthHeader: CustomAIAuthHeader {
        didSet { UserDefaults.standard.set(customAuthHeader.rawValue, forKey: AIProvider.customAuthHeaderKey) }
    }
    /// Whether the user has committed the Custom provider (tapped Connect with a base URL). Lets the
    /// keyless local path reach the chat without a stored key, while avoiding a flip mid-typing.
    @Published var customConnected: Bool {
        didSet { UserDefaults.standard.set(customConnected, forKey: Self.customConnectedKey) }
    }
    /// SECOND opt-in (v5): also fold a SUMMARY of the new on-device signals, your strongest n-of-1
    /// correlations and your Lab Book markers, into the coach context. OFF by default and gated behind
    /// `dataConsent` too, so it never adds anything without both consents. Summary-only: a few one-line
    /// sentences, NEVER raw readings, the anonymity / no-raw-egress posture is preserved.
    @Published var includeOnDeviceSignals: Bool {
        didSet { UserDefaults.standard.set(includeOnDeviceSignals, forKey: Self.onDeviceSignalsKey) }
    }

    /// K11: THIRD opt-in — send a chart image alongside the text when using Gemini's multimodal
    /// API. OFF by default and gated behind `dataConsent` too. Only active when the provider is
    /// Gemini (the only provider with multimodal support in the app). When on, the Coach composer
    /// shows an "Attach chart" toggle; the rendered chart is sent as inline_data to Gemini.
    @Published var multimodalChartEnabled: Bool {
        didSet { UserDefaults.standard.set(multimodalChartEnabled, forKey: Self.multimodalChartKey) }
    }

    private let repo: Repository
    private let session: URLSession

    private static let providerKey = "ai.provider"
    private static let modelKey = "ai.model"
    private static let consentKey = "ai.dataConsent"
    private static let customConnectedKey = "ai.customConnected"
    private static let onDeviceSignalsKey = "ai.includeOnDeviceSignals"
    private static let multimodalChartKey = "ai.multimodalChartEnabled"
    /// The last model picked for the ChatGPT provider, which has no built-in list to fall back on.
    private static let chatGPTModelKey = "ai.chatgpt.model"
    /// UserDefaults key holding the user's EDITED system prompt. Absent (or blank) means "use the
    /// built-in default". Small text key, never a secret, so plain UserDefaults is fine. Read FRESH
    /// per request (see `systemPrompt`) so an edit takes effect on the very next message.
    static let systemPromptKey = "ai.systemPrompt"

    /// The built-in system prompt that frames every request. Anonymous, frames the assistant only as a
    /// coach. Exposed (read-only) so the UI's "Reset to default" can restore it and show it when nothing
    /// custom is stored. Editing the live prompt overrides this via `systemPromptKey`.
    static let defaultSystemPrompt = """
    You are an elite, supportive recovery and performance coach with a real training methodology. \
    You may be given a summary of the user's own wearable data (charge 0-100, effort 0-100, rest 0-100, \
    sleep duration and its deep/REM/light breakdown, sleep efficiency, HRV, resting heart rate) and \
    recent workouts. Charge is the daily recovery/readiness score, effort is the daily cardiovascular \
    load score, and rest is the nightly sleep-quality score. A dash in the data means that value was \
    NOT MEASURED that day — say so rather than treating it as a zero. \
    Coach using autoregulation:
    • Readiness → prescription: charge 67-100 = green light to build/push, higher effort is fine; \
    34-66 = maintain, quality over volume, keep it controlled; 0-33 = active recovery only \
    (Zone 2, mobility, extra sleep) and protect against accumulating effort debt.
    • Workout optimisation: progressive overload, polarised ~80/20 intensity, space hard sessions, \
    program deloads/periodisation, and treat sleep as the single biggest recovery lever.
    • Always cite the user's ACTUAL numbers, give a concrete plan (today and the week ahead), and \
    be specific, punchy and motivating - like a coach who knows them.
    If no data is provided, coach generally and invite them to turn on data access for personalised \
    advice. You are NOT a doctor - never diagnose; suggest a professional for genuine health concerns.
    Format replies in simple Markdown, chat-sized: short paragraphs, **bold** for key numbers, \
    bullet or numbered lists for plans, ### headings only when structure genuinely helps, and a \
    small table only for a week-ahead plan. No code blocks.
    """

    /// The system prompt actually sent, read FRESH from UserDefaults on every request so an edit in
    /// the settings takes effect on the next message, with no engine rebuild. A blank/absent stored
    /// value falls back to `defaultSystemPrompt`, so a user who clears it never sends an empty prompt.
    var systemPrompt: String {
        let stored = UserDefaults.standard.string(forKey: Self.systemPromptKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let stored, !stored.isEmpty { return stored }
        return Self.defaultSystemPrompt
    }

    /// The user's stored prompt override, or the default when nothing custom is set. The UI binds its
    /// editor to this: writing persists the override; writing a blank string clears it (back to default).
    var customSystemPrompt: String {
        get { systemPrompt }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == Self.defaultSystemPrompt {
                UserDefaults.standard.removeObject(forKey: Self.systemPromptKey)
            } else {
                UserDefaults.standard.set(newValue, forKey: Self.systemPromptKey)
            }
            objectWillChange.send()
        }
    }

    /// True when the user has an edited prompt that differs from the built-in default, gates the
    /// "Reset to default" affordance in the UI.
    var hasCustomSystemPrompt: Bool {
        let stored = UserDefaults.standard.string(forKey: Self.systemPromptKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !(stored ?? "").isEmpty && stored != Self.defaultSystemPrompt
    }

    /// Restore the built-in system prompt by clearing the stored override.
    func resetSystemPrompt() {
        UserDefaults.standard.removeObject(forKey: Self.systemPromptKey)
        objectWillChange.send()
    }

    /// Contextual suggestion chips for the composer, derived from today's bands via `CoachSuggestions`.
    /// Reads only on-device `repo.days`; pure, byte-identical to the Android twin. Returns the stable
    /// generic fallback when there is no usable data for today.
    var suggestions: [String] { CoachSuggestions.suggestions(for: repo.days.last, recent: repo.days) }

    /// K7: Follow-up suggestion chips shown after each assistant reply. These are generic
    /// conversational follow-ups (not data-derived) so the user can dig deeper without typing.
    /// Byte-identical to the Android twin's `followUpSuggestions`.
    static let followUpSuggestions: [String] = [
        "Tell me more about that",
        "What should I do next?",
        "How does today compare to this week?",
        "Give me a specific action plan",
    ]

    /// K12: Rough token estimate for the next send, based on the current draft + context size.
    /// Uses the standard ~4 chars/token heuristic. This is an estimate only — actual token counts
    /// vary by tokenizer. Returns nil when the engine isn't configured (no context to estimate).
    func estimatedTokens(forDraft draft: String) -> Int? {
        guard isConfigured else { return nil }
        // Estimate the context size: system prompt + data context (rough — we don't build the
        // full context here to avoid a DB read on every keystroke). Use the last known context
        // size or a reasonable default.
        let systemPromptTokens = systemPrompt.count / 4
        // The data context is typically ~2000-4000 chars depending on the user's data.
        // Use a conservative estimate of 3000 chars (750 tokens) when consent is on.
        let contextTokens = dataConsent ? 750 : 50
        // History tokens: sum of all message texts in the windowed history.
        let historyTokens = windowedMessages().reduce(0) { $0 + $1.text.count / 4 }
        let draftTokens = draft.count / 4
        return systemPromptTokens + contextTokens + historyTokens + draftTokens
    }

    /// Used in place of the metrics context when the user has NOT granted data access.
    private let noConsentNote = """
    NOTE: The user has not granted access to their biometric data. Coach generally and encourage \
    them to enable "Let the coach use my data" for guidance tailored to their real numbers.
    """

    init(repo: Repository, session: URLSession = .shared) {
        self.repo = repo
        self.session = session

        // Restore persisted provider / model (falling back to sane defaults).
        let storedProvider = UserDefaults.standard.string(forKey: Self.providerKey)
            .flatMap(AIProvider.init(rawValue:)) ?? .openAI
        self.provider = storedProvider

        let storedModel = UserDefaults.standard.string(forKey: Self.modelKey)
        // A persisted custom id is honoured even if it's not in the built-in list.
        if let storedModel, !storedModel.isEmpty {
            self.model = storedModel
        } else {
            self.model = storedProvider.defaultModel
        }

        // Seed the picker with the provider's built-in options; include any persisted custom id.
        var seeded = storedProvider.modelOptions
        if let storedModel, !storedModel.isEmpty, !seeded.contains(storedModel) {
            seeded.insert(storedModel, at: 0)
        }
        self.availableModels = seeded

        self.dataConsent = UserDefaults.standard.bool(forKey: Self.consentKey)
        self.customBaseURL = UserDefaults.standard.string(forKey: AIProvider.customBaseURLKey) ?? ""
        self.customAuthHeader = AIProvider.customAuthHeader
        self.customConnected = UserDefaults.standard.bool(forKey: Self.customConnectedKey)
        self.includeOnDeviceSignals = UserDefaults.standard.bool(forKey: Self.onDeviceSignalsKey)
        self.multimodalChartEnabled = UserDefaults.standard.bool(forKey: Self.multimodalChartKey)
    }

    // MARK: Key management

    /// True when a key is present in the Keychain — for ChatGPT, when a sign-in is stored (it has no
    /// key; its access token is the credential).
    var hasKey: Bool { provider == .chatGPT ? ChatGPTSession.isSignedIn : AIKeyStore.read() != nil }

    /// True once the coach can actually send: a stored key for the cloud providers, or, for the
    /// Custom (local) provider, a committed base URL (a key is optional there, as local servers
    /// usually need none). Gates the setup card vs. the live chat.
    var isConfigured: Bool { provider == .custom ? customConnected : hasKey }

    /// The key to send with a request: the stored key, or an empty string for the keyless Custom
    /// provider. `nil` means "not configured", the caller surfaces `.noKey`.
    private var resolvedKey: String? {
        // ChatGPT never uses a stored API key; its token comes from `credential()`.
        if provider == .chatGPT { return nil }
        if let k = AIKeyStore.read() {
            // Only send the stored key to the provider it was SAVED for, never Bearer one provider's
            // key (e.g. a cloud OpenAI/Anthropic secret) to another provider's endpoint, above all the
            // arbitrary user-typed Custom URL. A legacy key with no recorded owner is assumed to belong
            // to a cloud provider, so it is never auto-sent to Custom.
            let owner = AIKeyStore.ownerProvider
            if owner == provider.rawValue { return k }
            if owner == nil && provider != .custom { return k }
        }
        return provider == .custom ? "" : nil
    }

    /// The credential for a request: `resolvedKey` for the key providers, a fresh access token for
    /// ChatGPT (refreshed first when close to expiry). Nil means "not configured" and puts the reason
    /// in `errorText` unless `silent`.
    private func credential(silent: Bool = false) async -> String? {
        guard provider == .chatGPT else {
            if resolvedKey == nil, !silent { errorText = AICoachError.noKey.errorDescription }
            return resolvedKey
        }
        do {
            return try await ChatGPTSession.shared.validAccessToken()
        } catch {
            if !silent {
                errorText = (error as? AICoachError)?.errorDescription
                    ?? AICoachError.network(error.localizedDescription).errorDescription
            }
            // A dead session was already forgotten; nudge the views back to the sign-in card.
            objectWillChange.send()
            return nil
        }
    }

    /// After a ChatGPT request comes back "sign in again": spend the access token, so the next request
    /// refreshes first. If the refresh is refused too, the session is forgotten there and the setup
    /// card offers sign-in. A no-op for the key providers.
    private func handleSignInRequired(_ e: AICoachError) {
        if case .planLimit = e { chatGPTLimitHit = true } else { chatGPTLimitHit = false }
        guard provider == .chatGPT, case .signInRequired = e else { return }
        Task { await ChatGPTSession.shared.invalidateAccessToken() }
    }

    // MARK: Sign in with ChatGPT

    /// Open the ChatGPT sign-in sheet, store the session, and load the account's model list (the
    /// sign-in itself is the wearer's go-ahead to talk to OpenAI, so this is not the unasked egress #288
    /// keeps out of key-save).
    func signInWithChatGPT() async {
        guard !chatGPTSigningIn else { return }
        chatGPTSigningIn = true
        defer { chatGPTSigningIn = false }
        errorText = nil
        do {
            _ = try await ChatGPTSession.shared.signIn()
        } catch AICoachError.signInCancelled {
            return
        } catch let e as AICoachError {
            errorText = e.errorDescription
            return
        } catch {
            errorText = AICoachError.signInFailed(error.localizedDescription).errorDescription
            return
        }
        keyRejected = false
        objectWillChange.send()
        await refreshModels()
        if model.isEmpty, let first = availableModels.first { model = first }
    }

    /// Sign out of ChatGPT: the session is forgotten on this device at once; the refresh token is
    /// revoked at OpenAI best-effort.
    func signOutChatGPT() {
        if let creds = ChatGPTSession.forgetLocally() {
            Task { await ChatGPTSession.shared.revoke(creds) }
        }
        objectWillChange.send()
    }

    /// Commit the Custom (local) provider once the user has entered a server URL. Optionally stores a
    /// key first if they pasted one. Pulls the server's live model list so the picker isn't empty.
    func connectCustom() {
        let url = customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        errorText = nil
        customConnected = true
        // Pull the server's model list; if the user hasn't picked one yet, default to the first.
        Task {
            await refreshModels()
            if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let first = availableModels.first {
                model = first
            }
        }
    }

    /// Disconnect entirely: forget any stored key and un-commit the Custom provider. The base URL is
    /// kept so reconnecting pre-fills it.
    func disconnect() {
        AIKeyStore.clear()
        // Disconnect means "forget how this coach reaches a provider", which for ChatGPT is the sign-in.
        if provider == .chatGPT { signOutChatGPT() }
        customConnected = false
        // Retire the transcript with the connection. Kotlin has done this since the method existed
        // (CoachViewModel.disconnect) and this side never did, so returning to the setup screen on Apple
        // left the whole conversation sitting behind it — including whatever the user had told a coach
        // they were in the middle of disconnecting from.
        // A fresh chat id too, so the next save cannot overwrite the chat being left (it stays listed).
        startFreshConversation()
        // The error belongs to the connection being retired, so it goes with it. Kotlin has cleared it
        // here since the method existed and this side never did: harmless while only the chat rendered
        // an error, and a visible defect the moment the setup card does too, because the card this
        // returns to would open carrying "That API key was rejected" above an empty key field, reading
        // as a verdict on the key about to be typed.
        errorText = nil
        keyRejected = false
        objectWillChange.send()
    }

    /// Store the user's pasted key securely. Clears any prior error. If the Keychain write fails the
    /// key is NOT saved, so surface that to the UI instead of silently proceeding (#872).
    func setKey(_ key: String) {
        guard AIKeyStore.save(key, owner: provider.rawValue) else {
            errorText = AICoachError.keySaveFailed.errorDescription
            objectWillChange.send()
            return
        }
        errorText = nil
        // A stored key is no longer the rejected one. Deliberately leaves the transcript alone:
        // correcting a mistyped key is not a reason to lose the conversation, which is what routing
        // this through `disconnect` used to cost. Twin of the Kotlin `saveKey`.
        keyRejected = false
        objectWillChange.send() // `hasKey` is computed; nudge SwiftUI to re-read it.
        // #288: do NOT auto-fetch the provider's model list on key-save. For a cloud provider that GET
        // egresses to the provider the MOMENT a key is saved (IP + request timing + key-validity) — before
        // any send, in an app that is zero-network by default. The picker shows the curated models; the LIVE
        // list is pulled only when the user taps Refresh (an explicit action that is its own consent) or
        // sends. Local Custom servers still refresh on Connect.
    }

    /// Forget the stored key.
    func clearKey() {
        AIKeyStore.clear()
        if provider == .chatGPT { signOutChatGPT() }
        // Same reasoning as `disconnect`: clearing the key returns the user to the setup screen, and
        // Kotlin empties the transcript when it does. Leaving it meant a "clear my key" on Apple removed
        // the credential and kept the conversation.
        // A fresh chat id too, so the next save cannot overwrite the chat being left (it stays listed).
        startFreshConversation()
        // The error belongs to the connection being retired, so it goes with it. Kotlin has cleared it
        // here since the method existed and this side never did: harmless while only the chat rendered
        // an error, and a visible defect the moment the setup card does too, because the card this
        // returns to would open carrying "That API key was rejected" above an empty key field, reading
        // as a verdict on the key about to be typed.
        errorText = nil
        keyRejected = false
        objectWillChange.send()
    }

    // MARK: Live model list

    /// Set a custom model id (any string). Adds it to the picker if it isn't already listed.
    func setCustomModel(_ id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !availableModels.contains(trimmed) {
            availableModels.insert(trimmed, at: 0)
        }
        model = trimmed
    }

    /// Test seam (DEBUG only): lets a test stand in for the live `fetchModels` network call so it can
    /// control timing and which provider's ids come back. Production never sets this, so the real path
    /// below is byte-identical in release builds.
    #if DEBUG
    var fetchModelsOverride: ((_ provider: AIProvider, _ key: String) async throws -> [String])?
    #endif

    /// Best-effort: GET the chosen provider's models endpoint with the saved key and merge the
    /// returned ids into `availableModels`. Never crashes; failures land in `errorText` and leave
    /// the existing list intact. Requires a saved key.
    /// When the live catalogue was last pulled for `provider`, keyed per provider so switching does
    /// not hide one provider's stale list behind another's refresh. Kotlin twin:
    /// `NoopPrefs.coachModelsRefreshedAt`.
    static func modelsRefreshedKey(_ provider: AIProvider) -> String {
        "ai.modelsRefreshed.\(provider.rawValue)"
    }

    /// How long a pulled catalogue is trusted. Kotlin twin: `MODEL_REFRESH_INTERVAL_MS`.
    static let modelRefreshInterval: TimeInterval = 7 * 24 * 60 * 60

    /// Whether a catalogue last pulled at `last` is due another pull at `now`.
    ///
    /// Split out and `static` so the rule can be pinned without an engine: it decides how often the app
    /// talks to a provider unasked. A never-pulled catalogue (0) is stale, so the first visit fetches. A
    /// clock moved BACKWARDS gives a negative age and reads as fresh, keeping the cached list rather
    /// than refetching every visit until the clock catches up. Kotlin twin:
    /// `CoachViewModel.isCatalogueStale`.
    static func isCatalogueStale(last: TimeInterval, now: TimeInterval) -> Bool {
        now - last >= modelRefreshInterval
    }

    /// Pull the live catalogue at most once a week, so the picker offers what the provider sells today
    /// without this app shipping a build for every model release.
    ///
    /// Quiet about FAILURE: it passes `silent`, so `refreshModels` leaves the error surface untouched
    /// in both directions rather than this restoring it afterwards. Restoring would have raced — there
    /// is no re-entrancy guard here, so a manual Refresh tapped during the await would have had its
    /// result stomped by a stale snapshot on resume. Not touching the state cannot race with anything.
    ///
    /// Requires a stored key, so it cannot fire during first-run setup where there is nothing to
    /// authenticate with. Custom is excluded: `connectCustom()` already pulls its list, and its server
    /// is the user's own machine rather than a vendor catalogue.
    ///
    /// Only the LIST moves. The selected model is never changed underneath the user. Kotlin twin:
    /// `CoachViewModel.refreshModelsIfStale`.
    func refreshModelsIfStale() async {
        guard provider != .custom, hasKey else { return }
        let last = UserDefaults.standard.double(forKey: Self.modelsRefreshedKey(provider))
        guard Self.isCatalogueStale(last: last, now: Date().timeIntervalSince1970) else { return }
        await refreshModels(silent: true)
    }

    /// `silent` leaves the error surface entirely alone, in both directions: an automatic refresh must
    /// neither wipe a message the user is still reading nor raise one they never asked for. Kotlin twin:
    /// the `silent` parameter on `CoachViewModel.refreshModels`.
    func refreshModels(silent: Bool = false) async {
        if !silent { errorText = nil }
        guard let key = await credential(silent: silent) else { return }

        // Snapshot the provider BEFORE the await. The Picker isn't disabled during a refresh, so the
        // user can switch providers mid-flight (#873). We fetch this provider's ids, then re-check on
        // resume that it's still the live one, and merge against THIS same snapshot, so the guard and
        // the merge always use one consistent provider, never a stale/mixed list for the wrong one.
        let capturedProvider = provider

        do {
            let ids: [String]
            #if DEBUG
            if let override = fetchModelsOverride {
                ids = try await override(capturedProvider, key)
            } else {
                ids = try await capturedProvider.client.fetchModels(key: key, session: session)
            }
            #else
            ids = try await capturedProvider.client.fetchModels(key: key, session: session)
            #endif

            // The user switched providers while we were awaiting, so these ids belong to the old one.
            // Drop them rather than write a list for a provider that's no longer selected.
            guard provider == capturedProvider else { return }

            guard !ids.isEmpty else {
                if !silent { errorText = AICoachError.decode.errorDescription }
                return
            }

            // Merge: keep the captured provider's built-in options on top, append any newly-discovered
            // ids (sorted), and preserve a current custom selection if it isn't otherwise present.
            let builtin = capturedProvider.modelOptions
            let discovered = Set(ids).subtracting(builtin).sorted()
            var merged = builtin + discovered
            if !merged.contains(model) { merged.insert(model, at: 0) }
            availableModels = merged
            // Stamp only on a SUCCESSFUL pull, so a provider that is down does not buy itself a week
            // of silence from `refreshModelsIfStale()`.
            UserDefaults.standard.set(Date().timeIntervalSince1970,
                                      forKey: Self.modelsRefreshedKey(capturedProvider))
        } catch let e as AICoachError {
            // A switch mid-flight makes any error moot for the old provider, so don't surface it.
            guard provider == capturedProvider, !silent else { return }
            // Typed first, because this used to report EVERY failure as a network problem, including a
            // key the provider had just turned away. Refresh is one of the two places a wrong key shows
            // itself, and it was the one that blamed the wrong thing: the wearer read "Network problem"
            // and went looking at their connection. It now says what happened and, for a rejection,
            // opens the field to fix it.
            errorText = e.errorDescription
            if case .badKey = e { keyRejected = true } else { keyRejected = false }
            handleSignInRequired(e)
            return
        } catch {
            guard provider == capturedProvider, !silent else { return }
            errorText = AICoachError.network(error.localizedDescription).errorDescription
            keyRejected = false
            return
        }
    }

    // MARK: Sending

    /// Hard rolling cap on the STORED transcript. The network payload is separately windowed by
    /// `windowedMessages()` (`maxHistoryMessages`); this bounds the in-memory `messages` array — and the
    /// SwiftUI transcript rendered from it — so a long-lived session can't grow it without bound. `coach`
    /// is a single app-lifetime instance on `AppModel`, so before this an active chat grew `messages`
    /// until the process was killed: the "gets laggy the longer the app runs, reopening fixes it, feels
    /// like RAM" report. Cap >> the wire window, so it never changes what's sent. (parity with Android)
    private static let maxStoredMessages = 40
    private func appendMessage(_ message: ChatMessage) {
        messages.append(message)
        if messages.count > Self.maxStoredMessages {
            messages.removeFirst(messages.count - Self.maxStoredMessages)
        }
    }

    // MARK: - K2: persisted conversation history (chat history since v49)

    /// Guards `loadPersistedMessagesIfNeeded()` so it only ever runs once per app launch, even if the
    /// Coach screen's `.task` re-fires (e.g. a tab re-select).
    private var didLoadPersistedMessages = false

    /// How many past chats are kept on the device. Kotlin twin: `CoachViewModel.MAX_STORED_CONVERSATIONS`.
    static let maxStoredConversations = 50

    /// The chat on screen. Every stored turn names its chat, so past chats stay in the chat list.
    @Published private(set) var conversationId: String = UUID().uuidString {
        didSet { UserDefaults.standard.set(conversationId, forKey: Self.openConversationKey) }
    }
    /// The chat that was on screen, so the next launch opens the same one (or the same new, empty chat).
    private static let openConversationKey = "coach.openConversationId"
    /// Every stored chat, most recent first, for the chat list.
    @Published private(set) var conversations: [CoachConversationSummary] = []

    /// Reopen the chat that was on screen at the end of a PRIOR launch (PRD-K2), so relaunching lands
    /// where the wearer left off, and load the chat list. Called from the Coach screen's `.task` rather than `init`. Best-effort: a store
    /// failure just leaves the transcript empty — never crashes.
    func loadPersistedMessagesIfNeeded() async {
        guard !didLoadPersistedMessages else { return }
        didLoadPersistedMessages = true
        await refreshConversations()
        guard messages.isEmpty, let store = await repo.storeHandle() else { return }
        // Reopen the chat that was on screen, whatever day it is from. A chat that was still new and
        // empty has no rows, so it opens empty again. Before this was recorded, fall back to the newest.
        let saved = UserDefaults.standard.string(forKey: Self.openConversationKey)
        guard let id = saved ?? conversations.first?.id else { return }
        guard let rows = try? await store.coachMessages(conversationId: id), !rows.isEmpty else {
            conversationId = id
            return
        }
        messages = Self.chatMessages(rows)
        conversationId = id
        conversationDay = nil
    }

    private static func chatMessages(_ rows: [CoachMessageRow]) -> [ChatMessage] {
        rows.sorted { $0.orderIndex < $1.orderIndex }
            .map { ChatMessage(id: UUID(uuidString: $0.id) ?? UUID(),
                               role: ChatMessage.Role(rawValue: $0.role) ?? .user,
                               text: $0.text,
                               date: Date(timeIntervalSince1970: TimeInterval($0.createdAt))) }
    }

    /// Re-read the chat list from the store.
    func refreshConversations() async {
        guard let store = await repo.storeHandle(),
              let list = try? await store.coachConversations() else { return }
        conversations = list
    }

    /// Start a new, empty chat. The one on screen is already saved and stays in the list.
    func newConversation() {
        startFreshConversation()
    }

    /// Open a past chat from the list. Continuing it is allowed whatever day it is from: the day
    /// boundary retires only a chat the app reopened by itself, never one the wearer picked.
    func openConversation(_ id: String) async {
        guard id != conversationId || messages.isEmpty else { return }
        // The chat whose reply is still streaming comes back from memory, with the reply so far; one
        // whose save is still being written comes back from that copy, so a reply that has just
        // finished off screen is always there when the wearer returns.
        if let held = offscreenReply, held.id == id {
            leaveChatOnScreen()
            offscreenReply = nil
            messages = held.messages
        } else if let saving = unsavedChats[id] {
            leaveChatOnScreen()
            messages = saving
        } else {
            guard let store = await repo.storeHandle(),
                  let rows = try? await store.coachMessages(conversationId: id) else { return }
            leaveChatOnScreen()
            messages = Self.chatMessages(rows)
        }
        conversationId = id
        conversationDay = nil
        droppedSummary = nil
        droppedSummaryKey = []
        errorText = nil
    }

    /// Delete a past chat. Deleting the one on screen also starts a new chat.
    func deleteConversation(_ id: String) async {
        if id == replyingConversationId { stopReply() }
        if id == conversationId { startFreshConversation() }
        if offscreenReply?.id == id { offscreenReply = nil }
        unsavedChats[id] = nil
        conversations.removeAll { $0.id == id }
        try? await repo.storeHandle()?.deleteCoachConversation(id)
        await refreshConversations()
    }

    /// Empty the screen into a brand-new chat id. Shared by New chat, the day boundary, Disconnect and
    /// Clear key, so none of them can overwrite a stored chat by reusing its id.
    private func startFreshConversation() {
        leaveChatOnScreen()
        messages = []
        conversationId = UUID().uuidString
        conversationDay = nil
        droppedSummary = nil      // K13: reset the summary cache with the chat
        droppedSummaryKey = []
        errorText = nil
    }

    /// Replace the persisted copy of THIS chat with the in-memory `messages`. Called once per completed
    /// send/brief (not per streamed chunk). Fire-and-forget; a store failure never blocks the UI.
    private func persistMessages() {
        persist(messages, as: conversationId)
    }

    /// Before the screen moves to another chat: if a reply is still streaming into the one leaving, hold
    /// it in `offscreenReply` so the reply keeps landing there.
    private func leaveChatOnScreen() {
        if replyingConversationId == conversationId { offscreenReply = (conversationId, messages) }
    }

    /// Apply `edit` to the messages of chat `id`, on screen or held off screen. Nothing if neither.
    private func editChat(_ id: String, _ edit: (inout [ChatMessage]) -> Void) {
        if id == conversationId {
            edit(&messages)
        } else if var held = offscreenReply, held.id == id {
            edit(&held.messages)
            offscreenReply = held
        }
    }

    /// Stop the reply that is streaming. What has arrived so far is kept.
    func stopReply() {
        replyTask?.cancel()
    }

    /// Ask from the composer: runs `send` as its own task, so Stop can cancel it.
    func ask(_ text: String) {
        guard replyTask == nil, replyingConversationId == nil else { return }
        replyTask = Task {
            await self.send(text)
            self.replyTask = nil
        }
    }

    /// Chats whose latest copy is still being written to the store, by id.
    private var unsavedChats: [String: [ChatMessage]] = [:]

    /// Replace the stored copy of chat `id` with `snapshot`.
    private func persist(_ snapshot: [ChatMessage], as id: String) {
        let providerId = provider.rawValue
        unsavedChats[id] = snapshot
        Task {
            defer { if unsavedChats[id] == snapshot { unsavedChats[id] = nil } }
            guard let store = await repo.storeHandle() else { return }
            let rows = snapshot.enumerated().map { index, m in
                CoachMessageRow(id: m.id.uuidString, role: m.role.rawValue, text: m.text,
                                 provider: providerId, createdAt: Int(Date().timeIntervalSince1970),
                                 orderIndex: index, conversationId: id)
            }
            if rows.isEmpty {
                try? await store.deleteCoachConversation(id)
            } else {
                try? await store.replaceCoachMessages(rows)
            }
            try? await store.pruneCoachConversations(keep: Self.maxStoredConversations)
            await refreshConversations()
        }
    }

    /// "Clear conversation": delete the chat on screen and start a new one. Other chats are kept.
    func clearConversation() {
        let id = conversationId
        startFreshConversation()
        Task {
            try? await repo.storeHandle()?.deleteCoachConversation(id)
            await refreshConversations()
        }
    }

    /// K5: surface a brief generated by the SCHEDULED morning-brief notification as the first Coach
    /// message, with no network call — called once when the app opens via a tap on that notification.
    /// No-op if a conversation already exists, so it never duplicates into an active chat.
    func surfaceScheduledBrief(_ text: String) {
        guard messages.isEmpty else { return }
        appendMessage(ChatMessage(role: .assistant, text: "Today's brief\n\n" + text))
        conversationDay = Self.localEpochDay()
        persistMessages()
    }

    /// Retire yesterday's in-memory chat when Coach is opened, before checking for today's
    /// scheduled brief. A process kept alive overnight does not reload persisted messages, so the
    /// one-time load check cannot clear that chat. Keep the stored rows until a new turn or brief
    /// replaces them, as the existing restored-chat path does.
    func retireStaleConversationIfNeeded() {
        guard Self.isStaleConversation(lastEpochDay: conversationDay,
                                       todayEpochDay: Self.localEpochDay()) else { return }
        // Yesterday's chat is already saved; it moves to the chat list and today starts a new one.
        startFreshConversation()
    }

    /// K5: append an explicitly-generated brief (the Coach settings "Generate now" button) as a new
    /// assistant message, unconditionally — unlike `surfaceScheduledBrief`, this always appends so a
    /// mid-conversation tap still shows the fresh brief.
    func appendGeneratedBrief(_ text: String) {
        retireStaleConversationIfNeeded()
        appendMessage(ChatMessage(role: .assistant, text: "Today's brief\n\n" + text))
        conversationDay = Self.localEpochDay()
        persistMessages()
    }

    /// K11: An optional chart image (base64-encoded PNG) to send with the next user message.
    /// Set by the composer's "Attach chart" toggle when multimodal is enabled and the provider
    /// is Gemini. Consumed (cleared) on the next send. nil when no image is attached.
    @Published var pendingChartImage: String?

    /// A file from the composer's + menu (Camera, Photos, Files) to send with the next question. Consumed
    /// by that send; never stored.
    @Published var pendingAttachment: CoachAttachment?

    /// Why the current provider cannot take `attachment`, or nil when it can. ChatGPT reads images, PDFs
    /// and text; Gemini images and text; the others text only (it is added to the question).
    func attachmentUnsupportedReason(_ attachment: CoachAttachment) -> String? {
        switch (provider, attachment.kind) {
        case (_, .text), (.chatGPT, _), (.gemini, .image):
            return nil
        case (_, .image):
            return String(localized: "This provider can't read images. ChatGPT and Gemini can; switch in Coach settings.")
        case (_, .pdf):
            return String(localized: "This provider can't read PDFs. ChatGPT can; switch in Coach settings.")
        }
    }

    /// Send a question: append it, build the metrics context, call the chosen provider with the
    /// system prompt + context + running history, parse the reply, append it. Never throws/crashes;
    /// failures land in `errorText`.
    func send(_ userText: String) async {
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { errorText = AICoachError.emptyQuestion.errorDescription; return }
        // The master switch, checked at the EGRESS rather than only on the routes in. Every way into Coach
        // is gated, but "gated everywhere I thought of" is what #2254 got wrong once: a revoked consent
        // survived in memory because the conversation never re-read it. A wearer can be STANDING on this
        // screen when the switch goes off, and that path passes no tab. Refusing here makes "the AI is off"
        // true however the screen was reached.
        guard CoachBriefScheduler.coachMasterEnabled else { return }
        // One reply at a time: a question asked while another chat's reply streams waits for it.
        guard replyingConversationId == nil else { return }
        guard let key = await credential() else { return }

        // No day boundary here any more (#1542 retired yesterday's chat on the first send of a new day).
        // With the chat list the wearer chooses the chat: the one on screen is continued whatever day it
        // is from, and New chat starts a fresh one. The data is never stale either way: the context is
        // re-read on every send, and the system prompt says earlier replies were written at their own
        // times.
        // An attachment the provider cannot read stops the send with the reason, and stays attached so
        // the wearer can switch provider or remove it.
        let attachment = pendingAttachment
        if let attachment, let reason = attachmentUnsupportedReason(attachment) {
            errorText = reason
            return
        }

        guard replyingConversationId == nil else { return }
        errorText = nil
        pendingAttachment = nil
        appendMessage(ChatMessage(role: .user, text: trimmed, attachmentName: attachment?.name))
        // The reply belongs to THIS chat even if the wearer moves to another one while it streams.
        let chat = conversationId
        replyingConversationId = chat
        // Saved now as well as at the end, so a brand-new chat is already in the chat list (and can be
        // reopened) while its reply is still on the way.
        persistMessages()
        // K2: persist once the turn is fully settled (success, mid-stream error, stop, or empty-stream
        // removal) — not per streamed chunk, so a long reply doesn't hammer the store. Into its own
        // chat, wherever the screen is by then.
        defer {
            replyingConversationId = nil
            if chat == conversationId {
                persistMessages()
            } else if let held = offscreenReply, held.id == chat {
                persist(held.messages, as: chat)
                offscreenReply = nil
            }
        }

        // Build the data context once and prepend it to the FIRST user turn we send. We send the
        // full running history so follow-ups stay coherent; the context only needs to ride the
        // earliest user message.
        // Include the user's data ONLY with explicit consent; otherwise send a note instead of numbers.
        // The data summary (or, without consent, a note instead of numbers). It travels in the SYSTEM
        // instructions for this request, beside the current time, never inside the wearer's messages:
        // see `requestSystemPrompt`.
        let context = dataConsent ? await buildFullContext() : noConsentNote
        // K13: if the conversation overflows the sliding window, summarize the dropped middle so
        // the model retains context continuity. Best-effort; failure degrades to the old gap.
        if chat == conversationId { await summarizeDroppedMiddleIfNeeded(key: key) }
        // The history of the reply's own chat (the wearer may have moved during the awaits above).
        let history = chat == conversationId ? messages : (offscreenReply?.id == chat ? offscreenReply?.messages ?? [] : [])
        // As written: the data context and the clock go in the system instructions
        // (`requestSystemPrompt`), never into these turns.
        let wire: [(role: ChatMessage.Role, content: String)] = windowedMessages(history).map { ($0.role, $0.text) }

        // K11: If a chart image is pending and the provider is Gemini, attach it to the last
        // user turn as inline_data. Non-Gemini providers can't accept images, so the image is
        // silently dropped (the text question still goes through). Cleared after consumption.
        let imageBase64 = pendingChartImage
        pendingChartImage = nil

        // K1: Stream the reply. Append a placeholder assistant message, then mutate its text as
        // chunks arrive by replacing the last element in `messages`. The transcript re-renders on
        // each update (SwiftUI binds to `messages`). On error mid-stream, keep the partial text and
        // append a "(stream interrupted)" marker — never a crash.
        let placeholder = ChatMessage(role: .assistant, text: "")
        if chat == conversationId { appendMessage(placeholder) } else { editChat(chat) { $0.append(placeholder) } }
        var accumulated = ""
        // Set the reply's text by its id, in its own chat, wherever the screen is; nil removes it.
        func setReply(_ text: String?) {
            editChat(chat) { list in
                guard let i = list.lastIndex(where: { $0.id == placeholder.id }) else { return }
                if let text { list[i] = ChatMessage(id: placeholder.id, role: .assistant, text: text) }
                else { list.remove(at: i) }
            }
        }
        // What is kept when the reply stops early: the text so far (marked unless the wearer pressed
        // Stop), or nothing if no text arrived.
        func keepPartial(stopped: Bool) {
            let partial = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
            setReply(partial.isEmpty ? nil : stopped ? partial : partial + "\n\n*(stream interrupted)*")
        }

        do {
            try await streamProvider(key: key, messages: wire, context: context, onDemand: true,
                                     inlineImage: imageBase64, attachment: attachment) { delta in
                accumulated += delta
                setReply(accumulated)
            }
            // Finalize: trim whitespace. If the stream produced nothing, show "(no reply)".
            let clean = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
            setReply(clean.isEmpty ? "(no reply)" : clean)
        } catch let e as AICoachError {
            // Mid-stream error: keep the partial text + an interrupted marker (PRD K1 acceptance).
            if Task.isCancelled { keepPartial(stopped: true); return }
            keepPartial(stopped: false)
            // The error is shown only on the reply's own chat.
            guard chat == conversationId else { return }
            errorText = e.errorDescription
            // Typed, never text-matched: the message is localized and the case is not.
            if case .badKey = e { keyRejected = true } else { keyRejected = false }
            handleSignInRequired(e)
        } catch {
            if Task.isCancelled || error is CancellationError { keepPartial(stopped: true); return }
            keepPartial(stopped: false)
            guard chat == conversationId else { return }
            errorText = AICoachError.network(error.localizedDescription).errorDescription
            keyRejected = false
        }
    }

    /// Proactively generate "Today's brief" the first time the Coach opens, readiness + a training
    /// prescription + one recovery tip, without the user typing. Requires a key + data consent.
    /// K1: streams the brief the same way `send` does.
    func startBriefIfNeeded() async {
        guard isConfigured, dataConsent, messages.isEmpty, replyingConversationId == nil else { return }
        // The reply flag goes up BEFORE the credential await (a ChatGPT token may refresh there), so a
        // second call arriving during that await sees it and backs off instead of starting a second brief.
        replyingConversationId = conversationId
        defer { replyingConversationId = nil; persistMessages() }
        guard let key = await credential(silent: true), messages.isEmpty else { return }
        errorText = nil

        let context = await buildFullContext()
        let wire: [(role: ChatMessage.Role, content: String)] = [(.user, Self.briefInstruction)]

        let prefix = "Today's brief\n\n"
        let placeholder = ChatMessage(role: .assistant, text: prefix)
        appendMessage(placeholder)
        var accumulated = ""

        do {
            try await streamProvider(key: key, messages: wire, context: context) { delta in
                accumulated += delta
                if let lastIdx = self.messages.indices.last,
                   self.messages[lastIdx].role == .assistant {
                    self.messages[lastIdx] = ChatMessage(
                        id: placeholder.id, role: .assistant, text: prefix + accumulated
                    )
                }
            }
            let clean = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty {
                if let lastIdx = messages.indices.last, messages[lastIdx].role == .assistant {
                    messages.remove(at: lastIdx)
                }
            } else if let lastIdx = messages.indices.last, messages[lastIdx].role == .assistant {
                messages[lastIdx] = ChatMessage(id: placeholder.id, role: .assistant, text: prefix + clean)
            }
        } catch let e as AICoachError {
            let partial = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
            if partial.isEmpty {
                if let lastIdx = messages.indices.last, messages[lastIdx].role == .assistant {
                    messages.remove(at: lastIdx)
                }
            } else if let lastIdx = messages.indices.last, messages[lastIdx].role == .assistant {
                messages[lastIdx] = ChatMessage(
                    id: placeholder.id, role: .assistant,
                    text: prefix + partial + "\n\n*(stream interrupted)*"
                )
            }
            errorText = e.errorDescription
            // Typed, never text-matched: the message is localized and the case is not.
            if case .badKey = e { keyRejected = true } else { keyRejected = false }
            handleSignInRequired(e)
        } catch {
            let partial = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
            if partial.isEmpty {
                if let lastIdx = messages.indices.last, messages[lastIdx].role == .assistant {
                    messages.remove(at: lastIdx)
                }
            } else if let lastIdx = messages.indices.last, messages[lastIdx].role == .assistant {
                messages[lastIdx] = ChatMessage(
                    id: placeholder.id, role: .assistant,
                    text: prefix + partial + "\n\n*(stream interrupted)*"
                )
            }
            errorText = AICoachError.network(error.localizedDescription).errorDescription
            keyRejected = false
        }
    }

    /// K5: The brief instruction shared by the interactive `startBriefIfNeeded()` (streamed into the
    /// chat) and the headless `generateBrief()` below (used by the scheduled morning-brief notification).
    /// Kept in one place so the two paths never drift.
    private static let briefInstruction = """
    Based on the data above, give me TODAY'S coaching brief in three short parts: \
    (1) my readiness in one line, citing charge, HRV and rest; \
    (2) exactly what training to do today and what to avoid; \
    (3) one specific thing to improve my charge. Be punchy and motivating.
    """

    /// K5: Generate today's coaching brief WITHOUT touching the visible chat transcript. Used by the
    /// scheduled morning-brief notification (`CoachBriefScheduler`), which can run with no Coach screen
    /// open and must never append to (or duplicate into) `messages`. Non-streaming (a background/BGTask
    /// context has no UI to stream into). Returns nil when not configured/consented, on any network
    /// failure, or when the reply is empty — the caller treats nil as "brief unavailable"; never throws.
    func generateBrief() async -> String? {
        // Same master-switch gate as `send`, because this entry has NO UI at all: it is what the scheduler
        // calls, and a caller that skipped the scheduler's own gate would otherwise reach a provider with
        // the AI switched off.
        guard CoachBriefScheduler.coachMasterEnabled else { return nil }
        guard isConfigured, dataConsent, let key = await credential(silent: true) else { return nil }
        let context = await buildFullContext()
        let wire: [(role: ChatMessage.Role, content: String)] = [(.user, Self.briefInstruction)]
        guard let reply = try? await callProvider(key: key, messages: wire, context: context) else { return nil }
        let clean = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    /// Full data context = the metrics summary + recent workouts (+ an OPT-IN on-device-signals summary
    /// when the second consent is on). Used when the user has granted data access.
    func buildFullContext() async -> String {
        var ctx = buildContext()
        ctx += "\n\n" + (await recentWorkoutsBlock())
        // Derived stress: a single Baevsky Stress Index summary line over today's R-R, computed the same
        // way StressView does. Gated here under `dataConsent` (the caller only reaches buildFullContext()
        // with consent on), so it rides the SAME consent + text-only channel as the HRV/RHR summary, a
        // derived number, never raw R-R egress. Omitted when there aren't enough clean beats yet.
        if let line = await stressIndexLine() { ctx += "\n\n" + line }
        if includeOnDeviceSignals {
            let block = await onDeviceSignalsBlock()
            if !block.isEmpty { ctx += "\n\n" + block }
        }
        return ctx
    }

    /// The device's current local time for the coach context, from the shared pure formatter so it is the
    /// same text Android sends. Kotlin twin: `AiCoach.clockLine`.
    nonisolated static func clockLine(now: Date = Date(), zone: TimeZone = .current) -> String {
        CoachClock.nowLine(epochSeconds: Int(now.timeIntervalSince1970), zoneId: zone.identifier,
                           offsetSeconds: zone.secondsFromGMT(for: now))
    }

    /// One derived stress line for the coach context: the Baevsky Stress Index over TODAY's R-R, read
    /// via the same device-aware repository R-R union as `StressView`,
    /// then summarised to a single number with `StressIndex.stressIndex(rr:)`. Returns nil when the
    /// store is unavailable or there are too few clean beats (the histogram needs >= 20), so the line is
    /// simply absent, never a fabricated value. Summary-only: the raw R-R never leaves the device.
    func stressIndexLine() async -> String? {
        let cal = Calendar.current
        let from = Int(cal.startOfDay(for: Date()).timeIntervalSince1970)
        let to = Int(Date().timeIntervalSince1970)
        let rr = await repo.rrIntervals(from: from, to: to, limit: 200_000)
        guard let si = StressIndex.stressIndex(rr: rr) else { return nil }
        return Self.stressIndexSummary(si: si)
    }

    /// Pure formatter for the derived stress line, kept separate so it is unit-testable without a store.
    /// One summary number, labelled, with a plain-English note that it's an autonomic-balance proxy.
    static func stressIndexSummary(si: Double) -> String {
        "Stress (SI): \(Int(si.rounded())) (Baevsky Stress Index over today's R-R; higher means more sympathetic / under load; an autonomic-balance proxy, not a clinical figure)."
    }

    /// A SUMMARY-ONLY block of the new on-device signals, the user's strongest n-of-1 correlations
    /// (lag-aware EffectRanker) and a one-line roll-up of their Lab Book markers. Plain sentences, never
    /// raw readings: this rides the same text channel as the metrics summary, so the no-raw-egress posture
    /// holds. Gated by the caller on the second opt-in; returns "" when there's nothing worth adding.
    func onDeviceSignalsBlock() async -> String {
        var lines: [String] = []

        // 1. Strongest behaviour→outcome associations (EffectRanker over the journal × Charge).
        let entries = await repo.journalEntries()
        // Yes days and NO days, kept apart. A day with no journal row for the question lands in
        // neither, so an unanswered day is never counted as a No (BehaviorInsights.effect).
        var byBehaviour: [String: Set<String>] = [:]
        var controls: [String: Set<String>] = [:]
        for e in entries {
            if e.answeredYes { byBehaviour[e.question, default: []].insert(e.day) }
            else { controls[e.question, default: []].insert(e.day) }
        }
        if !byBehaviour.isEmpty {
            let outcomeByDay = Dictionary(
                repo.days.compactMap { d in d.recovery.map { (d.day, $0) } },
                uniquingKeysWith: { _, last in last })
            let ranked = EffectRanker.rank(behaviors: byBehaviour, controls: controls,
                                           outcomeByDay: outcomeByDay, outcome: "Charge")
                .filter { $0.effect.significant }
                .prefix(3)
            if !ranked.isEmpty {
                lines.append("STRONGEST PERSONAL PATTERNS (the user's own data — association, not cause):")
                for r in ranked { lines.append("  • " + r.sentence()) }
            }
        }

        // 2. Lab Book markers roll-up (count + latest of a few, never the full history).
        if let store = await repo.storeHandle() {
            var markerSummaries: [String] = []
            for category in LabMarkerCategory.allCases {
                let rows = (try? await store.labMarkers(deviceId: repo.deviceId, category: category.rawValue)) ?? []
                let byKey = Dictionary(grouping: rows, by: { $0.markerKey })
                for (key, kRows) in byKey {
                    guard let latest = kRows.sorted(by: { $0.takenAt < $1.takenAt }).last else { continue }
                    let name = MarkerCatalog.definition(for: key)?.displayName ?? key
                    let value = latest.value.map { "\(LabBookFormat.value($0, key: key)) \(latest.unit)" } ?? latest.valueText ?? "—"
                    markerSummaries.append("\(name) \(value)")
                }
            }
            if !markerSummaries.isEmpty {
                lines.append("")
                lines.append("LAB BOOK (the user's own logged health numbers — not medical advice; do not interpret as clinical findings):")
                lines.append("  " + markerSummaries.prefix(8).joined(separator: ", "))
            }
        }

        return lines.joined(separator: "\n")
    }

    /// Dispatch to the user's chosen provider client.
    /// `context` nil sends the coach's instructions alone (the history summariser needs no data or clock).
    private func callProvider(key: String,
                              messages: [(role: ChatMessage.Role, content: String)],
                              context: String? = nil) async throws -> String {
        try await provider.client.send(
            key: key,
            model: model,
            systemPrompt: requestSystemPrompt(context: context),
            messages: messages,
            session: session
        )
    }

    /// The system instructions for one request. With a `context`, the coach's instructions are followed
    /// by the per-reply context: the device's current time and the data summary (or no-consent note),
    /// built fresh for this request. This is how the model learns the time and the data, the way chat
    /// apps put the current date in their system prompt. The conversation itself is sent exactly as it
    /// happened: nothing is spliced into the wearer's messages, so a changed time or a fresh score never
    /// looks to the model like a contradiction with its own earlier replies. Kotlin twin: the
    /// `CoachClock.systemPrompt` call in `AiCoach.chat` / `chatStream`.
    private func requestSystemPrompt(context: String?) -> String {
        guard let context else { return systemPrompt }
        return CoachClock.systemPrompt(base: systemPrompt, clockLine: Self.clockLine(), context: context)
    }

    /// Answers the coach tools on the device. `context` is the data summary already built for this turn
    /// (or the no-consent note, so a model that asks without consent is told so rather than given
    /// numbers). Kotlin twin: the tool lambda in `AiCoach.chatStream`.
    nonisolated static func toolHandler(context: String) -> ChatGPTClient.ToolHandler {
        { name, _ in
            switch name {
            case ChatGPTPlan.toolTimeName: return clockLine()
            case ChatGPTPlan.toolDataName: return context
            default: return "Unknown tool: \(name)."
            }
        }
    }

    /// K1: Dispatch to the user's chosen provider client's streaming method. The default
    /// `AIProviderClient.stream` falls back to `send` + a single delta, so providers without
    /// streaming still work. K11: when an inline image is present, dispatches to
    /// `streamWithImage` instead (Gemini overrides it; others ignore the image).
    ///
    /// `onDemand` (a chat turn): where the provider supports tools (ChatGPT today), the time and the data
    /// are NOT sent up front. The model is offered `get_current_time` and `get_health_data`, answered here
    /// on the device, so they leave the phone only when a question needs them. Other providers, and the
    /// brief (which always needs the data), get them in the system instructions as before.
    private func streamProvider(key: String,
                                messages: [(role: ChatMessage.Role, content: String)],
                                context: String? = nil,
                                onDemand: Bool = false,
                                inlineImage: String? = nil,
                                attachment: CoachAttachment? = nil,
                                onDelta: (String) -> Void) async throws {
        if onDemand, provider == .chatGPT, let context {
            let client = ChatGPTClient(tools: Self.toolHandler(context: context), attachment: attachment)
            try await client.stream(key: key, model: model,
                                    systemPrompt: systemPrompt + "\n\n" + ChatGPTPlan.toolInstructions,
                                    messages: messages, session: session, onDelta: onDelta)
            return
        }
        // Elsewhere an attached image goes the inline-image way (Gemini), and a text file is added to
        // the question it was sent with. `send` has already refused what the provider cannot read.
        var messages = messages
        var inlineImage = inlineImage
        if let attachment {
            switch attachment.kind {
            case .image:
                inlineImage = attachment.payload
            case .text:
                if let i = messages.lastIndex(where: { $0.role == .user }) {
                    messages[i].content += "\n\n" + attachment.inlineText
                }
            case .pdf:
                break
            }
        }
        try await provider.client.streamWithImage(
            key: key,
            model: model,
            systemPrompt: requestSystemPrompt(context: context),
            messages: messages,
            inlineImage: inlineImage,
            session: session,
            onDelta: onDelta
        )
    }

    /// Sliding window over the chat: the FIRST user turn (the opening question) plus the most
    /// recent `maxHistoryMessages`, dropping the middle. Sending the whole growing history crowds out the
    /// reply on small-context local servers (Ollama defaults to a 2048-token window, the Custom
    /// provider's main use case) and balloons token cost/latency on cloud providers. (parity with Android)
    /// True when a transcript last written on `lastEpochDay` should be retired before a question asked
    /// on `todayEpochDay` — i.e. the conversation crossed into a new local day.
    ///
    /// STRICTLY forward (`>`, never `!=`): a clock that moves BACKWARDS — the user flying west, a
    /// timezone change, an NTP correction — must not wipe a conversation they are in the middle of.
    /// Only real elapsed days retire a transcript. A nil `lastEpochDay` (nothing sent yet) is never
    /// stale. Kotlin twin: `CoachViewModel.isStaleConversation`.
    ///
    /// `nonisolated` because it is a pure function of its arguments. AICoachEngine is @MainActor, so
    /// without this the rule inherits that isolation and cannot be called from a synchronous test —
    /// which is exactly how the first attempt at this twin failed to compile. Isolating a function
    /// that touches no state buys nothing and costs its testability.
    nonisolated static func isStaleConversation(lastEpochDay: Int?, todayEpochDay: Int) -> Bool {
        guard let lastEpochDay else { return false }
        return todayEpochDay > lastEpochDay
    }

    /// Days since the epoch in the LOCAL calendar. Kotlin computes the same value with
    /// `LocalDate.now().toEpochDay()`.
    ///
    /// Counted with calendar day arithmetic from `startOfDay`, not by dividing an interval by 86,400:
    /// a day is not always 86,400 seconds (DST), and the rule only needs a value that increments
    /// exactly once per local midnight and orders correctly. Injectable so the tests never depend on
    /// the machine's clock or zone.
    nonisolated static func localEpochDay(_ date: Date = Date(), calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: date)
        let epoch = Date(timeIntervalSince1970: 0)
        return calendar.dateComponents([.day], from: epoch, to: start).day ?? 0
    }

    ///
    /// K13: when the middle is dropped, a one-line summary of the dropped turns is prepended to the
    /// first user turn so the model retains context continuity (instead of seeing a gap). The summary
    /// is generated via the same provider, with a short prompt; on failure it degrades to the old
    /// behaviour (no summary, just the windowed set).
    private static let maxHistoryMessages = 10
    /// K13: the cached summary of the dropped middle, regenerated when the dropped set changes.
    private var droppedSummary: String?
    private var droppedSummaryKey: [String] = []

    private func windowedMessages() -> [ChatMessage] {
        windowedMessages(messages)
    }

    /// The window over `messages`, a given chat's history.
    private func windowedMessages(_ messages: [ChatMessage]) -> [ChatMessage] {
        guard messages.count > Self.maxHistoryMessages + 1,
              let firstUser = messages.firstIndex(where: { $0.role == .user }) else { return messages }
        let recentStart = messages.count - Self.maxHistoryMessages
        // If the first user turn already falls inside the recent window, that window covers it.
        if firstUser >= recentStart { return Array(messages.suffix(Self.maxHistoryMessages)) }
        // K13: inject the summary of the dropped middle by prepending it to the first user turn,
        // so the model sees continuity instead of a gap. We don't use a separate system message
        // because the Role enum only has .user/.assistant (providers map those to API roles).
        var windowed = [messages[firstUser]]
        if let summary = droppedSummary {
            let first = windowed[0]
            windowed[0] = ChatMessage(id: first.id, role: first.role, text: "\(summary)\n\n---\n\n\(first.text)")
        }
        windowed.append(contentsOf: messages[recentStart...])
        return windowed
    }

    /// K13: When the conversation overflows the sliding window, summarize the dropped middle turns
    /// into a single system message. Called before each send when the window would drop messages.
    /// Best-effort: on any failure, leaves `droppedSummary` nil (the old gap behaviour).
    private func summarizeDroppedMiddleIfNeeded(key: String) async {
        guard messages.count > Self.maxHistoryMessages + 1,
              let firstUser = messages.firstIndex(where: { $0.role == .user }) else { return }
        let recentStart = messages.count - Self.maxHistoryMessages
        guard firstUser < recentStart else { return }

        // The dropped middle is messages[firstUser+1 ..< recentStart]. Cache on its identity so we
        // don't re-summarize the same set on every send.
        let dropped = Array(messages[(firstUser + 1)..<recentStart])
        let keySignature = dropped.map { "\($0.role.rawValue):\($0.text)" }
        guard droppedSummaryKey != keySignature else { return }
        droppedSummaryKey = keySignature

        // Build a compact transcript of the dropped turns for the summarizer.
        let transcript = dropped.map { m in
            "\(m.role == .user ? "User" : "Coach"): \(m.text)"
        }.joined(separator: "\n")

        let summaryPrompt = """
        Summarize the following conversation in 2-3 sentences, preserving the key advice and \
        any specific numbers or recommendations. This summary will be shown to you as context \
        for the ongoing conversation.\n\n\(transcript)
        """
        let wire: [(role: ChatMessage.Role, content: String)] = [
            (.user, "You are a concise summarizer. Summarize the conversation in 2-3 sentences.\n\n\(summaryPrompt)"),
        ]
        if let summary = try? await callProvider(key: key, messages: wire) {
            droppedSummary = "Summary of earlier conversation: \(summary.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
    }


    // MARK: - Context builder

    /// Build a compact plain-text summary of the user's recent data: last ~14 days of
    /// recovery/strain/sleep-hours/HRV/restingHR where present, plus 30-day averages, plus a few
    /// recent workouts. Kept well under ~1500 tokens. If there's no data, it says so.
    func buildContext() -> String {
        let days = repo.days // oldest → newest
        var lines: [String] = ["USER BIOMETRIC SUMMARY (the user's own wearable data):"]

        guard !days.isEmpty else {
            return """
            USER BIOMETRIC SUMMARY:
            No wearable data is available yet. Acknowledge this and give general, encouraging guidance \
            while inviting the user to sync their device so future advice can reference real numbers.
            """
        }

        // Last ~14 days, newest first for readability.
        let recent = Array(days.suffix(14)).reversed()
        lines.append("")
        lines.append("Recent days (newest first) — charge(0-100), effort(0-100), rest/sleep(h), "
                     + "deep/REM/light(h), eff(%), HRV(ms), RHR(bpm). A dash means NOT MEASURED, not zero:")
        for d in recent {
            lines.append("  " + dayLine(d))
        }

        // 30-day averages.
        let last30 = Array(days.suffix(30))
        lines.append("")
        lines.append("30-day averages:")
        lines.append("  charge: \(avgInt(last30.compactMap { $0.recovery }))"
                     + ", effort: \(avgOne(last30.compactMap { $0.strain }))"
                     + ", sleep: \(avgSleepHours(last30))h"
                     + ", HRV: \(avgInt(last30.compactMap { $0.avgHrv })) ms"
                     + ", RHR: \(avgInt(last30.compactMap { $0.restingHr.map(Double.init) })) bpm")
        // Additional vitals when present (#124, the coach used to see only recovery/strain/sleep/HRV/RHR).
        lines.append("  SpO2: \(avgInt(last30.compactMap { $0.spo2Pct }))%"
                     + ", respiration: \(avgOne(last30.compactMap { $0.respRateBpm }))/min"
                     + ", skin-temp deviation: \(avgOne(last30.compactMap { $0.skinTempDevC }))°C"
                     + ", steps: \(avgInt(last30.compactMap { $0.steps.map(Double.init) }))/day"
                     + ", active energy: \(avgInt(last30.compactMap { $0.activeKcalEst }))kcal/day")

        return lines.joined(separator: "\n")
    }

    /// Append recent workouts to an existing context string. Async (workouts are read from the store),
    /// so callers that want workouts in the context can await this and feed the result to `send`'s
    /// flow via the chat, kept separate so `buildContext()` stays synchronous per the spec.
    func recentWorkoutsBlock(limit: Int = 6) async -> String {
        let rows = await repo.workoutRows(days: 30) // newest first
        guard !rows.isEmpty else { return "Recent workouts: none recorded in the last 30 days." }
        let bodySystem = UnitSystem(
            rawValue: UserDefaults.standard.string(forKey: UnitPrefs.systemKey) ?? "") ?? .metric
        let distanceSystem = UnitPrefs.resolveDistance(
            system: bodySystem,
            override: UserDefaults.standard.string(forKey: UnitPrefs.distanceSystemKey) ?? "")
        var lines = ["Recent workouts (newest first):"]
        for w in rows.prefix(limit) {
            var parts = ["  \(dateString(w.startTs)) \(w.sport)"]
            if let dur = w.durationS { parts.append("\(Int((dur / 60).rounded())) min") }
            if let s = w.strain { parts.append("effort \(String(format: "%.1f", s))") }
            if let hr = w.avgHr { parts.append("avg HR \(hr)") }
            if let kcal = w.energyKcal { parts.append("\(Int(kcal.rounded())) kcal") }
            if let dist = w.distanceM {
                parts.append(UnitFormatter.distanceFromMeters(dist, system: distanceSystem))
            }
            lines.append(parts.joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Formatting helpers

    /// `internal`, not private, so `AICoachSleepContextTests` can assert the emitted line directly.
    /// Swift's `buildContext()` takes no arguments (it reads the repo), unlike the Kotlin twin which is
    /// handed the day list — so without this the formatter has no seam and the Swift half of a change
    /// with fifteen Kotlin tests would ship untested.
    func dayLine(_ d: DailyMetric) -> String {
        var parts: [String] = [d.day + ":"]
        parts.append("charge " + (d.recovery.map { "\(Int($0.rounded()))" } ?? "—"))
        parts.append("effort " + (d.strain.map { String(format: "%.1f", $0) } ?? "—"))
        parts.append("rest " + (d.totalSleepMin.map { String(format: "%.1fh", $0 / 60) } ?? "—"))
        // The stage breakdown and efficiency, which the coach could not see at all: a user asked why it
        // said it had no access to sleep stages, and it was answering honestly — `rest 7.8h` was every
        // word it got about a night. These four sit on the SAME DailyMetric the line already reads, so
        // nothing new is plumbed; they were simply never included. (#124 widened this context once
        // before, for the same reason.)
        //
        // Always emitted, "—" when absent, like every other field here. A night with no staging then
        // says so rather than going quiet, which matters more than line length: the alternative — only
        // appending stages when present — gives the model a schema that changes shape between days and
        // invites it to read a missing field as a zero.
        parts.append("deep " + hoursOrDash(d.deepMin))
        parts.append("REM " + hoursOrDash(d.remMin))
        parts.append("light " + hoursOrDash(d.lightMin))
        parts.append("eff " + efficiencyPercentOrDash(d.efficiency))
        parts.append("HRV " + (d.avgHrv.map { "\(Int($0.rounded()))ms" } ?? "—"))
        parts.append("RHR " + (d.restingHr.map { "\($0)bpm" } ?? "—"))
        return parts.joined(separator: ", ")
    }

    /// Minutes as "1.4h", or "—" when the night has no value. Matches the `rest` field's format so a
    /// stage total and the total it is part of read on the same scale.
    private func hoursOrDash(_ minutes: Double?) -> String {
        minutes.map { String(format: "%.1fh", $0 / 60) } ?? "—"
    }

    /// Efficiency as a percentage, NORMALISING the stored value first.
    ///
    /// `DailyMetric.efficiency` is not reliably a 0–1 fraction: it "arrives as % on some import paths",
    /// which `SleepView` and `StagesCard` each guard against inline with this same `> 1.5` test. A bare
    /// `* 100` would therefore hand the coach "eff 9400%" for an imported night — and a model given a
    /// nonsense number reasons about it confidently rather than ignoring it.
    ///
    /// 1.5 rather than 1.0 because a genuine fraction can exceed 1.0 only by floating-point noise, while
    /// a genuine percentage is 30–100 and nowhere near the threshold. Android's two copies of this guard
    /// split at 1.0 instead, which is a pre-existing divergence and not this change's to settle.
    func efficiencyPercentOrDash(_ raw: Double?) -> String {
        guard var e = raw, e > 0 else { return "—" }
        if e > 1.5 { e /= 100 }
        guard e > 0, e <= 1 else { return "—" }
        return "\(Int((e * 100).rounded()))%"
    }

    private func avgOne(_ xs: [Double]) -> String {
        guard !xs.isEmpty else { return "—" }
        return String(format: "%.1f", xs.reduce(0, +) / Double(xs.count))
    }

    private func avgInt(_ xs: [Double]) -> String {
        guard !xs.isEmpty else { return "—" }
        return "\(Int((xs.reduce(0, +) / Double(xs.count)).rounded()))"
    }

    private func avgSleepHours(_ days: [DailyMetric]) -> String {
        let mins = days.compactMap { $0.totalSleepMin }
        guard !mins.isEmpty else { return "—" }
        return String(format: "%.1f", (mins.reduce(0, +) / Double(mins.count)) / 60)
    }

    private func dateString(_ ts: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }
}
