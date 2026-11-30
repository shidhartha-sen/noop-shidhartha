import Foundation
import CryptoKit
import Network
import Security
import AuthenticationServices
import StrandAnalytics
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - Sign in with ChatGPT (plan usage) — the app half
//
// The coach's ChatGPT provider runs on the wearer's own ChatGPT plan rather than a pasted API key.
// Sign-in is OAuth 2.0 authorization code + PKCE in a system browser sheet, with the redirect landing
// on a short-lived HTTP listener bound to 127.0.0.1 inside this app (OpenAI's documented redirect for
// native apps). The pure rules — URLs, form bodies, callback parsing, token parsing, error codes — live
// in `StrandAnalytics.ChatGPTPlan`, byte-twinned with Android; this file owns only what needs a
// platform: the browser, the socket, the Keychain, and the HTTP calls.
//
// Nothing here runs until the wearer taps "Sign in with ChatGPT", and nothing talks to anyone but
// auth.openai.com (sign-in, refresh, sign-out) and api.openai.com (the coach's own requests). No NOOP
// server is involved at any point.

/// What one stored ChatGPT sign-in holds. Kept as one Keychain item, never in UserDefaults.
struct ChatGPTCredentials: Codable, Equatable {
    var clientId: String
    var accessToken: String
    var refreshToken: String
    /// Epoch seconds.
    var expiresAt: Int
    /// The account's stable id (`sub`), used only to tell two sign-ins apart.
    var accountId: String
    /// Shown as "Signed in as …". Optional: the ID token may not carry it.
    var email: String?
}

