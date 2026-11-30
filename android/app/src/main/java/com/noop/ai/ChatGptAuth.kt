package com.noop.ai

import android.content.Context
import android.content.Intent
import android.net.Uri
import com.noop.analytics.ChatGptPlan
import com.noop.data.SecurePrefs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.net.InetAddress
import java.net.ServerSocket
import java.net.SocketException
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlin.coroutines.coroutineContext

/** No ChatGPT sign-in is stored, or the stored one is dead. The fix is to sign in. Same meaning as the
 *  signInRequired case of the Swift coach error enum. */
class ChatGptSignInRequiredException :
    Exception("Sign in with ChatGPT to use the coach on your ChatGPT plan.")

/** The wearer closed the browser without finishing. Not shown as an error. */
class ChatGptSignInCancelledException : Exception("Sign-in was cancelled.")

/** A documented plan-usage failure, classified by [ChatGptPlan.classify]. The message is what the wearer
 *  reads; [kind] is what the UI branches on (never the text, which is localized). */
class ChatGptPlanException(val kind: ChatGptPlan.ErrorKind, message: String) : Exception(message)

/**
 * Sign in with ChatGPT (plan usage) — the Android app half. Twin of Swift `ChatGPTSession`.
 *
 * The coach's ChatGPT provider runs on the wearer's own ChatGPT plan rather than a pasted API key.
 * Sign-in is OAuth 2.0 authorization code + PKCE in the browser, with the redirect landing on a
 * short-lived socket bound to 127.0.0.1 inside this app (OpenAI's documented redirect for native apps).
 * The pure rules live in [ChatGptPlan], byte-twinned with Swift; this object owns only the browser, the
 * socket, the encrypted store and the HTTP calls.
 *
 * Nothing here runs until the wearer taps "Sign in with ChatGPT", and nothing talks to anyone but
 * auth.openai.com (sign-in, refresh, sign-out) and api.openai.com (the coach's own requests).
 */
object ChatGptAuth {

    private const val FILE_NAME = "noop_chatgpt_secure_prefs"
    private const val KEY_SESSION = "session"
    /** Not secrets, but kept in the same encrypted file: the issued public client id (reused for every
     *  later sign-in, as the docs require) and the per-install host id. Survive sign-out. */
    private const val KEY_CLIENT_ID = "client_id"
    private const val KEY_HOST_UUID = "host_uuid"

    /** How long the loopback socket waits for the browser before giving up. */
    private const val SIGN_IN_TIMEOUT_MS = 5 * 60 * 1000L

    private val FORM = "application/x-www-form-urlencoded".toMediaType()
    private val refreshLock = Mutex()
    private val http: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .build()

    /** One stored sign-in. Same fields as the Swift `ChatGPTCredentials`. */
    data class Credentials(
        val clientId: String,
        val accessToken: String,
        val refreshToken: String,
        /** Epoch seconds. */
        val expiresAt: Long,
        val accountId: String,
        val email: String?,
    ) {
        fun toJson(): String = JSONObject()
            .put("clientId", clientId)
            .put("accessToken", accessToken)
            .put("refreshToken", refreshToken)
            .put("expiresAt", expiresAt)
            .put("accountId", accountId)
            .apply { if (email != null) put("email", email) }
            .toString()

        companion object {
            fun fromJson(s: String): Credentials? = runCatching {
                val o = JSONObject(s)
                Credentials(
                    clientId = o.getString("clientId"),
                    accessToken = o.getString("accessToken"),
                    refreshToken = o.getString("refreshToken"),
                    expiresAt = o.getLong("expiresAt"),
                    accountId = o.optString("accountId"),
                    email = o.opt("email") as? String,
                )
            }.getOrNull()
        }
    }

    // MARK: - State

    private fun prefs(ctx: Context) = SecurePrefs.of(ctx.applicationContext, FILE_NAME)

    fun read(ctx: Context): Credentials? =
        prefs(ctx).getString(KEY_SESSION, null)?.let { Credentials.fromJson(it) }

    private fun write(ctx: Context, c: Credentials) {
        // commit(), not apply(): the next request reads this straight back, and a rotated refresh token
        // that never reached disk would burn the session on the following launch.
        prefs(ctx).edit().putString(KEY_SESSION, c.toJson()).commit()
    }

