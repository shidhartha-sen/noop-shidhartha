import Foundation

// ChatGPTPlan.swift — the pure half of "Sign in with ChatGPT" for the AI Coach.
//
// The coach can run on the wearer's own ChatGPT plan instead of a pasted API key: the wearer signs in
// with ChatGPT in the system browser (OAuth 2.0 authorization code + PKCE, a loopback redirect), NOOP
// registers itself once as a dynamic client, and coach requests go to OpenAI's public Responses API with
// the resulting access token. There is still no NOOP server anywhere in this: the browser, OpenAI's
// authorization server, and this device are the only parties, exactly like the bring-your-own-key path.
//
// Everything here is a pure function of its arguments (no network, no clock, no storage) so it builds
// and tests on Linux and is byte-identical to the Android twin `com.noop.analytics.ChatGptPlan`. The app
// layer owns the browser, the loopback listener, the Keychain, and the HTTP calls.
//
// Source of the protocol facts: OpenAI's "ChatGPT plan usage for open-source apps" developer docs
// (developers.openai.com/siwc/token-sharing-open-source), read 2026-11-30.

/// Pure helpers for the ChatGPT-plan sign-in and Responses-API stream. Byte-twin of Android
/// `com.noop.analytics.ChatGptPlan`.
public enum ChatGPTPlan {

    // MARK: - Endpoints and fixed values

    public static let issuer = "https://auth.openai.com"
    public static let authorizeEndpoint = "https://auth.openai.com/api/accounts/authorize"
    public static let tokenEndpoint = "https://auth.openai.com/api/accounts/oauth/token"
    public static let discoveryEndpoint = "https://auth.openai.com/.well-known/openid-configuration"
    /// The API audience the plan grant is for. Sent on the authorize request, the code exchange, and
    /// every refresh.
    public static let resource = "https://api.openai.com/v1"
    public static let responsesEndpoint = "https://api.openai.com/v1/responses"
    public static let modelsEndpoint = "https://api.openai.com/v1/models"
    /// Where the wearer sets this app's weekly cap, and where a plan-limit error sends them.
    public static let usageSettingsURL = "https://chatgpt.com/settings/usage"
    /// The registration client id. Used ONLY on the first authorize; the callback then returns the
    /// issued `oaiapp_…` id, which is what every later request uses.
    public static let dynamicClientId = "dynamic_agent_client"
    /// The scope that actually enables plan usage. A valid ID token alone does not.
    public static let planScope = "chatgpt.tokens.use.direct"
    public static let scopes = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
    /// The name shown on the consent screen and in ChatGPT's connected-apps list.
    public static let agentName = "NOOP"
    public static let callbackPath = "/auth/callback"
    /// The docs' example port. Any free port works; only the port may change between sign-ins.
    public static let preferredPort = 1455

    /// The loopback redirect. `127.0.0.1`, never `localhost`, and the scheme, host and path never change.
    public static func redirectURI(port: Int) -> String {
        "http://127.0.0.1:\(port)\(callbackPath)"
    }

    // MARK: - Form / query encoding

    /// Percent-encode for a query string or an `application/x-www-form-urlencoded` body: RFC 3986
    /// unreserved characters (`A-Z a-z 0-9 - . _ ~`) pass through, every other UTF-8 byte becomes
    /// `%XX` in upper-case hex. One rule for both platforms, so the bytes on the wire match.
    public static func formEncode(_ s: String) -> String {
        var out = ""
        for byte in s.utf8 {
            switch byte {
            case 0x41...0x5A, 0x61...0x7A, 0x30...0x39, 0x2D, 0x2E, 0x5F, 0x7E:
                out.append(Character(UnicodeScalar(byte)))
            default:
                out += String(format: "%%%02X", byte)
            }
        }
        return out
    }

    /// `k=v&k=v`, in the order given, each side encoded with `formEncode`.
    public static func formBody(_ pairs: [(String, String)]) -> String {
        pairs.map { formEncode($0.0) + "=" + formEncode($0.1) }.joined(separator: "&")
    }

