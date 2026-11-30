import XCTest
@testable import StrandAnalytics

/// Byte-identity pin for the ChatGPT-plan sign-in helpers. `transcript()` runs every helper over a
/// spread of inputs; the Android twin `com.noop.analytics.ChatGptPlanTest` runs the same cases and pins
/// the SAME expected text, which was produced by compiling this Swift source standalone
/// (`swiftc ChatGPTPlan.swift main.swift`) and pasting its stdout. A change to either side that moves a
/// byte fails here or there.
final class ChatGPTPlanTests: XCTestCase {

    func testTranscriptMatchesPinnedOracle() {
        XCTAssertEqual(Self.transcript(), Self.expected)
    }

    func testFirstSignInRegistersAsDynamicClientWithNameHint() {
        let url = ChatGPTPlan.authorizeURL(issuedClientId: nil, redirectURI: ChatGPTPlan.redirectURI(port: 1455),
                                           codeChallenge: "c", state: "s", nonce: "n", hostId: "h")
        XCTAssertTrue(url.contains("client_id=dynamic_agent_client"))
        XCTAssertTrue(url.hasSuffix("&agent_name_hint=NOOP"))
    }

    func testReauthorizationReusesIssuedIdAndDropsNameHint() {
        let url = ChatGPTPlan.authorizeURL(issuedClientId: "oaiapp_x", redirectURI: ChatGPTPlan.redirectURI(port: 1455),
                                           codeChallenge: "c", state: "s", nonce: "n", hostId: "h")
        XCTAssertTrue(url.contains("client_id=oaiapp_x"))
        XCTAssertFalse(url.contains("agent_name_hint"))
    }

    func testOnlyCompletedIsSuccess() {
        XCTAssertEqual(ChatGPTPlan.streamEvent("{\"type\":\"response.completed\"}"), .completed)
        XCTAssertEqual(ChatGPTPlan.streamEvent("{\"type\":\"response.in_progress\"}"), .other)
    }

    func testCallbackForAnotherAttemptIsNeverExchanged() {
        XCTAssertEqual(ChatGPTPlan.parseCallback(requestTarget: "/auth/callback?code=a&state=other",
                                                 expectedState: "mine"), .stateMismatch)
    }

    func testDifferentReturnedClientIdIsRejected() {
        XCTAssertNil(ChatGPTPlan.resolveClientId(saved: "oaiapp_a", returned: "oaiapp_b"))
    }