    fun isSignedIn(ctx: Context): Boolean = read(ctx) != null

    fun signedInEmail(ctx: Context): String? = read(ctx)?.email

    private fun hostId(ctx: Context): String {
        val p = prefs(ctx)
        val saved = p.getString(KEY_HOST_UUID, null)
        if (!saved.isNullOrBlank()) return ChatGptPlan.hostId(saved)
        val fresh = UUID.randomUUID().toString()
        p.edit().putString(KEY_HOST_UUID, fresh).commit()
        return ChatGptPlan.hostId(fresh)
    }

    // MARK: - Tokens

    /** A non-expired access token, refreshing first when close to expiry. Throws
     *  [ChatGptSignInRequiredException] when there is no sign-in or the session is dead. */
    suspend fun validAccessToken(ctx: Context): String = withContext(Dispatchers.IO) {
        val c = read(ctx) ?: throw ChatGptSignInRequiredException()
        if (!ChatGptPlan.needsRefresh(c.expiresAt, nowSeconds())) return@withContext c.accessToken
        refresh(ctx).accessToken
    }

    /** Spend the stored access token so the next request refreshes first (after a 401). */
    fun invalidateAccessToken(ctx: Context) {
        val c = read(ctx) ?: return
        write(ctx, c.copy(expiresAt = 0))
    }

    /** Serialized: refresh tokens rotate, so two refreshes in flight for one session would burn it. */
    private suspend fun refresh(ctx: Context): Credentials = refreshLock.withLock {
        val c = read(ctx) ?: throw ChatGptSignInRequiredException()
        // Another caller may have refreshed while this one waited for the lock.
        if (!ChatGptPlan.needsRefresh(c.expiresAt, nowSeconds())) return@withLock c
        val (code, body) = post(ChatGptPlan.TOKEN_ENDPOINT, ChatGptPlan.refreshBody(c.clientId, c.refreshToken))
        val tokens = if (code in 200..299) ChatGptPlan.parseTokenResponse(body) else null
        if (tokens == null) {
            val err = ChatGptPlan.oauthError(body)
            if (err != null && ChatGptPlan.isDeadSession(err)) {
                forgetLocally(ctx)
                throw ChatGptSignInRequiredException()
            }
            throw ChatGptPlanException(
                ChatGptPlan.ErrorKind.TEMPORARILY_UNAVAILABLE,
                planMessage(ChatGptPlan.ErrorKind.TEMPORARILY_UNAVAILABLE, ChatGptPlan.errorMessage(body)),
            )
        }
        val next = c.copy(
            accessToken = tokens.accessToken,
            refreshToken = tokens.refreshToken ?: c.refreshToken,
            expiresAt = nowSeconds() + tokens.expiresIn,
        )
        write(ctx, next)
        next
    }

    // MARK: - Sign in

    /**
     * Run the whole browser sign-in and store the result. Opens the browser from [ctx] and waits on the
     * loopback socket for the redirect. Throws [ChatGptSignInCancelledException] on a decline or timeout,
     * and an [Exception] with a showable message otherwise.
     */
    suspend fun signIn(ctx: Context): Credentials = withContext(Dispatchers.IO) {
        val appCtx = ctx.applicationContext
        val savedClientId = prefs(appCtx).getString(KEY_CLIENT_ID, null)?.takeIf { it.isNotBlank() }
        val verifier = randomUrlSafe(32)
        val challenge = ChatGptPlan.base64UrlEncode(
            MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray(Charsets.US_ASCII))
        )
        val state = randomUrlSafe(24)
        val nonce = randomUrlSafe(24)

