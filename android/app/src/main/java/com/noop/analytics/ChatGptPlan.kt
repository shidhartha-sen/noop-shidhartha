package com.noop.analytics

import org.json.JSONArray
import org.json.JSONObject

// ChatGptPlan.kt — the pure half of "Sign in with ChatGPT" for the AI Coach.
//
// The coach can run on the wearer's own ChatGPT plan instead of a pasted API key: the wearer signs in
// with ChatGPT in the browser (OAuth 2.0 authorization code + PKCE, a loopback redirect), NOOP registers
// itself once as a dynamic client, and coach requests go to OpenAI's public Responses API with the
// resulting access token. There is still no NOOP server anywhere in this: the browser, OpenAI's
// authorization server, and this device are the only parties, exactly like the bring-your-own-key path.
//
// Everything here is a pure function of its arguments (no network, no clock, no storage) and is
// byte-identical to the Swift twin `StrandAnalytics.ChatGPTPlan`; `ChatGptPlanTest` pins the same oracle
// transcript as `ChatGPTPlanTests`. The app layer (`com.noop.ai.ChatGptAuth`) owns the browser, the
// loopback listener, the encrypted store, and the HTTP calls.
//
// Source of the protocol facts: OpenAI's "ChatGPT plan usage for open-source apps" developer docs
// (developers.openai.com/siwc/token-sharing-open-source), read 2026-11-30.

/** Pure helpers for the ChatGPT-plan sign-in and Responses-API stream. Byte-twin of Swift `ChatGPTPlan`. */
object ChatGptPlan {

    // MARK: - Endpoints and fixed values

    const val ISSUER = "https://auth.openai.com"
    const val AUTHORIZE_ENDPOINT = "https://auth.openai.com/api/accounts/authorize"
    const val TOKEN_ENDPOINT = "https://auth.openai.com/api/accounts/oauth/token"
    const val DISCOVERY_ENDPOINT = "https://auth.openai.com/.well-known/openid-configuration"
    /** The API audience the plan grant is for. Sent on the authorize request, the code exchange, and every refresh. */
    const val RESOURCE = "https://api.openai.com/v1"
    const val RESPONSES_ENDPOINT = "https://api.openai.com/v1/responses"
    const val MODELS_ENDPOINT = "https://api.openai.com/v1/models"
    /** Where the wearer sets this app's weekly cap, and where a plan-limit error sends them. */
    const val USAGE_SETTINGS_URL = "https://chatgpt.com/settings/usage"
    /** The registration client id. Used ONLY on the first authorize; the callback returns the issued id. */
    const val DYNAMIC_CLIENT_ID = "dynamic_agent_client"
    /** The scope that actually enables plan usage. A valid ID token alone does not. */
    const val PLAN_SCOPE = "chatgpt.tokens.use.direct"
    const val SCOPES = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
    /** The name shown on the consent screen and in ChatGPT's connected-apps list. */
    const val AGENT_NAME = "NOOP"
    const val CALLBACK_PATH = "/auth/callback"
    /** The docs' example port. Any free port works; only the port may change between sign-ins. */
    const val PREFERRED_PORT = 1455

    /** The loopback redirect. `127.0.0.1`, never `localhost`; scheme, host and path never change. Swift twin: `ChatGPTPlan.redirectURI`. */
    fun redirectUri(port: Int): String = "http://127.0.0.1:$port$CALLBACK_PATH"

    // MARK: - Form / query encoding

    /** RFC 3986 unreserved characters pass through; every other UTF-8 byte becomes upper-case `%XX`.
     *  One rule for both platforms, so the bytes on the wire match. Swift twin: `ChatGPTPlan.formEncode`. */
    fun formEncode(s: String): String {
        val sb = StringBuilder()
        for (b in s.toByteArray(Charsets.UTF_8)) {
            val c = b.toInt() and 0xFF
            val unreserved = c in 0x41..0x5A || c in 0x61..0x7A || c in 0x30..0x39 ||
                c == 0x2D || c == 0x2E || c == 0x5F || c == 0x7E
            if (unreserved) sb.append(c.toChar()) else sb.append(String.format(java.util.Locale.ROOT, "%%%02X", c))
        }
        return sb.toString()
    }

    /** `k=v&k=v`, in the order given, each side encoded with [formEncode]. Swift twin: `ChatGPTPlan.formBody`. */
    fun formBody(pairs: List<Pair<String, String>>): String =
        pairs.joinToString("&") { formEncode(it.first) + "=" + formEncode(it.second) }