    static func transcript() -> String {
        var out: [String] = []
        for s in ["abc-._~XYZ019", "a b+c&d=e/f?g", "héllo ☃", "", "openid profile email"] {
            out.append("enc|\(ChatGPTPlan.formEncode(s))")
        }
        for s in ["a%20b+c", "%E2%98%83", "%zz%4", "100%", "x%2Fy"] {
            out.append("dec|\(ChatGPTPlan.percentDecode(s))")
        }
        out.append("redir|\(ChatGPTPlan.redirectURI(port: 1455))")
        out.append("host|\(ChatGPTPlan.hostId(uuid: "3F2504E0-4F89-41D3-9A0C-0305E82C3301"))")
        out.append("auth1|" + ChatGPTPlan.authorizeURL(issuedClientId: nil, redirectURI: "http://127.0.0.1:1455/auth/callback",
            codeChallenge: "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", state: "st/1", nonce: "n+1",
            hostId: "urn:uuid:3f2504e0-4f89-41d3-9a0c-0305e82c3301"))
        out.append("auth2|" + ChatGPTPlan.authorizeURL(issuedClientId: "oaiapp_abc", redirectURI: "http://127.0.0.1:50123/auth/callback",
            codeChallenge: "cc", state: "s", nonce: "n", hostId: "urn:uuid:x"))
        out.append("code|" + ChatGPTPlan.codeExchangeBody(clientId: "oaiapp_abc", code: "c/d+e", codeVerifier: "v_1-2.3~",
            redirectURI: "http://127.0.0.1:1455/auth/callback"))
        out.append("refresh|" + ChatGPTPlan.refreshBody(clientId: "oaiapp_abc", refreshToken: "rt=1"))
        out.append("revoke|" + ChatGPTPlan.revokeBody(clientId: "oaiapp_abc", refreshToken: "rt=1"))
        for line in ["GET /auth/callback?code=x HTTP/1.1\r\n", "POST /auth/callback HTTP/1.1", "GET", "  GET   /favicon.ico   HTTP/1.1 "] {
            out.append("target|\(ChatGPTPlan.requestTarget(fromRequestLine: line) ?? "nil")")
        }
        let cbs = [
            "/auth/callback?code=abc%2F1&state=s1&client_id=oaiapp_9",
            "/auth/callback?code=abc&state=s1",
            "/auth/callback?code=abc&state=s1&client_id=",
            "/auth/callback?error=access_denied&state=s1",
            "/auth/callback?code=abc&state=s2",
            "/auth/callback?state=s1",
            "/favicon.ico",
            "/auth/callbackx?code=a&state=s1",
            "/auth/callback?state=s1&state=s2&code=z",
            "/auth/callback",
        ]
        for t in cbs {
            let r: String
            switch ChatGPTPlan.parseCallback(requestTarget: t, expectedState: "s1") {
            case let .success(code, cid): r = "success:\(code):\(cid ?? "nil")"
            case let .denied(e): r = "denied:\(e)"
            case .stateMismatch: r = "stateMismatch"
            case .notCallback: r = "notCallback"
            }
            out.append("cb|\(r)")
        }
        for (s, rr) in [(nil, nil), (nil, "b"), ("a", nil), ("a", "a"), ("a", "b")] as [(String?, String?)] {
            out.append("cid|\(ChatGPTPlan.resolveClientId(saved: s, returned: rr) ?? "nil")")
        }
        for j in ["{\"access_token\":\"at\",\"refresh_token\":\"rt\",\"id_token\":\"it\",\"expires_in\":3600,\"scope\":\"openid chatgpt.tokens.use.direct\"}",
                  "{\"access_token\":\"at\"}", "{\"access_token\":\"\"}", "nope",
                  "{\"access_token\":\"at\",\"refresh_token\":\"\",\"expires_in\":120.0}"] {
            if let t = ChatGPTPlan.parseTokenResponse(j) {
                out.append("tok|\(t.accessToken)|\(t.refreshToken ?? "nil")|\(t.idToken ?? "nil")|\(t.expiresIn)|\(t.scope)")
            } else { out.append("tok|nil") }
        }
        for s in ["openid chatgpt.tokens.use.direct", "chatgpt.tokens.use", "", "chatgpt.tokens.use.directx offline_access"] {
            out.append("grant|\(ChatGPTPlan.grantsPlanUsage(scope: s))")
        }
        for (e, n) in [(1000, 879), (1000, 880), (1000, 2000), (0, 0)] {
            out.append("fresh|\(ChatGPTPlan.needsRefresh(expiresAt: e, now: n))")
        }
        for j in ["{\"error\":\"invalid_grant\"}", "{\"error\":{\"code\":\"refresh_token_reused\"}}", "{\"detail\":\"x\"}", "{}", "x"] {
            out.append("oerr|\(ChatGPTPlan.oauthError(j) ?? "nil")")
        }
        for c in ["invalid_grant", "refresh_token_reused", "invalid_client", "server_error", "temporarily_unavailable"] {
            out.append("dead|\(ChatGPTPlan.isDeadSession(oauthError: c))")
        }
        // header.payload.sig with payload {"iss":"https://auth.openai.com","aud":["oaiapp_abc"],"sub":"user-1","email":"a@b.c","nonce":"n1","exp":2000000000}
        let payload = ChatGPTPlan.base64URLEncode(Data("{\"iss\":\"https://auth.openai.com\",\"aud\":[\"oaiapp_abc\"],\"sub\":\"user-1\",\"email\":\"a@b.c\",\"nonce\":\"n1\",\"exp\":2000000000}".utf8))
        out.append("b64|\(payload)")
        let payload2 = ChatGPTPlan.base64URLEncode(Data("{\"iss\":\"https://auth.openai.com/\",\"aud\":\"oaiapp_abc\",\"sub\":\"u?>2\",\"exp\":5}".utf8))
        out.append("b64|\(payload2)")
        for jwt in ["h.\(payload).s", "h.\(payload2).s", "h.e30.s", "nodots", "h.!!!.s"] {
            if let c = ChatGPTPlan.idClaims(jwt) {
                out.append("id|\(c.iss)|\(c.aud.joined(separator: ","))|\(c.sub)|\(c.email ?? "nil")|\(c.nonce ?? "nil")|\(c.exp)")
                out.append("idok|\(ChatGPTPlan.idTokenValid(c, clientId: "oaiapp_abc", nonce: "n1", now: 1000))")
            } else { out.append("id|nil") }
        }
        for j in ["{\"models\":[{\"slug\":\"gpt-a\",\"visibility\":\"list\"},{\"slug\":\"gpt-h\",\"visibility\":\"hide\"},{\"slug\":\"gpt-b\",\"visibility\":\"list\"},{\"slug\":\"gpt-a\",\"visibility\":\"list\"},{\"visibility\":\"list\"}]}",
                  "{\"data\":[{\"id\":\"m1\"},{\"id\":\"m2\"},{\"id\":\"m1\"}]}", "{}", "[]"] {
            out.append("models|\(ChatGPTPlan.parseModels(j).joined(separator: ","))")
        }
        let evs = [
            "{\"type\":\"response.output_text.delta\",\"delta\":\"Hel\"}",
            "{\"type\":\"response.output_text.delta\",\"delta\":\"\"}",
            "{\"type\":\"response.completed\",\"response\":{}}",
            "{\"type\":\"response.failed\",\"response\":{\"error\":{\"code\":\"subscription_sharing_usage_limit_exceeded\",\"message\":\"Limit\"}}}",
            "{\"type\":\"response.failed\",\"response\":{}}",
            "{\"type\":\"error\",\"code\":\"c1\",\"message\":\"m1\"}",
            "{\"type\":\"error\",\"error\":{\"code\":\"c2\",\"message\":\"m2\"}}",
            "{\"type\":\"response.incomplete\",\"response\":{\"incomplete_details\":{\"reason\":\"max_output_tokens\"}}}",
            "{\"type\":\"response.created\"}",
            "{\"type\":\"response.output_item.done\",\"item\":{\"type\":\"function_call\",\"call_id\":\"call_1\",\"name\":\"get_current_time\",\"arguments\":\"{}\"}}",
            "{\"type\":\"response.output_item.done\",\"item\":{\"type\":\"message\"}}",
            "[DONE]",
        ]
        for e in evs {
            let r: String
            switch ChatGPTPlan.streamEvent(e) {
            case .delta(let d): r = "delta:\(d)"
            case .completed: r = "completed"
            case let .failed(c, m): r = "failed:\(c):\(m)"
            case .incomplete(let x): r = "incomplete:\(x)"
            case let .functionCall(c, n, a): r = "call:\(c):\(n):\(a)"
            case .other: r = "other"
            }
            out.append("ev|\(r)")
        }
        let codes: [(String?, Int)] = [("subscription_sharing_usage_limit_exceeded", 429), ("subscription_sharing_usage_unavailable", 503),
            ("subscription_sharing_user_unavailable", 0), ("subscription_sharing_user_not_eligible", 403), ("subscription_sharing_route_not_supported", 403),
            ("chatpass_v2_scope_not_authorized", 403), ("chatpass_v2_invalid_authorization_context", 403), ("subscription_sharing_unsupported_capability", 400),
            ("subscription_sharing_invalid_user", 401), (nil, 401), (nil, 403), (nil, 429), (nil, 500), (nil, 503), (nil, 400), ("weird", 0)]
        for (c, s) in codes { out.append("cls|\(ChatGPTPlan.classify(code: c, status: s).rawValue)") }
        for j in ["{\"error\":{\"code\":\"x1\",\"message\":\"msg\"}}", "{\"code\":\"x2\"}", "{\"detail\":\"Unauthorized\"}", "{\"error\":{\"code\":\"\"}}", "bad"] {
            out.append("ecode|\(ChatGPTPlan.errorCode(j) ?? "nil")|\(ChatGPTPlan.errorMessage(j))")
        }
        return out.joined(separator: "\n")
    }