        val loopback = InetAddress.getByName("127.0.0.1")
        val server = runCatching { ServerSocket(ChatGptPlan.PREFERRED_PORT, 4, loopback) }
            .getOrElse { ServerSocket(0, 4, loopback) }
        try {
            val redirect = ChatGptPlan.redirectUri(server.localPort)
            val url = ChatGptPlan.authorizeUrl(savedClientId, redirect, challenge, state, nonce, hostId(appCtx))
            withContext(Dispatchers.Main) {
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                ctx.startActivity(intent)
            }

            val callback = try {
                withTimeout(SIGN_IN_TIMEOUT_MS) { awaitCallback(server, state) }
            } catch (e: kotlinx.coroutines.TimeoutCancellationException) {
                throw ChatGptSignInCancelledException()
            }
            val success = callback as? ChatGptPlan.Callback.Success
                ?: run {
                    val denied = callback as? ChatGptPlan.Callback.Denied
                    if (denied?.error == "access_denied") throw ChatGptSignInCancelledException()
                    throw Exception(signInFailedMessage(""))
                }
            val clientId = ChatGptPlan.resolveClientId(savedClientId, success.clientId)
                ?: throw Exception(signInFailedMessage("The sign-in came back for a different app registration."))

            val (code, body) = post(
                ChatGptPlan.TOKEN_ENDPOINT,
                ChatGptPlan.codeExchangeBody(clientId, success.code, verifier, redirect),
            )
            val tokens = if (code in 200..299) ChatGptPlan.parseTokenResponse(body) else null
            val refresh = tokens?.refreshToken
            if (tokens == null || refresh == null) {
                throw Exception(signInFailedMessage(ChatGptPlan.errorMessage(body)))
            }
            if (!ChatGptPlan.grantsPlanUsage(tokens.scope)) {
                throw ChatGptPlanException(
                    ChatGptPlan.ErrorKind.NOT_ELIGIBLE, planMessage(ChatGptPlan.ErrorKind.NOT_ELIGIBLE, ""),
                )
            }

            val now = nowSeconds()
            var accountId = ""
            var email: String? = null
            val claims = tokens.idToken?.let { ChatGptPlan.idClaims(it) }
            if (claims != null) {
                if (!ChatGptPlan.idTokenValid(claims, clientId, nonce, now)) {
                    throw Exception(signInFailedMessage("The sign-in response did not match this attempt."))
                }
                accountId = claims.sub
                email = claims.email
            }
            val creds = Credentials(clientId, tokens.accessToken, refresh, now + tokens.expiresIn, accountId, email)
            write(appCtx, creds)
            prefs(appCtx).edit().putString(KEY_CLIENT_ID, clientId).commit()
            creds
        } finally {
            runCatching { server.close() }
        }
    }

    /** Accept loopback connections until one is this attempt's callback. Anything that is not the
     *  callback path (a favicon probe) gets a 404; a stale tab from an earlier attempt gets a page and is
     *  otherwise ignored. */
    private suspend fun awaitCallback(server: ServerSocket, state: String): ChatGptPlan.Callback {
        // A short accept timeout so the coroutine's timeout / cancellation is noticed between accepts:
        // a blocking accept() never sees either on its own.
        server.soTimeout = 1000
        while (true) {
            coroutineContext.ensureActive()
            val socket = try {
                server.accept()
            } catch (e: java.net.SocketTimeoutException) {
                continue
            } catch (e: SocketException) {
                throw ChatGptSignInCancelledException()
            }
            socket.use { s ->
                s.soTimeout = 5000
                val line = s.getInputStream().bufferedReader(Charsets.UTF_8).readLine().orEmpty()
                val target = ChatGptPlan.requestTarget(line)
                val result = target?.let { ChatGptPlan.parseCallback(it, state) } ?: ChatGptPlan.Callback.NotCallback
                val out = s.getOutputStream()
                when (result) {
                    ChatGptPlan.Callback.NotCallback -> out.write(httpResponse("404 Not Found", ""))
                    ChatGptPlan.Callback.StateMismatch ->
                        out.write(httpResponse("200 OK", page("Sign-in expired", "Start the sign-in again from NOOP.")))
                    is ChatGptPlan.Callback.Denied -> {
                        out.write(httpResponse("200 OK", page("Sign-in cancelled", "You can close this tab and return to NOOP.")))
                        out.flush()
                        return result
                    }
                    is ChatGptPlan.Callback.Success -> {
                        out.write(httpResponse("200 OK", page("Signed in", "You can close this tab and return to NOOP.")))
                        out.flush()
                        return result
                    }
                }
                out.flush()
            }
        }
    }

    // MARK: - Sign out

    /** Drop the stored session now (the next recomposition shows the sign-in card). Returns what was
     *  stored, for [revoke]. */
    fun forgetLocally(ctx: Context): Credentials? {
        val c = read(ctx)
        prefs(ctx).edit().remove(KEY_SESSION).commit()
        return c
    }

    /** Revoke a forgotten session's refresh token at OpenAI, best-effort. The endpoint comes from the
     *  discovery document, as the docs ask. A failure changes nothing on the device. */
    suspend fun revoke(c: Credentials) = withContext(Dispatchers.IO) {
        runCatching {
            val discovery = http.newCall(Request.Builder().url(ChatGptPlan.DISCOVERY_ENDPOINT).get().build())
                .execute().use { it.body?.string().orEmpty() }
            val endpoint = JSONObject(discovery).opt("revocation_endpoint") as? String ?: return@runCatching
            if (!endpoint.startsWith("https://")) return@runCatching
            post(endpoint, ChatGptPlan.revokeBody(c.clientId, c.refreshToken))
        }
        Unit
    }

    // MARK: - Messages (one wording, shared with AiCoach; same text as the Swift AICoachError cases)

    internal fun signInFailedMessage(detail: String): String =
        "Couldn't finish signing in with ChatGPT. Try again." + if (detail.isBlank()) "" else " ($detail)"

    internal fun planMessage(kind: ChatGptPlan.ErrorKind, detail: String): String {
        val extra = if (detail.isBlank()) "" else " ($detail)"
        return when (kind) {
            ChatGptPlan.ErrorKind.PLAN_LIMIT ->
                "You've reached the usage limit for NOOP on your ChatGPT plan. You can change NOOP's limit " +
                    "in ChatGPT settings, under Usage.$extra"
            ChatGptPlan.ErrorKind.TEMPORARILY_UNAVAILABLE ->
                "ChatGPT plan usage is unavailable right now. Try again in a little while.$extra"
            ChatGptPlan.ErrorKind.NOT_ELIGIBLE ->
                "This ChatGPT account can't use its plan in other apps. Use an API key provider instead.$extra"
            ChatGptPlan.ErrorKind.SIGN_IN_AGAIN -> ChatGptSignInRequiredException().message.orEmpty()
            ChatGptPlan.ErrorKind.UNSUPPORTED -> "The provider returned an error (400)" +
                (if (detail.isBlank()) "" else " - $detail") + "."
            ChatGptPlan.ErrorKind.OTHER -> "ChatGPT returned an error.$extra"
        }
    }

    /** The exception for a classified plan failure. Sign-in-again keeps its own type so the coach can
     *  spend the access token. */
    internal fun planException(kind: ChatGptPlan.ErrorKind, detail: String): Exception =
        if (kind == ChatGptPlan.ErrorKind.SIGN_IN_AGAIN) ChatGptSignInRequiredException()
        else ChatGptPlanException(kind, planMessage(kind, detail))

    // MARK: - Helpers

    private fun post(url: String, form: String): Pair<Int, String> =
        try {
            http.newCall(Request.Builder().url(url).post(form.toRequestBody(FORM)).build()).execute().use {
                it.code to it.body?.string().orEmpty()
            }
        } catch (e: java.io.IOException) {
            throw Exception("Network problem: ${e.message ?: "unknown"}. The coach is the only feature that needs the internet.")
        }

    private fun randomUrlSafe(bytes: Int): String {
        val b = ByteArray(bytes)
        SecureRandom().nextBytes(b)
        return ChatGptPlan.base64UrlEncode(b)
    }

    private fun nowSeconds(): Long = System.currentTimeMillis() / 1000L

    private fun httpResponse(status: String, body: String): ByteArray {
        val bytes = body.toByteArray(Charsets.UTF_8)
        val head = "HTTP/1.1 $status\r\nContent-Type: text/html; charset=utf-8\r\n" +
            "Content-Length: ${bytes.size}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        return head.toByteArray(Charsets.UTF_8) + bytes
    }

    private fun page(title: String, line: String): String =
        "<!doctype html><meta charset=utf-8><meta name=viewport content=\"width=device-width\">" +
            "<title>NOOP</title><body style=\"font-family:sans-serif;text-align:center;padding:48px 16px\">" +
            "<h2>$title</h2><p>$line</p></body>"
}