    /** Decode `%XX` escapes and `+` (as a space). Malformed escapes are kept literally. Swift twin: `ChatGPTPlan.percentDecode`. */
    fun percentDecode(s: String): String {
        val src = s.toByteArray(Charsets.UTF_8)
        val out = java.io.ByteArrayOutputStream()
        var i = 0
        while (i < src.size) {
            val c = src[i].toInt() and 0xFF
            if (c == 0x2B) {
                out.write(0x20); i += 1
            } else if (c == 0x25 && i + 2 < src.size) {
                val hi = hexValue(src[i + 1].toInt() and 0xFF)
                val lo = hexValue(src[i + 2].toInt() and 0xFF)
                if (hi != null && lo != null) {
                    out.write((hi shl 4) or lo); i += 3
                } else {
                    out.write(c); i += 1
                }
            } else {
                out.write(c); i += 1
            }
        }
        return String(out.toByteArray(), Charsets.UTF_8)
    }

    /** Swift twin: `ChatGPTPlan.hexValue`. */
    private fun hexValue(b: Int): Int? = when (b) {
        in 0x30..0x39 -> b - 0x30
        in 0x41..0x46 -> b - 0x41 + 10
        in 0x61..0x66 -> b - 0x61 + 10
        else -> null
    }

    // MARK: - Authorize request

    /** The browser URL for one sign-in attempt. Null [issuedClientId] = first registration
     *  (`dynamic_agent_client` + `agent_name_hint`); a saved id = reauthorization (that id, no hint).
     *  Swift twin: `ChatGPTPlan.authorizeURL`. */
    fun authorizeUrl(
        issuedClientId: String?,
        redirectUri: String,
        codeChallenge: String,
        state: String,
        nonce: String,
        hostId: String,
    ): String {
        val pairs = mutableListOf(
            "response_type" to "code",
            "client_id" to (issuedClientId ?: DYNAMIC_CLIENT_ID),
            "redirect_uri" to redirectUri,
            "scope" to SCOPES,
            "resource" to RESOURCE,
            "code_challenge" to codeChallenge,
            "code_challenge_method" to "S256",
            "state" to state,
            "nonce" to nonce,
            "ext_agent_host_id" to hostId,
        )
        if (issuedClientId == null) pairs.add("agent_name_hint" to AGENT_NAME)
        return "$AUTHORIZE_ENDPOINT?" + formBody(pairs)
    }

    /** The opaque per-install host id: `urn:uuid:<lower-case uuid>`. Identifies the install, never the wearer. Swift twin: `ChatGPTPlan.hostId`. */
    fun hostId(uuid: String): String = "urn:uuid:" + uuid.lowercase()

    // MARK: - Token endpoint bodies

    /** Swift twin: `ChatGPTPlan.codeExchangeBody`. */
    fun codeExchangeBody(clientId: String, code: String, codeVerifier: String, redirectUri: String): String =
        formBody(
            listOf(
                "grant_type" to "authorization_code",
                "client_id" to clientId,
                "code" to code,
                "code_verifier" to codeVerifier,
                "redirect_uri" to redirectUri,
                "resource" to RESOURCE,
            )
        )

    /** Refresh tokens rotate: never run two of these at once for one session. `scope` omitted on purpose. Swift twin: `ChatGPTPlan.refreshBody`. */
    fun refreshBody(clientId: String, refreshToken: String): String =
        formBody(
            listOf(
                "grant_type" to "refresh_token",
                "client_id" to clientId,
                "refresh_token" to refreshToken,
                "resource" to RESOURCE,
            )
        )

    /** Swift twin: `ChatGPTPlan.revokeBody`. */
    fun revokeBody(clientId: String, refreshToken: String): String =
        formBody(
            listOf(
                "token" to refreshToken,
                "token_type_hint" to "refresh_token",
                "client_id" to clientId,
            )
        )

    // MARK: - Loopback callback

    /** What arrived on the loopback listener. Twin of Swift `ChatGPTPlan.Callback`. */
    sealed class Callback {
        data class Success(val code: String, val clientId: String?) : Callback()
        data class Denied(val error: String) : Callback()
        object StateMismatch : Callback()
        object NotCallback : Callback()
    }

    /** The request target from an HTTP request line (`GET /x?y HTTP/1.1` → `/x?y`), or null when not a GET. Swift twin: `ChatGPTPlan.requestTarget`. */
    fun requestTarget(fromRequestLine: String): String? {
        val parts = fromRequestLine.trim().split(" ").filter { it.isNotEmpty() }
        if (parts.size < 2 || parts[0] != "GET") return null
        return parts[1]
    }

