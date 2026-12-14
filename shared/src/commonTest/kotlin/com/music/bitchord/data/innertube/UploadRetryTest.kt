package com.music.bitchord.data.innertube

import com.metrolist.innertubex.extraction.StreamAttemptDiagnostic
import com.metrolist.innertubex.extraction.StreamDiagnostics
import com.metrolist.innertubex.extraction.StreamResolveException
import com.metrolist.innertubex.models.YouTubeLocale
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class UploadRetryTest {
    @Test
    fun retryOnlyAnUntriedSignedInPageForTheReportedFailure() {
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
        assertFalse(retry(authenticated = true))
        assertFalse(retry(outcome = "playability:LOGIN_REQUIRED"))
        assertFalse(retry(reason = StreamResolveException.Reason.NETWORK))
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