/// Owns the stored sign-in and serializes token refresh (refresh tokens rotate, so two refreshes in
/// flight for one session would burn it).
actor ChatGPTSession {
    static let shared = ChatGPTSession()

    // Keychain item for the credentials.
    private static let service = "com.noop.aicoach.chatgpt"
    private static let account = "session"
    // Not secrets: the issued public client id (reused for every later sign-in, as the docs require) and
    // the per-install host id. UserDefaults so a sign-out does not throw away the registration.
    static let clientIdKey = "ai.chatgpt.clientId"
    static let hostUUIDKey = "ai.chatgpt.hostUUID"
    /// The signed-in account's email, mirrored outside the Keychain only for display. Cleared on sign-out.
    static let emailKey = "ai.chatgpt.email"

    private var refreshTask: Task<ChatGPTCredentials, Error>?
    private let http: URLSession

    init(http: URLSession = .shared) {
        self.http = http
    }

    // MARK: Read state

    /// Whether a sign-in is stored. Static and synchronous (static members are not actor-isolated) so
    /// SwiftUI gating can read it.
    static var isSignedIn: Bool { readCredentials() != nil }

    static var signedInEmail: String? { UserDefaults.standard.string(forKey: emailKey) }

    /// The per-install host id OpenAI asks for: generated once, never derived from the wearer.
    static var hostId: String {
        if let saved = UserDefaults.standard.string(forKey: hostUUIDKey), !saved.isEmpty {
            return ChatGPTPlan.hostId(uuid: saved)
        }
        let fresh = UUID().uuidString
        UserDefaults.standard.set(fresh, forKey: hostUUIDKey)
        return ChatGPTPlan.hostId(uuid: fresh)
    }

    /// A non-expired access token, refreshing first when it is close to expiry. Throws
    /// `.signInRequired` when there is no sign-in or the session is dead.
    func validAccessToken() async throws -> String {
        guard let creds = Self.readCredentials() else { throw AICoachError.signInRequired }
        let now = Int(Date().timeIntervalSince1970)
        if !ChatGPTPlan.needsRefresh(expiresAt: creds.expiresAt, now: now) { return creds.accessToken }
        return try await refreshed().accessToken
    }

    /// Mark the stored access token as expired, so the next request refreshes it first. Used when a
    /// request comes back 401: one refresh is the honest retry, and a dead session then signs out.
    func invalidateAccessToken() {
        guard var creds = Self.readCredentials() else { return }
        creds.expiresAt = 0
        _ = Self.writeCredentials(creds)
    }

    // MARK: Refresh

    private func refreshed() async throws -> ChatGPTCredentials {
        if let running = refreshTask { return try await running.value }
        let task = Task { () throws -> ChatGPTCredentials in
            guard let creds = Self.readCredentials() else { throw AICoachError.signInRequired }
            var req = URLRequest(url: URL(string: ChatGPTPlan.tokenEndpoint)!)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data(ChatGPTPlan.refreshBody(clientId: creds.clientId,
                                                        refreshToken: creds.refreshToken).utf8)
            let (data, status) = try await Self.post(req, session: http)
            let body = String(decoding: data, as: UTF8.self)
            guard (200...299).contains(status), let tokens = ChatGPTPlan.parseTokenResponse(body) else {
                if let err = ChatGPTPlan.oauthError(body), ChatGPTPlan.isDeadSession(oauthError: err) {
                    Self.deleteCredentials()
                    throw AICoachError.signInRequired
                }
                throw AICoachError.planUnavailable(ChatGPTPlan.errorMessage(body))
            }
            var next = creds
            next.accessToken = tokens.accessToken
            if let rotated = tokens.refreshToken { next.refreshToken = rotated }
            next.expiresAt = Int(Date().timeIntervalSince1970) + tokens.expiresIn
            guard Self.writeCredentials(next) else { throw AICoachError.keySaveFailed }
            return next
        }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    // MARK: Sign in

    /// Run the whole browser sign-in and store the result. Throws `AICoachError` with a message the
    /// setup card can show; a cancel throws `.signInCancelled`.
    @MainActor
    func signIn() async throws -> ChatGPTCredentials {
        let savedClientId = UserDefaults.standard.string(forKey: Self.clientIdKey)
        let verifier = Self.randomURLSafe(bytes: 32)
        let challenge = ChatGPTPlan.base64URLEncode(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomURLSafe(bytes: 24)
        let nonce = Self.randomURLSafe(bytes: 24)

        let listener = LoopbackCallbackListener()
        let port = try await listener.start(preferredPort: UInt16(ChatGPTPlan.preferredPort))
        defer { listener.stop() }
        let redirect = ChatGPTPlan.redirectURI(port: Int(port))
        let url = ChatGPTPlan.authorizeURL(issuedClientId: savedClientId, redirectURI: redirect,
                                           codeChallenge: challenge, state: state, nonce: nonce,
                                           hostId: Self.hostId)
        guard let authURL = URL(string: url) else { throw AICoachError.signInFailed("") }

        let browser = BrowserSheet()
        browser.open(authURL) { listener.cancel() }
        defer { browser.close() }

        let callback = try await listener.waitForCallback(expectedState: state)
        guard case let .success(code, returnedClientId) = callback else {
            if case .denied(let error) = callback, error == "access_denied" { throw AICoachError.signInCancelled }
            throw AICoachError.signInFailed("")
        }
        guard let clientId = ChatGPTPlan.resolveClientId(saved: savedClientId, returned: returnedClientId) else {
            throw AICoachError.signInFailed("The sign-in came back for a different app registration.")
        }

        var req = URLRequest(url: URL(string: ChatGPTPlan.tokenEndpoint)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(ChatGPTPlan.codeExchangeBody(clientId: clientId, code: code,
                                                         codeVerifier: verifier, redirectURI: redirect).utf8)
        let (data, status) = try await Self.post(req, session: .shared)
        let body = String(decoding: data, as: UTF8.self)
        guard (200...299).contains(status), let tokens = ChatGPTPlan.parseTokenResponse(body),
              let refresh = tokens.refreshToken else {
            throw AICoachError.signInFailed(ChatGPTPlan.errorMessage(body))
        }
        guard ChatGPTPlan.grantsPlanUsage(scope: tokens.scope) else { throw AICoachError.planNotEligible("") }

        let now = Int(Date().timeIntervalSince1970)
        var accountId = ""
        var email: String?
        if let idToken = tokens.idToken, let claims = ChatGPTPlan.idClaims(idToken) {
            guard ChatGPTPlan.idTokenValid(claims, clientId: clientId, nonce: nonce, now: now) else {
                throw AICoachError.signInFailed("The sign-in response did not match this attempt.")
            }
            accountId = claims.sub
            email = claims.email
        }

        let creds = ChatGPTCredentials(clientId: clientId, accessToken: tokens.accessToken,
                                       refreshToken: refresh, expiresAt: now + tokens.expiresIn,
                                       accountId: accountId, email: email)
        guard Self.writeCredentials(creds) else { throw AICoachError.keySaveFailed }
        UserDefaults.standard.set(clientId, forKey: Self.clientIdKey)
        if let email { UserDefaults.standard.set(email, forKey: Self.emailKey) }
        else { UserDefaults.standard.removeObject(forKey: Self.emailKey) }
        return creds
    }

    // MARK: Sign out

    /// Forget the sign-in locally right away, then revoke the refresh token at OpenAI best-effort (the
    /// revocation endpoint comes from the discovery document, as the docs ask). A failed revoke never
    /// leaves the credentials on the device.
    func signOut() async {
        guard let creds = Self.forgetLocally() else { return }
        await revoke(creds)
    }

    /// The synchronous half of sign-out: drop the stored session now, so the very next view update
    /// already shows the sign-in card. Returns what was stored, for `revoke`.
    @discardableResult
    static func forgetLocally() -> ChatGPTCredentials? {
        let creds = readCredentials()
        deleteCredentials()
        UserDefaults.standard.removeObject(forKey: emailKey)
        return creds
    }

    /// Revoke a forgotten session's refresh token at OpenAI. Best-effort: an empty 200 is success, and
    /// a failure changes nothing on the device, which has already forgotten it.
    func revoke(_ creds: ChatGPTCredentials) async {
        guard let endpoint = await revocationEndpoint() else { return }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(ChatGPTPlan.revokeBody(clientId: creds.clientId,
                                                   refreshToken: creds.refreshToken).utf8)
        _ = try? await Self.post(req, session: http)
    }

    private func revocationEndpoint() async -> URL? {
        guard let url = URL(string: ChatGPTPlan.discoveryEndpoint),
              let (data, _) = try? await http.data(from: url),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let s = obj["revocation_endpoint"] as? String, s.hasPrefix("https://") else { return nil }
        return URL(string: s)
    }

    // MARK: Helpers

    private static func post(_ req: URLRequest, session: URLSession) async throws -> (Data, Int) {
        do {
            let (data, response) = try await session.data(for: req)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw AICoachError.network(error.localizedDescription)
        }
    }

    private static func randomURLSafe(bytes count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        if SecRandomCopyBytes(kSecRandomDefault, count, &bytes) != errSecSuccess {
            // SecRandom failing is not expected; fall back to the system generator rather than a
            // predictable value.
            var rng = SystemRandomNumberGenerator()
            for i in bytes.indices { bytes[i] = UInt8.random(in: .min ... .max, using: &rng) }
        }
        return ChatGPTPlan.base64URLEncode(Data(bytes))
    }

    // MARK: Keychain

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func readCredentials() -> ChatGPTCredentials? {
        var query = baseQuery
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(ChatGPTCredentials.self, from: data)
    }

    @discardableResult
    static func writeCredentials(_ creds: ChatGPTCredentials) -> Bool {
        guard let data = try? JSONEncoder().encode(creds) else { return false }
        SecItemDelete(baseQuery as CFDictionary)
        var attrs = baseQuery
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
    }

    static func deleteCredentials() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

// MARK: - Loopback listener

/// A one-shot HTTP listener on 127.0.0.1 that waits for the OAuth redirect. It answers every request
/// with a small page, ignores anything that is not the callback path (a favicon probe), and resolves on
/// the first callback carrying this attempt's `state`. Loopback only: it never binds a routable address.
final class LoopbackCallbackListener: @unchecked Sendable {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "noop.chatgpt.loopback")
    private var continuation: CheckedContinuation<ChatGPTPlan.Callback, Error>?
    private var expectedState = ""
    private var finished = false

    /// Bind, preferring `preferredPort` and falling back to any free port. Returns the bound port.
    func start(preferredPort: UInt16) async throws -> UInt16 {
        if let port = try? await bind(NWEndpoint.Port(rawValue: preferredPort) ?? .any) { return port }
        return try await bind(.any)
    }

    private func bind(_ port: NWEndpoint.Port) async throws -> UInt16 {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        let l = try NWListener(using: params)
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            let once = ResumeOnce()
            l.stateUpdateHandler = { [weak l] state in
                guard !once.done else { return }
                switch state {
                case .ready:
                    once.done = true
                    cont.resume(returning: l?.port?.rawValue ?? 0)
                case .failed(let error), .waiting(let error):
                    // `.waiting` is how a busy port shows up; the caller falls back to any free port.
                    once.done = true
                    l?.cancel()
                    cont.resume(throwing: error)
                default:
                    break
                }
            }
            l.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
            self.listener = l
            l.start(queue: queue)
        }
    }

    func waitForCallback(expectedState: String) async throws -> ChatGPTPlan.Callback {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                if self.finished { cont.resume(throwing: AICoachError.signInCancelled); return }
                self.expectedState = expectedState
                self.continuation = cont
            }
        }
    }

    /// The wearer closed the browser sheet without finishing.
    func cancel() {
        queue.async { self.finish(.failure(AICoachError.signInCancelled)) }
    }

    func stop() {
        queue.async {
            self.finish(.failure(AICoachError.signInCancelled))
            self.listener?.cancel()
            self.listener = nil
        }
    }

    private func finish(_ result: Result<ChatGPTPlan.Callback, Error>) {
        guard !finished else { return }
        finished = true
        continuation?.resume(with: result)
        continuation = nil
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, _, _ in
            guard let self else { conn.cancel(); return }
            let text = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            let firstLine = text.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
            let result = ChatGPTPlan.requestTarget(fromRequestLine: firstLine)
                .map { ChatGPTPlan.parseCallback(requestTarget: $0, expectedState: self.expectedState) }
                ?? .notCallback
            let page: String
            switch result {
            case .notCallback:
                self.respond(conn, status: "404 Not Found", body: "")
                return
            case .stateMismatch:
                // A stale tab from an earlier attempt. Not ours; keep waiting for the real one.
                page = Self.page(title: "Sign-in expired", line: "Start the sign-in again from NOOP.")
            case .denied:
                page = Self.page(title: "Sign-in cancelled", line: "You can close this window and return to NOOP.")
                self.finish(.success(result))
            case .success:
                page = Self.page(title: "Signed in", line: "You can close this window and return to NOOP.")
                self.finish(.success(result))
            }
            self.respond(conn, status: "200 OK", body: page)
        }
    }

    private func respond(_ conn: NWConnection, status: String, body: String) {
        let bytes = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(bytes.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in conn.cancel() })
    }

    private static func page(title: String, line: String) -> String {
        "<!doctype html><meta charset=utf-8><meta name=viewport content=\"width=device-width\">"
            + "<title>NOOP</title><body style=\"font-family:-apple-system,system-ui,sans-serif;"
            + "text-align:center;padding:48px 16px\"><h2>\(title)</h2><p>\(line)</p></body>"
    }
}

/// A flag the listener's state handler flips once; a class so a Sendable closure can hold it. Only
/// ever touched on the listener's own serial queue.
private final class ResumeOnce: @unchecked Sendable {
    var done = false
}

// MARK: - Browser sheet

/// The system browser sheet. `ASWebAuthenticationSession` shares the wearer's browser sign-in (so an
/// existing ChatGPT login carries over) and keeps the password out of this app entirely. It is given no
/// callback scheme: the redirect goes to the loopback listener, which then closes the sheet.
@MainActor
final class BrowserSheet: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func open(_ url: URL, onUserCancel: @escaping () -> Void) {
        let s = ASWebAuthenticationSession(url: url, callbackURLScheme: nil) { _, error in
            if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                onUserCancel()
            }
        }
        s.presentationContextProvider = self
        s.prefersEphemeralWebBrowserSession = false
        session = s
        if !s.start() { onUserCancel() }
    }

    func close() {
        session?.cancel()
        session = nil
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            #if canImport(AppKit)
            return NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
            #else
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
            #endif
        }
    }
}