    /** Classify a loopback request target against the attempt's [expectedState]. Swift twin: `ChatGPTPlan.parseCallback`. */
    fun parseCallback(requestTarget: String, expectedState: String): Callback {
        val q = requestTarget.indexOf('?')
        val path = if (q >= 0) requestTarget.substring(0, q) else requestTarget
        if (path != CALLBACK_PATH) return Callback.NotCallback
        val params = LinkedHashMap<String, String>()
        if (q >= 0) {
            for (item in requestTarget.substring(q + 1).split("&")) {
                if (item.isEmpty()) continue
                val eq = item.indexOf('=')
                val k = percentDecode(if (eq >= 0) item.substring(0, eq) else item)
                val v = if (eq >= 0) percentDecode(item.substring(eq + 1)) else ""
                if (!params.containsKey(k)) params[k] = v   // first occurrence wins
            }
        }
        if (params["state"] != expectedState) return Callback.StateMismatch
        val error = params["error"]
        if (!error.isNullOrEmpty()) return Callback.Denied(error)
        val code = params["code"]
        if (code.isNullOrEmpty()) return Callback.Denied("missing_code")
        val clientId = params["client_id"]?.takeIf { it.isNotEmpty() }
        return Callback.Success(code, clientId)
    }

    /** Which client id to save after a callback, or null when the callback must be rejected. Swift twin: `ChatGPTPlan.resolveClientId`. */
    fun resolveClientId(saved: String?, returned: String?): String? = when {
        saved == null -> returned
        returned == null -> saved
        else -> if (saved == returned) saved else null
    }

    // MARK: - Token response

    data class TokenSet(
        val accessToken: String,
        val refreshToken: String?,
        val idToken: String?,
        val expiresIn: Int,
        val scope: String,
    )

    /** Parse a token-endpoint body. Null when there is no access token; missing `expires_in` = one hour. Swift twin: `ChatGPTPlan.parseTokenResponse`. */
    fun parseTokenResponse(json: String): TokenSet? {
        val obj = jsonObject(json) ?: return null
        val access = (obj.opt("access_token") as? String)?.takeIf { it.isNotEmpty() } ?: return null
        val refresh = (obj.opt("refresh_token") as? String)?.takeIf { it.isNotEmpty() }
        val id = (obj.opt("id_token") as? String)?.takeIf { it.isNotEmpty() }
        val expires = (obj.opt("expires_in") as? Number)?.toInt() ?: 3600
        val scope = obj.opt("scope") as? String ?: ""
        return TokenSet(access, refresh, id, expires, scope)
    }

    /** Swift twin: `ChatGPTPlan.grantsPlanUsage`. */
    fun grantsPlanUsage(scope: String): Boolean = scope.split(" ").any { it == PLAN_SCOPE }

    /** Refresh this many seconds before expiry. */
    const val REFRESH_MARGIN_SECONDS = 120

    /** Swift twin: `ChatGPTPlan.needsRefresh`. */
    fun needsRefresh(expiresAt: Long, now: Long): Boolean = now >= expiresAt - REFRESH_MARGIN_SECONDS

    /** The OAuth `error` value from a token-endpoint error body, or null. Swift twin: `ChatGPTPlan.oauthError`. */
    fun oauthError(json: String): String? {
        val obj = jsonObject(json) ?: return null
        val e = obj.opt("error")
        if (e is String && e.isNotEmpty()) return e
        if (e is JSONObject) (e.opt("code") as? String)?.takeIf { it.isNotEmpty() }?.let { return it }
        return null
    }

    private val deadSessionErrors = setOf(
        "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
        "refresh_token_invalidated", "refresh_token_reused", "invalid_client",
    )

    /** Refresh failures that mean only a new sign-in will fix it. Anything else keeps the session. Swift twin: `ChatGPTPlan.isDeadSession`. */
    fun isDeadSession(oauthError: String): Boolean = oauthError in deadSessionErrors

    // MARK: - ID token

    data class IdClaims(
        val iss: String,
        val aud: List<String>,
        val sub: String,
        val email: String?,
        val nonce: String?,
        val exp: Long,
    )