    static let expected = """
enc|abc-._~XYZ019
enc|a%20b%2Bc%26d%3De%2Ff%3Fg
enc|h%C3%A9llo%20%E2%98%83
enc|
enc|openid%20profile%20email
dec|a b c
dec|☃
dec|%zz%4
dec|100%
dec|x/y
redir|http://127.0.0.1:1455/auth/callback
host|urn:uuid:3f2504e0-4f89-41d3-9a0c-0305e82c3301
auth1|https://auth.openai.com/api/accounts/authorize?response_type=code&client_id=dynamic_agent_client&redirect_uri=http%3A%2F%2F127.0.0.1%3A1455%2Fauth%2Fcallback&scope=openid%20profile%20email%20offline_access%20resource.invoke%20chatgpt.tokens.use.direct&resource=https%3A%2F%2Fapi.openai.com%2Fv1&code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&code_challenge_method=S256&state=st%2F1&nonce=n%2B1&ext_agent_host_id=urn%3Auuid%3A3f2504e0-4f89-41d3-9a0c-0305e82c3301&agent_name_hint=NOOP
auth2|https://auth.openai.com/api/accounts/authorize?response_type=code&client_id=oaiapp_abc&redirect_uri=http%3A%2F%2F127.0.0.1%3A50123%2Fauth%2Fcallback&scope=openid%20profile%20email%20offline_access%20resource.invoke%20chatgpt.tokens.use.direct&resource=https%3A%2F%2Fapi.openai.com%2Fv1&code_challenge=cc&code_challenge_method=S256&state=s&nonce=n&ext_agent_host_id=urn%3Auuid%3Ax
code|grant_type=authorization_code&client_id=oaiapp_abc&code=c%2Fd%2Be&code_verifier=v_1-2.3~&redirect_uri=http%3A%2F%2F127.0.0.1%3A1455%2Fauth%2Fcallback&resource=https%3A%2F%2Fapi.openai.com%2Fv1
refresh|grant_type=refresh_token&client_id=oaiapp_abc&refresh_token=rt%3D1&resource=https%3A%2F%2Fapi.openai.com%2Fv1
revoke|token=rt%3D1&token_type_hint=refresh_token&client_id=oaiapp_abc
target|/auth/callback?code=x
target|nil
target|nil
target|/favicon.ico
cb|success:abc/1:oaiapp_9
cb|success:abc:nil
cb|success:abc:nil
cb|denied:access_denied
cb|stateMismatch
cb|denied:missing_code
cb|notCallback
cb|notCallback
cb|success:z:nil
cb|stateMismatch
cid|nil
cid|b
cid|a
cid|a
cid|nil
tok|at|rt|it|3600|openid chatgpt.tokens.use.direct
tok|at|nil|nil|3600|
tok|nil
tok|nil
tok|at|nil|nil|120|
grant|true
grant|false
grant|false
grant|false
fresh|false
fresh|true
fresh|true
fresh|true
oerr|invalid_grant
oerr|refresh_token_reused
oerr|nil
oerr|nil
oerr|nil
dead|true
dead|true
dead|true
dead|false
dead|false
b64|eyJpc3MiOiJodHRwczovL2F1dGgub3BlbmFpLmNvbSIsImF1ZCI6WyJvYWlhcHBfYWJjIl0sInN1YiI6InVzZXItMSIsImVtYWlsIjoiYUBiLmMiLCJub25jZSI6Im4xIiwiZXhwIjoyMDAwMDAwMDAwfQ
b64|eyJpc3MiOiJodHRwczovL2F1dGgub3BlbmFpLmNvbS8iLCJhdWQiOiJvYWlhcHBfYWJjIiwic3ViIjoidT8-MiIsImV4cCI6NX0
id|https://auth.openai.com|oaiapp_abc|user-1|a@b.c|n1|2000000000
idok|true
id|https://auth.openai.com/|oaiapp_abc|u?>2|nil|nil|5
idok|false
id|nil
id|nil
id|nil
models|gpt-a,gpt-b
models|m1,m2
models|
models|
ev|delta:Hel
ev|other
ev|completed
ev|failed:subscription_sharing_usage_limit_exceeded:Limit
ev|failed:unknown_error:
ev|failed:c1:m1
ev|failed:c2:m2
ev|incomplete:max_output_tokens
ev|other
ev|call:call_1:get_current_time:{}
ev|other
ev|other
cls|planLimit
cls|temporarilyUnavailable
cls|temporarilyUnavailable
cls|notEligible
cls|notEligible
cls|notEligible
cls|notEligible
cls|unsupported
cls|signInAgain
cls|signInAgain
cls|notEligible
cls|planLimit
cls|temporarilyUnavailable
cls|temporarilyUnavailable
cls|other
cls|other
ecode|x1|msg
ecode|x2|
ecode|nil|Unauthorized
ecode|nil|
ecode|nil|
"""
}
