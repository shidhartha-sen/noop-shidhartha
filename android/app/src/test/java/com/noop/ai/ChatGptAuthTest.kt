package com.noop.ai

import com.noop.analytics.ChatGptPlan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The app-side mapping from a classified plan failure to what the coach throws and says. The wording is
 * the same text as the Swift `AICoachError` plan cases, pinned here so the two do not drift. Pure JVM:
 * no Context, no network.
 */
class ChatGptAuthTest {

    @Test fun signInAgainKeepsItsOwnTypeSoTheTokenCanBeSpent() {
        assertTrue(ChatGptAuth.planException(ChatGptPlan.ErrorKind.SIGN_IN_AGAIN, "x") is ChatGptSignInRequiredException)
    }

    @Test fun everyOtherKindIsAPlanExceptionCarryingItsKind() {
        for (kind in ChatGptPlan.ErrorKind.entries.filter { it != ChatGptPlan.ErrorKind.SIGN_IN_AGAIN }) {
            val e = ChatGptAuth.planException(kind, "")
            assertTrue("$kind", e is ChatGptPlanException && e.kind == kind)
        }
    }

    @Test fun planLimitWordingMatchesSwift() {
        assertEquals(
            "You've reached the usage limit for NOOP on your ChatGPT plan. You can change NOOP's limit in " +
                "ChatGPT settings, under Usage.",
            ChatGptAuth.planMessage(ChatGptPlan.ErrorKind.PLAN_LIMIT, ""),
        )
        assertEquals(
            "ChatGPT plan usage is unavailable right now. Try again in a little while. (busy)",
            ChatGptAuth.planMessage(ChatGptPlan.ErrorKind.TEMPORARILY_UNAVAILABLE, "busy"),
        )
        assertEquals(
            "This ChatGPT account can't use its plan in other apps. Use an API key provider instead.",
            ChatGptAuth.planMessage(ChatGptPlan.ErrorKind.NOT_ELIGIBLE, ""),
        )
        assertEquals("Couldn't finish signing in with ChatGPT. Try again.", ChatGptAuth.signInFailedMessage(""))
    }
}