    /** Decode a JWT payload. No signature check: the token is read straight from the token endpoint
     *  over TLS (OpenID Connect Core §3.1.3.7) and only labels the session and matches the nonce.
     *  Swift twin: `ChatGPTPlan.idClaims`. */
    fun idClaims(jwt: String): IdClaims? {
        val parts = jwt.split(".")
        if (parts.size != 3) return null
        val bytes = base64UrlDecode(parts[1]) ?: return null
        val obj = jsonObject(String(bytes, Charsets.UTF_8)) ?: return null
        val iss = obj.opt("iss") as? String ?: return null
        val sub = (obj.opt("sub") as? String)?.takeIf { it.isNotEmpty() } ?: return null
        val aud = when (val a = obj.opt("aud")) {
            is String -> listOf(a)
            is JSONArray -> (0 until a.length()).mapNotNull { a.opt(it) as? String }
            else -> emptyList()
        }
        val exp = (obj.opt("exp") as? Number)?.toLong() ?: 0L
        return IdClaims(iss, aud, sub, obj.opt("email") as? String, obj.opt("nonce") as? String, exp)
    }

    /** Swift twin: `ChatGPTPlan.idTokenValid`. */
    fun idTokenValid(c: IdClaims, clientId: String, nonce: String, now: Long): Boolean {
        val issOk = c.iss == ISSUER || c.iss == "$ISSUER/"
        return issOk && clientId in c.aud && c.nonce == nonce && c.exp > now
    }

    /** Swift twin: `ChatGPTPlan.base64URLDecode`. */
    fun base64UrlDecode(s: String): ByteArray? =
        runCatching { java.util.Base64.getUrlDecoder().decode(s.trimEnd('=')) }.getOrNull()

