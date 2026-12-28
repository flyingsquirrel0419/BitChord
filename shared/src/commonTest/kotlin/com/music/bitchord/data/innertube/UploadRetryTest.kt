package com.music.bitchord.data.innertube

import com.metrolist.innertubex.extraction.StreamAttemptDiagnostic
import com.metrolist.innertubex.extraction.StreamDiagnostics
import com.metrolist.innertubex.extraction.StreamResolveException
import com.metrolist.innertubex.models.YouTubeLocale
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertFailsWith
import kotlin.test.assertSame
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class UploadRetryTest {
    @Test
    fun retryOnlyTheReportedSignedInUploadFailure() {
        fun retry(
            client: String = "WEB_REMIX",
            signedIn: Boolean = true, decline: String? = "playability:LOGIN_REQUIRED",
            authenticated: Boolean = false, outcome: String = "playability:ERROR",
            reason: StreamResolveException.Reason = StreamResolveException.Reason.UNAVAILABLE,
        ): Boolean {
            val attempt = StreamAttemptDiagnostic(client, null, "", outcome)
            val diagnostics = StreamDiagnostics(listOf(attempt), authenticated)
            return shouldRetryUpload(signedIn, decline, StreamResolveException(reason, "test", diagnostics = diagnostics))
        }
        assertTrue(retry())
        assertTrue(retry(client = "WEB_CREATOR"))
        assertTrue(retry(client = "VISIONOS"))
        assertFalse(retry(client = "VISIONOS_CLEAN"))
        assertTrue(retry(reason = StreamResolveException.Reason.NO_PLAYABLE_STREAM))
        assertFalse(retry(signedIn = false))
        assertFalse(retry(decline = null))
        assertTrue(retry(authenticated = true))
        assertFalse(retry(outcome = "playability:LOGIN_REQUIRED"))
        assertFalse(retry(reason = StreamResolveException.Reason.NETWORK))
    }

    private fun unavailable(authenticated: Boolean) = StreamResolveException(
        StreamResolveException.Reason.UNAVAILABLE, "test",
        diagnostics = StreamDiagnostics(
            listOf(StreamAttemptDiagnostic("WEB_REMIX", null, "", "playability:ERROR")),
            authenticated,
        ),
    )

    @Test
    fun authenticatedCanadianUploadGoesStraightToLanguageFallback() {
        val failure = unavailable(true)
        assertTrue(shouldRetryUpload(true, "playability:LOGIN_REQUIRED", failure))
        val locale = retryUpload(failure, watchPage = { error("duplicate watch page") }) { cause, attempt ->
            assertSame(failure, cause)
            assertEquals(1, attempt)
            uploadLanguageFallback(YouTubeLocale("CA", "en-CA"))
        }
        assertEquals(YouTubeLocale("CA", "en-US"), locale)
    }

    @Test
    fun untriedWatchPageRunsBeforeLanguageFallback() {
        val first = unavailable(false)
        val second = unavailable(true)
        assertEquals("ok", retryUpload(first, { "ok" }) { _, _ -> error("unexpected retry") })
        val attempt = retryUpload(first, { throw second }) { cause, count ->
            assertSame(second, cause)
            count
        }
        assertEquals(2, attempt)
    }

    @Test
    fun otherFailuresDoNotRetryWithAnotherLanguage() {
        val network = StreamResolveException(StreamResolveException.Reason.NETWORK, "offline")
        val thrown = assertFailsWith<StreamResolveException> {
            retryUpload<Unit>(unavailable(false), { throw network }) { _, _ -> error("unexpected retry") }
        }
        assertSame(network, thrown)
    }

    @Test
    fun knownUploadSkipsTheOrdinaryPassUnlessItMisses() {
        assertEquals("upload", uploadFirst(true, { "upload" }, { error("ordinary pass ran") }))
        assertEquals("ordinary", uploadFirst(false, { error("upload pass ran") }, { "ordinary" }))
        assertEquals("ordinary", uploadFirst(true, { null }, { "ordinary" }))
        assertEquals("ordinary", uploadFirst(true, { throw unavailable(true) }, { "ordinary" }))
        val offline = StreamResolveException(StreamResolveException.Reason.NETWORK, "offline")
        assertSame(offline, assertFailsWith<StreamResolveException> {
            uploadFirst<String>(true, { throw offline }, { error("ordinary pass ran") })
        })
    }

    @Test
    fun languageRetryKeepsRegionAndRunsAtMostOnce() {
        val own = YouTubeLocale("CA", "en-CA")
        val fallback = uploadLanguageFallback(own)
        assertEquals(YouTubeLocale("CA", "en-US"), fallback)
        assertNull(uploadLanguageFallback(requireNotNull(fallback)))
        assertEquals("en-CA", own.hl)
    }
}
