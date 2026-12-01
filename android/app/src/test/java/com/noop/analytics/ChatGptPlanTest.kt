package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Byte-identity pin for the ChatGPT-plan sign-in helpers. [transcript] runs the same cases, in the same
 * order, as the Swift twin `ChatGPTPlanTests.transcript()`, and [EXPECTED] is that Swift code's stdout
 * (compiled standalone with `swiftc ChatGPTPlan.swift main.swift`), pasted verbatim. The Swift test pins
 * the same text, so a byte moved on either side fails on that side.
 */
class ChatGptPlanTest {

    @Test fun transcriptMatchesSwiftOracle() {
        assertEquals(EXPECTED, transcript())
    }

    @Test fun firstSignInRegistersAsDynamicClientWithNameHint() {
        val url = ChatGptPlan.authorizeUrl(null, ChatGptPlan.redirectUri(1455), "c", "s", "n", "h")
        assertTrue(url.contains("client_id=dynamic_agent_client"))
        assertTrue(url.endsWith("&agent_name_hint=NOOP"))
    }

    @Test fun reauthorizationReusesIssuedIdAndDropsNameHint() {
        val url = ChatGptPlan.authorizeUrl("oaiapp_x", ChatGptPlan.redirectUri(1455), "c", "s", "n", "h")
        assertTrue(url.contains("client_id=oaiapp_x"))
        assertFalse(url.contains("agent_name_hint"))
    }

    @Test fun onlyCompletedIsSuccess() {
        assertEquals(ChatGptPlan.StreamEvent.Completed, ChatGptPlan.streamEvent("{\"type\":\"response.completed\"}"))
        assertEquals(ChatGptPlan.StreamEvent.Other, ChatGptPlan.streamEvent("{\"type\":\"response.in_progress\"}"))
    }

    @Test fun callbackForAnotherAttemptIsNeverExchanged() {
        assertEquals(
            ChatGptPlan.Callback.StateMismatch,
            ChatGptPlan.parseCallback("/auth/callback?code=a&state=other", "mine"),
        )
    }

    @Test fun differentReturnedClientIdIsRejected() {
        assertNull(ChatGptPlan.resolveClientId("oaiapp_a", "oaiapp_b"))
    }