    /** Swift twin: `ChatGPTPlan.base64URLEncode`. */
    fun base64UrlEncode(bytes: ByteArray): String =
        java.util.Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)

    // MARK: - Models

    /** `models[]` slugs whose `visibility` is `list`, in order, de-duplicated; falls back to `data[].id`. Swift twin: `ChatGPTPlan.parseModels`. */
    fun parseModels(json: String): List<String> {
        val obj = jsonObject(json) ?: return emptyList()
        val out = mutableListOf<String>()
        val models = obj.opt("models")
        val data = obj.opt("data")
        if (models is JSONArray) {
            for (i in 0 until models.length()) {
                val m = models.opt(i) as? JSONObject ?: continue
                if (m.opt("visibility") as? String != "list") continue
                val slug = (m.opt("slug") as? String)?.takeIf { it.isNotEmpty() } ?: continue
                if (slug !in out) out.add(slug)
            }
        } else if (data is JSONArray) {
            for (i in 0 until data.length()) {
                val m = data.opt(i) as? JSONObject ?: continue
                val id = (m.opt("id") as? String)?.takeIf { it.isNotEmpty() } ?: continue
                if (id !in out) out.add(id)
            }
        }
        return out
    }

    // MARK: - Responses stream

    /** One parsed SSE `data:` payload from `POST /v1/responses`. Twin of Swift `ChatGPTPlan.StreamEvent`. */
    sealed class StreamEvent {
        data class Delta(val text: String) : StreamEvent()
        /** The ONLY success signal. A stream that ends without it failed. */
        object Completed : StreamEvent()
        data class Failed(val code: String, val message: String) : StreamEvent()
        data class Incomplete(val reason: String) : StreamEvent()
        /** A finished tool call, run on the device and answered in the next request. */
        data class FunctionCall(val callId: String, val name: String, val arguments: String) : StreamEvent()
        object Other : StreamEvent()
    }

    /** Swift twin: `ChatGPTPlan.streamEvent`. */
    fun streamEvent(payload: String): StreamEvent {
        val obj = jsonObject(payload) ?: return StreamEvent.Other
        val type = obj.opt("type") as? String ?: return StreamEvent.Other
        return when (type) {
            "response.output_text.delta" -> {
                val d = (obj.opt("delta") as? String)?.takeIf { it.isNotEmpty() }
                if (d != null) StreamEvent.Delta(d) else StreamEvent.Other
            }
            "response.completed" -> StreamEvent.Completed
            "response.failed" -> {
                val err = (obj.opt("response") as? JSONObject)?.opt("error") as? JSONObject
                StreamEvent.Failed(
                    err?.opt("code") as? String ?: "unknown_error",
                    err?.opt("message") as? String ?: "",
                )
            }
            "error" -> {
                val nested = obj.opt("error") as? JSONObject
                StreamEvent.Failed(
                    obj.opt("code") as? String ?: nested?.opt("code") as? String ?: "unknown_error",
                    obj.opt("message") as? String ?: nested?.opt("message") as? String ?: "",
                )
            }
            "response.incomplete" -> {
                val details = (obj.opt("response") as? JSONObject)?.opt("incomplete_details") as? JSONObject
                StreamEvent.Incomplete(details?.opt("reason") as? String ?: "")
            }
            "response.output_item.done" -> {
                val item = obj.opt("item") as? JSONObject ?: return StreamEvent.Other
                if (item.opt("type") as? String != "function_call") return StreamEvent.Other
                val callId = (item.opt("call_id") as? String)?.takeIf { it.isNotEmpty() } ?: return StreamEvent.Other
                val name = (item.opt("name") as? String)?.takeIf { it.isNotEmpty() } ?: return StreamEvent.Other
                StreamEvent.FunctionCall(callId, name, item.opt("arguments") as? String ?: "")
            }
            else -> StreamEvent.Other
        }
    }

    // MARK: - Coach tools (Swift twin: the same constants in `ChatGPTPlan`)

    const val TOOL_TIME_NAME = "get_current_time"
    const val TOOL_TIME_DESCRIPTION = "Returns the current local date, time and time zone on the user's device."
    const val TOOL_DATA_NAME = "get_health_data"
    const val TOOL_DATA_DESCRIPTION = "Returns a summary of the user's recent wearable data (charge, rest, sleep, HRV, resting heart rate, stress and workouts), or a note if they have not allowed the coach to read it."
    /** Appended to the coach's instructions when the tools are offered. */
    const val TOOL_INSTRUCTIONS = "You can look things up with two tools. Call get_current_time only when the answer depends on today's date or the time of day, and get_health_data only when it depends on the user's own metrics, sleep or workouts. Otherwise answer without them, and never mention calling them. Earlier replies in this conversation were written at their own times, with the data available then: if the time or the data has changed since, just use the new values, without pointing out, apologising for or correcting what an earlier reply said."

    // MARK: - Errors

    /** What the coach should do about a failed plan request. Names match the Swift raw values. */
    enum class ErrorKind(val raw: String) {
        PLAN_LIMIT("planLimit"),
        TEMPORARILY_UNAVAILABLE("temporarilyUnavailable"),
        NOT_ELIGIBLE("notEligible"),
        UNSUPPORTED("unsupported"),
        SIGN_IN_AGAIN("signInAgain"),
        OTHER("other"),
    }

    /** Classify by the documented code first, then by HTTP status (0 = mid-stream, no status). Swift twin: `ChatGPTPlan.classify`. */
    fun classify(code: String?, status: Int): ErrorKind {
        when (code ?: "") {
            "subscription_sharing_usage_limit_exceeded" -> return ErrorKind.PLAN_LIMIT
            "subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable" ->
                return ErrorKind.TEMPORARILY_UNAVAILABLE
            "subscription_sharing_user_not_eligible", "subscription_sharing_route_not_supported",
            "chatpass_v2_scope_not_authorized", "chatpass_v2_invalid_authorization_context" ->
                return ErrorKind.NOT_ELIGIBLE
            "subscription_sharing_unsupported_capability" -> return ErrorKind.UNSUPPORTED
            "subscription_sharing_invalid_user" -> return ErrorKind.SIGN_IN_AGAIN
        }
        return when (status) {
            401 -> ErrorKind.SIGN_IN_AGAIN
            403 -> ErrorKind.NOT_ELIGIBLE
            429 -> ErrorKind.PLAN_LIMIT
            in 500..599 -> ErrorKind.TEMPORARILY_UNAVAILABLE
            else -> ErrorKind.OTHER
        }
    }

    /** The machine-readable `error.code` from an error body, or null. Swift twin: `ChatGPTPlan.errorCode`. */
    fun errorCode(json: String): String? {
        val obj = jsonObject(json) ?: return null
        ((obj.opt("error") as? JSONObject)?.opt("code") as? String)?.takeIf { it.isNotEmpty() }?.let { return it }
        return (obj.opt("code") as? String)?.takeIf { it.isNotEmpty() }
    }

    /** The human-readable message from an error body (`error.message`, else `detail`), or "". Swift twin: `ChatGPTPlan.errorMessage`. */
    fun errorMessage(json: String): String {
        val obj = jsonObject(json) ?: return ""
        val e = obj.opt("error") as? JSONObject
        if (e != null) (e.opt("message") as? String)?.let { return it }
        return obj.opt("detail") as? String ?: ""
    }

    /** Swift twin: `ChatGPTPlan.jsonObject`. */
    private fun jsonObject(s: String): JSONObject? = runCatching { JSONObject(s) }.getOrNull()
}
