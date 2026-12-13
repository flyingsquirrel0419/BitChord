package com.music.bitchord.data.innertube

import com.metrolist.innertubex.extraction.StreamAttemptDiagnostic
import com.metrolist.innertubex.extraction.StreamDiagnostics
import com.metrolist.innertubex.extraction.StreamResolveException
import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class UploadRetryTest {
    @Test
    fun retryOnlyAnUntriedSignedInPageForTheReportedFailure() {
        fun retry(
            signedIn: Boolean = true, decline: String? = "playability:LOGIN_REQUIRED",
            authenticated: Boolean = false, outcome: String = "playability:ERROR",
            reason: StreamResolveException.Reason = StreamResolveException.Reason.UNAVAILABLE,
        ): Boolean {
            val attempt = StreamAttemptDiagnostic("WEB_REMIX", null, "", outcome)
            val diagnostics = StreamDiagnostics(listOf(attempt), authenticated)
            return shouldRetryUpload(signedIn, decline, StreamResolveException(reason, "test", diagnostics = diagnostics))
        }
        assertTrue(retry())
        assertTrue(retry(reason = StreamResolveException.Reason.NO_PLAYABLE_STREAM))
        assertFalse(retry(signedIn = false))
        assertFalse(retry(decline = null))
        assertFalse(retry(authenticated = true))
        assertFalse(retry(outcome = "playability:LOGIN_REQUIRED"))
        assertFalse(retry(reason = StreamResolveException.Reason.NETWORK))
    }
}