    private fun transcript(): String {
        val out = mutableListOf<String>()
        for (s in listOf("abc-._~XYZ019", "a b+c&d=e/f?g", "héllo ☃", "", "openid profile email")) {
            out.add("enc|" + ChatGptPlan.formEncode(s))
        }
        for (s in listOf("a%20b+c", "%E2%98%83", "%zz%4", "100%", "x%2Fy")) {
            out.add("dec|" + ChatGptPlan.percentDecode(s))
        }
        out.add("redir|" + ChatGptPlan.redirectUri(1455))
        out.add("host|" + ChatGptPlan.hostId("3F2504E0-4F89-41D3-9A0C-0305E82C3301"))
        out.add(
            "auth1|" + ChatGptPlan.authorizeUrl(
                null, "http://127.0.0.1:1455/auth/callback",
                "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "st/1", "n+1",
                "urn:uuid:3f2504e0-4f89-41d3-9a0c-0305e82c3301",
            )
        )
        out.add(
            "auth2|" + ChatGptPlan.authorizeUrl(
                "oaiapp_abc", "http://127.0.0.1:50123/auth/callback", "cc", "s", "n", "urn:uuid:x",
            )
        )
        out.add(
            "code|" + ChatGptPlan.codeExchangeBody(
                "oaiapp_abc", "c/d+e", "v_1-2.3~", "http://127.0.0.1:1455/auth/callback",
            )
        )
        out.add("refresh|" + ChatGptPlan.refreshBody("oaiapp_abc", "rt=1"))
        out.add("revoke|" + ChatGptPlan.revokeBody("oaiapp_abc", "rt=1"))
        for (line in listOf(
            "GET /auth/callback?code=x HTTP/1.1\r\n", "POST /auth/callback HTTP/1.1", "GET",
            "  GET   /favicon.ico   HTTP/1.1 ",
        )) {
            out.add("target|" + (ChatGptPlan.requestTarget(line) ?: "nil"))
        }
        val cbs = listOf(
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
        )
        for (t in cbs) {
            val r = when (val c = ChatGptPlan.parseCallback(t, "s1")) {
                is ChatGptPlan.Callback.Success -> "success:" + c.code + ":" + (c.clientId ?: "nil")
                is ChatGptPlan.Callback.Denied -> "denied:" + c.error
                ChatGptPlan.Callback.StateMismatch -> "stateMismatch"
                ChatGptPlan.Callback.NotCallback -> "notCallback"
            }
            out.add("cb|$r")
        }
        for ((s, rr) in listOf<Pair<String?, String?>>(null to null, null to "b", "a" to null, "a" to "a", "a" to "b")) {
            out.add("cid|" + (ChatGptPlan.resolveClientId(s, rr) ?: "nil"))
        }
        for (j in listOf(
            "{\"access_token\":\"at\",\"refresh_token\":\"rt\",\"id_token\":\"it\",\"expires_in\":3600,\"scope\":\"openid chatgpt.tokens.use.direct\"}",
            "{\"access_token\":\"at\"}", "{\"access_token\":\"\"}", "nope",
            "{\"access_token\":\"at\",\"refresh_token\":\"\",\"expires_in\":120.0}",
        )) {
            val t = ChatGptPlan.parseTokenResponse(j)
            if (t != null) {
                out.add("tok|" + t.accessToken + "|" + (t.refreshToken ?: "nil") + "|" + (t.idToken ?: "nil") +
                    "|" + t.expiresIn + "|" + t.scope)
            } else {
                out.add("tok|nil")
            }
        }
        for (s in listOf("openid chatgpt.tokens.use.direct", "chatgpt.tokens.use", "", "chatgpt.tokens.use.directx offline_access")) {
            out.add("grant|" + ChatGptPlan.grantsPlanUsage(s))
        }
        for ((e, n) in listOf(1000L to 879L, 1000L to 880L, 1000L to 2000L, 0L to 0L)) {
            out.add("fresh|" + ChatGptPlan.needsRefresh(e, n))
        }
        for (j in listOf("{\"error\":\"invalid_grant\"}", "{\"error\":{\"code\":\"refresh_token_reused\"}}", "{\"detail\":\"x\"}", "{}", "x")) {
            out.add("oerr|" + (ChatGptPlan.oauthError(j) ?: "nil"))
        }
        for (c in listOf("invalid_grant", "refresh_token_reused", "invalid_client", "server_error", "temporarily_unavailable")) {
            out.add("dead|" + ChatGptPlan.isDeadSession(c))
        }
        val payload = ChatGptPlan.base64UrlEncode(
            "{\"iss\":\"https://auth.openai.com\",\"aud\":[\"oaiapp_abc\"],\"sub\":\"user-1\",\"email\":\"a@b.c\",\"nonce\":\"n1\",\"exp\":2000000000}"
                .toByteArray(Charsets.UTF_8)
        )
        out.add("b64|$payload")
        val payload2 = ChatGptPlan.base64UrlEncode(
            "{\"iss\":\"https://auth.openai.com/\",\"aud\":\"oaiapp_abc\",\"sub\":\"u?>2\",\"exp\":5}".toByteArray(Charsets.UTF_8)
        )
        out.add("b64|$payload2")
        for (jwt in listOf("h.$payload.s", "h.$payload2.s", "h.e30.s", "nodots", "h.!!!.s")) {
            val c = ChatGptPlan.idClaims(jwt)
            if (c != null) {
                out.add("id|" + c.iss + "|" + c.aud.joinToString(",") + "|" + c.sub + "|" + (c.email ?: "nil") +
                    "|" + (c.nonce ?: "nil") + "|" + c.exp)
                out.add("idok|" + ChatGptPlan.idTokenValid(c, "oaiapp_abc", "n1", 1000L))
            } else {
                out.add("id|nil")
            }
        }
        for (j in listOf(
            "{\"models\":[{\"slug\":\"gpt-a\",\"visibility\":\"list\"},{\"slug\":\"gpt-h\",\"visibility\":\"hide\"},{\"slug\":\"gpt-b\",\"visibility\":\"list\"},{\"slug\":\"gpt-a\",\"visibility\":\"list\"},{\"visibility\":\"list\"}]}",
            "{\"data\":[{\"id\":\"m1\"},{\"id\":\"m2\"},{\"id\":\"m1\"}]}", "{}", "[]",
        )) {
            out.add("models|" + ChatGptPlan.parseModels(j).joinToString(","))
        }
        val evs = listOf(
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
        )
        for (e in evs) {
            val r = when (val ev = ChatGptPlan.streamEvent(e)) {
                is ChatGptPlan.StreamEvent.Delta -> "delta:" + ev.text
                ChatGptPlan.StreamEvent.Completed -> "completed"
                is ChatGptPlan.StreamEvent.Failed -> "failed:" + ev.code + ":" + ev.message
                is ChatGptPlan.StreamEvent.Incomplete -> "incomplete:" + ev.reason
                is ChatGptPlan.StreamEvent.FunctionCall -> "call:" + ev.callId + ":" + ev.name + ":" + ev.arguments
                ChatGptPlan.StreamEvent.Other -> "other"
            }
            out.add("ev|$r")
        }
        val codes = listOf<Pair<String?, Int>>(
            "subscription_sharing_usage_limit_exceeded" to 429, "subscription_sharing_usage_unavailable" to 503,
            "subscription_sharing_user_unavailable" to 0, "subscription_sharing_user_not_eligible" to 403,
            "subscription_sharing_route_not_supported" to 403, "chatpass_v2_scope_not_authorized" to 403,
            "chatpass_v2_invalid_authorization_context" to 403, "subscription_sharing_unsupported_capability" to 400,
            "subscription_sharing_invalid_user" to 401, null to 401, null to 403, null to 429, null to 500, null to 503,
            null to 400, "weird" to 0,
        )
        for ((c, s) in codes) out.add("cls|" + ChatGptPlan.classify(c, s).raw)
        for (j in listOf("{\"error\":{\"code\":\"x1\",\"message\":\"msg\"}}", "{\"code\":\"x2\"}", "{\"detail\":\"Unauthorized\"}", "{\"error\":{\"code\":\"\"}}", "bad")) {
            out.add("ecode|" + (ChatGptPlan.errorCode(j) ?: "nil") + "|" + ChatGptPlan.errorMessage(j))
        }
        return out.joinToString("\n")
    }

    private companion object {
        /** Swift oracle stdout, verbatim. */
        val EXPECTED = """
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
""".trimIndent()
    }
}
