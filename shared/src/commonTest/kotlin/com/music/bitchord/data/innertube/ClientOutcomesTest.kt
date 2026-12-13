package com.music.bitchord.data.innertube

import com.metrolist.innertubex.extraction.PlaybackFailureDetail
import com.metrolist.innertubex.extraction.StreamAttemptDiagnostic
import com.metrolist.innertubex.extraction.StreamDiagnostics
import com.metrolist.innertubex.extraction.StreamResolveException
import kotlin.test.Test
import kotlin.test.assertEquals

class ClientOutcomesTest {
    private fun failure(attempts: List<StreamAttemptDiagnostic>, authenticated: Boolean = false) =
        StreamResolveException(
            reason = StreamResolveException.Reason.NO_PLAYABLE_STREAM,
            message = "No playable stream found for this track.",
            diagnostics = StreamDiagnostics(attempts, usedAuthenticatedWatchPage = authenticated),
        )

    private fun attempt(client: String, outcome: String) =
        StreamAttemptDiagnostic(clientName = client, profileId = "p", userAgent = "UA/1.0 secret", outcome = outcome)

    @Test
    fun listsEachClientAndOutcomeWithoutUserAgents() {
        val outcomes = PlayerBridge.clientOutcomes(
            failure(listOf(attempt("VISIONOS", "playability:UNPLAYABLE"), attempt("WEB_REMIX", "formats:0")), authenticated = true)
        )
        assertEquals("\n[clients] authenticatedPage VISIONOS=playability:UNPLAYABLE, WEB_REMIX=formats:0", outcomes)
    }

    @Test
    fun findsTheExtractorFailureBehindAWrapper() {
        val wrapped = IllegalStateException("resolve failed", failure(listOf(attempt("IOS", "http:403"))))
        assertEquals("\n[clients] IOS=http:403", PlayerBridge.clientOutcomes(wrapped))
    }

    @Test
    fun reportsSafeDetailsAndTimingWithoutProviderText() {
        val error = StreamResolveException(
            StreamResolveException.Reason.UNAVAILABLE, "private title and email",
            diagnostics = StreamDiagnostics(
                listOf(attempt("WEB_REMIX", "playability:ERROR")), true,
                listOf(PlaybackFailureDetail.TEMPORARY, PlaybackFailureDetail.OTHER), 2, false,
            ),
        )
        assertEquals(
            "\n[clients] authenticatedPage result=UNAVAILABLE elapsedMs=531 attempts=1 requestErrors=2 configErrors=0 " +
                "playable=false details=TEMPORARY|OTHER, WEB_REMIX=playability:ERROR",
            PlayerBridge.clientOutcomes(error, elapsedMs = 531),
        )
        assertEquals("\n[clients] result=UNKNOWN elapsedMs=9",
            PlayerBridge.clientOutcomes(IllegalStateException("private title"), elapsedMs = 9))
    }

    @Test
    fun onlyDefinitiveRefusalsOfferMusic() {
        fun offer(errors: Int = 0, configErrors: Int = 0, playable: Boolean = false, page: Boolean = true,
                  detail: PlaybackFailureDetail = PlaybackFailureDetail.UNAVAILABLE,
                  decline: String? = "playability:LOGIN_REQUIRED"): Boolean {
            val error = StreamResolveException(StreamResolveException.Reason.UNAVAILABLE, "private",
                diagnostics = StreamDiagnostics(listOf(attempt("WEB_REMIX", "playability:ERROR")),
                    page, listOf(PlaybackFailureDetail.UNAVAILABLE, detail), errors, playable, configErrors))
            return PlayerBridge.clientOutcomes(error, decline, 10914)
                .startsWith("\n[clients] authenticatedPage recovery=openMusic ")
        }
        assertEquals(true, offer())
        assertEquals(false, offer(errors = 1))
        assertEquals(false, offer(configErrors = 1))
        assertEquals(false, offer(playable = true))
        assertEquals(false, offer(page = false))
        assertEquals(false, offer(detail = PlaybackFailureDetail.TEMPORARY))
        assertEquals(false, offer(decline = null))
    }

    @Test
    fun addsNothingWithoutAttempts() {
        assertEquals("", PlayerBridge.clientOutcomes(failure(emptyList())))
        assertEquals("", PlayerBridge.clientOutcomes(IllegalStateException("network down")))
    }
}