    /// Decode `%XX` escapes and `+` (as a space) from a query component. Malformed escapes are kept
    /// literally rather than dropped.
    public static func percentDecode(_ s: String) -> String {
        var bytes: [UInt8] = []
        let src = Array(s.utf8)
        var i = 0
        while i < src.count {
            let c = src[i]
            if c == 0x2B {   // '+'
                bytes.append(0x20)
                i += 1
            } else if c == 0x25, i + 2 < src.count,
                      let hi = hexValue(src[i + 1]), let lo = hexValue(src[i + 2]) {
                bytes.append(hi << 4 | lo)
                i += 3
            } else {
                bytes.append(c)
                i += 1
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func hexValue(_ b: UInt8) -> UInt8? {
        switch b {
        case 0x30...0x39: return b - 0x30
        case 0x41...0x46: return b - 0x41 + 10
        case 0x61...0x66: return b - 0x61 + 10
        default: return nil
        }
    }

    // MARK: - Authorize request

    /// The browser URL for one sign-in attempt.
    ///
    /// `issuedClientId` nil means first registration: the request goes out as `dynamic_agent_client`
    /// with `agent_name_hint`. A saved issued id means reauthorization: that id, and no name hint. The
    /// host id is the same opaque per-install id either way. `state`, `nonce` and the PKCE pair must be
    /// fresh for every attempt (the caller generates them).
    public static func authorizeURL(issuedClientId: String?,
                                    redirectURI: String,
                                    codeChallenge: String,
                                    state: String,
                                    nonce: String,
                                    hostId: String) -> String {
        var pairs: [(String, String)] = [
            ("response_type", "code"),
            ("client_id", issuedClientId ?? dynamicClientId),
            ("redirect_uri", redirectURI),
            ("scope", scopes),
            ("resource", resource),
            ("code_challenge", codeChallenge),
            ("code_challenge_method", "S256"),
            ("state", state),
            ("nonce", nonce),
            ("ext_agent_host_id", hostId),
        ]
        if issuedClientId == nil { pairs.append(("agent_name_hint", agentName)) }
        return authorizeEndpoint + "?" + formBody(pairs)
    }

    /// The opaque per-install host id the docs ask for, from a UUID the caller generated once and saved:
    /// `urn:uuid:<lower-case uuid>`. It identifies this install to OpenAI, not the wearer, so it is never
    /// derived from an email, account id, or device serial.
    public static func hostId(uuid: String) -> String {
        "urn:uuid:" + uuid.lowercased()
    }

    // MARK: - Token endpoint bodies

    public static func codeExchangeBody(clientId: String, code: String, codeVerifier: String,
                                        redirectURI: String) -> String {
        formBody([
            ("grant_type", "authorization_code"),
            ("client_id", clientId),
            ("code", code),
            ("code_verifier", codeVerifier),
            ("redirect_uri", redirectURI),
            ("resource", resource),
        ])
    }

    /// Refresh tokens rotate, so the caller must never run two of these at once for one session.
    /// `scope` is omitted on purpose (the docs say so).
    public static func refreshBody(clientId: String, refreshToken: String) -> String {
        formBody([
            ("grant_type", "refresh_token"),
            ("client_id", clientId),
            ("refresh_token", refreshToken),
            ("resource", resource),
        ])
    }

    public static func revokeBody(clientId: String, refreshToken: String) -> String {
        formBody([
            ("token", refreshToken),
            ("token_type_hint", "refresh_token"),
            ("client_id", clientId),
        ])
    }

    // MARK: - Loopback callback

    /// What arrived on the loopback listener.
    public enum Callback: Equatable {
        /// The authorization code, plus the issued client id when this was a new registration.
        case success(code: String, clientId: String?)
        /// The wearer (or the server) declined; the OAuth `error` value, e.g. `access_denied`.
        case denied(String)
        /// A callback for a different attempt. Never exchanged.
        case stateMismatch
        /// Not our callback path at all (a favicon probe, a stray request). Keep listening.
        case notCallback
    }

    /// The request target (`/auth/callback?code=…`) from an HTTP request line
    /// (`GET /auth/callback?code=… HTTP/1.1`), or nil when the line is not a GET.
    public static func requestTarget(fromRequestLine line: String) -> String? {
        let parts = line.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2, parts[0] == "GET" else { return nil }
        return String(parts[1])
    }

    /// Classify a loopback request target against the attempt's `expectedState`.
    public static func parseCallback(requestTarget: String, expectedState: String) -> Callback {
        let pathEnd = requestTarget.firstIndex(of: "?") ?? requestTarget.endIndex
        guard requestTarget[..<pathEnd] == callbackPath else { return .notCallback }
        var params: [String: String] = [:]
        if pathEnd < requestTarget.endIndex {
            let query = requestTarget[requestTarget.index(after: pathEnd)...]
            for item in query.split(separator: "&", omittingEmptySubsequences: true) {
                let kv = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let k = percentDecode(String(kv[0]))
                let v = kv.count > 1 ? percentDecode(String(kv[1])) : ""
                if params[k] == nil { params[k] = v }   // first occurrence wins
            }
        }
        guard params["state"] == expectedState else { return .stateMismatch }
        if let error = params["error"], !error.isEmpty { return .denied(error) }
        guard let code = params["code"], !code.isEmpty else { return .denied("missing_code") }
        let clientId = params["client_id"].flatMap { $0.isEmpty ? nil : $0 }
        return .success(code: code, clientId: clientId)
    }

    /// Which client id to save after a callback, or nil when the callback must be rejected.
    ///
    /// A first registration must return an issued id. A reauthorization may omit it (keep the saved
    /// one), but if it names a DIFFERENT id than the saved one, the docs say to reject the result.
    public static func resolveClientId(saved: String?, returned: String?) -> String? {
        switch (saved, returned) {
        case (nil, nil): return nil
        case (nil, let r?): return r
        case (let s?, nil): return s
        case (let s?, let r?): return s == r ? s : nil
        }
    }

    // MARK: - Token response

    public struct TokenSet: Equatable {
        public let accessToken: String
        /// Nil on a refresh response that did not rotate it (keep the old one then).
        public let refreshToken: String?
        public let idToken: String?
        public let expiresIn: Int
        public let scope: String

        public init(accessToken: String, refreshToken: String?, idToken: String?, expiresIn: Int, scope: String) {
            self.accessToken = accessToken
            self.refreshToken = refreshToken
            self.idToken = idToken
            self.expiresIn = expiresIn
            self.scope = scope
        }
    }

    /// Parse a token-endpoint body. Nil when there is no access token. A missing `expires_in` falls
    /// back to the documented one hour.
    public static func parseTokenResponse(_ json: String) -> TokenSet? {
        guard let obj = jsonObject(json),
              let access = obj["access_token"] as? String, !access.isEmpty else { return nil }
        let refresh = (obj["refresh_token"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let id = (obj["id_token"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let expires = (obj["expires_in"] as? NSNumber)?.intValue ?? 3600
        let scope = obj["scope"] as? String ?? ""
        return TokenSet(accessToken: access, refreshToken: refresh, idToken: id,
                        expiresIn: expires, scope: scope)
    }

    /// True when the granted scope string includes the plan-usage scope.
    public static func grantsPlanUsage(scope: String) -> Bool {
        scope.split(separator: " ").contains { $0 == planScope }
    }

    /// Refresh this many seconds before the access token actually expires, so a request that starts
    /// just before expiry does not land just after it.
    public static let refreshMarginSeconds = 120

    /// Whether an access token that expires at `expiresAt` (epoch seconds) should be refreshed at `now`.
    public static func needsRefresh(expiresAt: Int, now: Int) -> Bool {
        now >= expiresAt - refreshMarginSeconds
    }

    /// The OAuth `error` value from a token-endpoint error body, or nil.
    public static func oauthError(_ json: String) -> String? {
        guard let obj = jsonObject(json) else { return nil }
        if let e = obj["error"] as? String, !e.isEmpty { return e }
        if let e = obj["error"] as? [String: Any], let c = e["code"] as? String, !c.isEmpty { return c }
        return nil
    }

    /// Refresh failures that mean the session is gone and only a new sign-in will fix it. Anything else
    /// (a network drop, a 5xx) keeps the saved session for a later retry.
    public static func isDeadSession(oauthError: String) -> Bool {
        [
            "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
            "refresh_token_invalidated", "refresh_token_reused", "invalid_client",
        ].contains(oauthError)
    }

    // MARK: - ID token

    /// The claims this app reads from the ID token.
    public struct IdClaims: Equatable {
        public let iss: String
        public let aud: [String]
        public let sub: String
        public let email: String?
        public let nonce: String?
        public let exp: Int

        public init(iss: String, aud: [String], sub: String, email: String?, nonce: String?, exp: Int) {
            self.iss = iss
            self.aud = aud
            self.sub = sub
            self.email = email
            self.nonce = nonce
            self.exp = exp
        }
    }

    /// Decode the payload segment of a JWT. Does NOT verify the signature: the token is only ever read
    /// straight from the token endpoint over TLS, which OpenID Connect Core §3.1.3.7 allows in place of
    /// a signature check, and the claims are used only to label the session and match the nonce.
    public static func idClaims(_ jwt: String) -> IdClaims? {
        let parts = jwt.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, let data = base64URLDecode(String(parts[1])),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let iss = obj["iss"] as? String,
              let sub = obj["sub"] as? String, !sub.isEmpty else { return nil }
        let aud: [String]
        if let a = obj["aud"] as? String { aud = [a] }
        else if let a = obj["aud"] as? [Any] { aud = a.compactMap { $0 as? String } }
        else { aud = [] }
        let exp = (obj["exp"] as? NSNumber)?.intValue ?? 0
        return IdClaims(iss: iss, aud: aud, sub: sub,
                        email: obj["email"] as? String, nonce: obj["nonce"] as? String, exp: exp)
    }

    /// The ID-token checks the docs ask for: issuer, audience against the issued client id, expiry,
    /// and the nonce saved for this attempt.
    public static func idTokenValid(_ c: IdClaims, clientId: String, nonce: String, now: Int) -> Bool {
        let issOK = c.iss == issuer || c.iss == issuer + "/"
        return issOK && c.aud.contains(clientId) && c.nonce == nonce && c.exp > now
    }

    /// Base64url without padding, as JWTs use. Nil on invalid input.
    public static func base64URLDecode(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return Data(base64Encoded: t)
    }

    /// Base64url without padding — the PKCE `code_challenge` encoding of a SHA-256 digest, and the
    /// encoding of the random verifier / state / nonce bytes.
    public static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: - Models

    /// The model slugs the signed-in account may use: `models[]` entries whose `visibility` is `list`,
    /// in the server's order, de-duplicated. Falls back to an OpenAI-style `data[].id` list so a shape
    /// change degrades to "more ids" rather than "no ids".
    public static func parseModels(_ json: String) -> [String] {
        guard let obj = jsonObject(json) else { return [] }
        var out: [String] = []
        if let models = obj["models"] as? [Any] {
            for case let m as [String: Any] in models {
                guard (m["visibility"] as? String) == "list",
                      let slug = m["slug"] as? String, !slug.isEmpty, !out.contains(slug) else { continue }
                out.append(slug)
            }
        } else if let data = obj["data"] as? [Any] {
            for case let m as [String: Any] in data {
                guard let id = m["id"] as? String, !id.isEmpty, !out.contains(id) else { continue }
                out.append(id)
            }
        }
        return out
    }

    // MARK: - Responses stream

    /// One parsed SSE `data:` payload from `POST /v1/responses` with `stream: true`.
    public enum StreamEvent: Equatable {
        /// A chunk of the reply text (`response.output_text.delta`).
        case delta(String)
        /// `response.completed` — the ONLY success signal. A stream that ends without it failed.
        case completed
        /// `response.failed` (or an `error` event), with the error code and message when given.
        case failed(code: String, message: String)
        /// `response.incomplete`, with the reason when given.
        case incomplete(String)
        /// A finished tool call (`response.output_item.done` carrying a `function_call` item): the coach
        /// runs it on the device and sends the result back in the next request.
        case functionCall(callId: String, name: String, arguments: String)
        /// Anything else (created, in_progress, output_item.added, …). Ignored.
        case other
    }

    public static func streamEvent(_ payload: String) -> StreamEvent {
        guard let obj = jsonObject(payload), let type = obj["type"] as? String else { return .other }
        switch type {
        case "response.output_text.delta":
            guard let d = obj["delta"] as? String, !d.isEmpty else { return .other }
            return .delta(d)
        case "response.completed":
            return .completed
        case "response.failed":
            let err = (obj["response"] as? [String: Any])?["error"] as? [String: Any]
            return .failed(code: (err?["code"] as? String) ?? "unknown_error",
                           message: (err?["message"] as? String) ?? "")
        case "error":
            let nested = obj["error"] as? [String: Any]
            let code = (obj["code"] as? String) ?? (nested?["code"] as? String) ?? "unknown_error"
            let message = (obj["message"] as? String) ?? (nested?["message"] as? String) ?? ""
            return .failed(code: code, message: message)
        case "response.incomplete":
            let details = (obj["response"] as? [String: Any])?["incomplete_details"] as? [String: Any]
            return .incomplete((details?["reason"] as? String) ?? "")
        case "response.output_item.done":
            guard let item = obj["item"] as? [String: Any], (item["type"] as? String) == "function_call",
                  let callId = item["call_id"] as? String, !callId.isEmpty,
                  let name = item["name"] as? String, !name.isEmpty else { return .other }
            return .functionCall(callId: callId, name: name, arguments: (item["arguments"] as? String) ?? "")
        default:
            return .other
        }
    }

    // MARK: - Coach tools
    //
    // Instead of sending the time and the wearer's data with every message, the coach offers the model
    // two tools and answers them on the device, so they leave the phone only when a question needs them.

    public static let toolTimeName = "get_current_time"
    public static let toolTimeDescription = "Returns the current local date, time and time zone on the user's device."
    public static let toolDataName = "get_health_data"
    public static let toolDataDescription = "Returns a summary of the user's recent wearable data (charge, rest, sleep, HRV, resting heart rate, stress and workouts), or a note if they have not allowed the coach to read it."
    /// Appended to the coach's instructions when the tools are offered.
    public static let toolInstructions = "You can look things up with two tools. Call get_current_time only when the answer depends on today's date or the time of day, and get_health_data only when it depends on the user's own metrics, sleep or workouts. Otherwise answer without them, and never mention calling them. Earlier replies in this conversation were written at their own times, with the data available then: if the time or the data has changed since, just use the new values, without pointing out, apologising for or correcting what an earlier reply said."

    // MARK: - Errors

    /// What the coach should do about a failed plan request.
    public enum ErrorKind: String, Equatable {
        /// The plan's (or this app's) usage limit is reached. Stop and link to usage settings; never
        /// guess a reset time.
        case planLimit
        /// Retry later with bounded backoff.
        case temporarilyUnavailable
        /// This account or route cannot use plan usage. Explain; do NOT loop back into sign-in.
        case notEligible
        /// The request asked for something plan usage does not support. Do not resend it unchanged.
        case unsupported
        /// The session was revoked. A new sign-in is the fix.
        case signInAgain
        case other
    }

    /// Classify by the documented error code first, then by HTTP status (0 when the failure arrived
    /// mid-stream with no status of its own).
    public static func classify(code: String?, status: Int) -> ErrorKind {
        switch code ?? "" {
        case "subscription_sharing_usage_limit_exceeded":
            return .planLimit
        case "subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable":
            return .temporarilyUnavailable
        case "subscription_sharing_user_not_eligible", "subscription_sharing_route_not_supported",
             "chatpass_v2_scope_not_authorized", "chatpass_v2_invalid_authorization_context":
            return .notEligible
        case "subscription_sharing_unsupported_capability":
            return .unsupported
        case "subscription_sharing_invalid_user":
            return .signInAgain
        default:
            break
        }
        switch status {
        case 401: return .signInAgain
        case 403: return .notEligible
        case 429: return .planLimit
        case 500...599: return .temporarilyUnavailable
        default: return .other
        }
    }

    /// The machine-readable `error.code` from an error body, or nil (a pre-stream `{"detail": …}`
    /// rejection is diagnostic text, not a code).
    public static func errorCode(_ json: String) -> String? {
        guard let obj = jsonObject(json) else { return nil }
        if let e = obj["error"] as? [String: Any], let c = e["code"] as? String, !c.isEmpty { return c }
        if let c = obj["code"] as? String, !c.isEmpty { return c }
        return nil
    }

    /// The human-readable message from an error body (`error.message`, else `detail`), or "".
    public static func errorMessage(_ json: String) -> String {
        guard let obj = jsonObject(json) else { return "" }
        if let e = obj["error"] as? [String: Any], let m = e["message"] as? String { return m }
        if let d = obj["detail"] as? String { return d }
        return ""
    }

    // MARK: - Private

    private static func jsonObject(_ s: String) -> [String: Any]? {
        guard let data = s.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
