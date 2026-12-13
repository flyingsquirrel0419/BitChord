package com.music.bitchord.data.sources

import com.music.bitchord.data.model.Song
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlin.test.*

class VerifiedQualityTest {
    @Test fun playingUpgradeCanVerifyFlacAfterTheFirstNoteDeadline() = runTest {
        StreamVerification.register(object : StreamVerification.Verifier {
            override fun verify(url: String, headers: Map<String, String>, callback: StreamVerification.Callback) {
                backgroundScope.launch {
                    delay(2_200)
                    callback.onResult("flac", 800, 44_100, 24)
                }
            }
        })
        try {
            val report = SourceResolutionReport()
            val result = withContext(report) {
                StreamVerification.verify(SourceStream("https://example.test/slow-flac"), patient = true)
            }
            assertEquals("flac", result?.format?.codec)
            assertTrue(result?.format?.verified == true)
            assertTrue(report.diagnostic()?.contains("decoder=") == true)
        } finally { StreamVerification.register(null) }
    }

    @Test fun decoderEvidenceReplacesFalseLosslessAndBitrateClaims() = runTest {
        StreamVerification.register(object : StreamVerification.Verifier {
            override fun verify(url: String, headers: Map<String, String>, callback: StreamVerification.Callback) {
                assertEquals("secret-test-header", headers["Authorization"])
                callback.onResult("mp3", 128, 44_100, 16)
                callback.onResult("flac", 9999, 192_000, 24) // A duplicate callback must be ignored.
            }
        })
        try {
            val report = SourceResolutionReport()
            val result = withContext(report) { StreamVerification.verify(SourceStream("https://example.test/audio", StreamFormat("flac", 9999, 192_000, 24), mapOf("Authorization" to "secret-test-header"))) }
            assertNotNull(result)
            assertEquals("mp3", result.format.codec)
            assertEquals(128, result.format.kbps)
            assertTrue(result.format.verified)
            assertFalse(result.format.isLossless == true)
            assertTrue(report.summary()!!.contains("compressed"))
            assertEquals("secret-test-header", result.headers["Authorization"])
        } finally { StreamVerification.register(null) }
    }

    @Test fun unverifiableAndSilentCallbacksCannotWin() = runTest {
        StreamVerification.register(object : StreamVerification.Verifier {
            override fun verify(url: String, headers: Map<String, String>, callback: StreamVerification.Callback) { }
        })
        try {
            val report = SourceResolutionReport()
            assertNull(withContext(report) { StreamVerification.verify(SourceStream("https://example.test/stalled", StreamFormat("flac"))) })
            assertTrue(report.summary()!!.contains("timed out"))
        } finally { StreamVerification.register(null) }
    }

    @Test fun invalidDecoderResultsAreRejected() = runTest {
        StreamVerification.register(object : StreamVerification.Verifier {
            override fun verify(url: String, headers: Map<String, String>, callback: StreamVerification.Callback) { callback.onResult("flac", 1400, 0, 24) }
        })
        try { assertNull(StreamVerification.verify(SourceStream("https://example.test/bad"))) }
        finally { StreamVerification.register(null) }
    }

    @Test fun crossCodecBitratesDoNotInventAnUpgrade() {
        val opus = StreamFormat("opus", 146)
        val aac = StreamFormat("aac", 320)
        assertFalse(SourceResolver.isBetter(aac, opus))
        assertFalse(SourceResolver.isBetter(opus, aac))
        assertFalse(SourceResolver.worthSwapping(aac, opus))
        assertFalse(SourceResolver.worthSwapping(StreamFormat(null, 1000), opus))
        assertTrue(SourceResolver.worthSwapping(StreamFormat("audio/aac", 320), StreamFormat("aac", 128)))
    }

    @Test fun preferredSaavnCanReplaceTheYouTubeFallbackWithoutChangingCodecRanking() {
        val opus = StreamFormat("Opus", 149)
        val aac = StreamFormat("audio/mp4; codecs=\"mp4a.40.2\"", 318)
        fun accepts(candidate: StreamFormat, baseline: StreamFormat?) =
            SourceResolver.worthSwapping(candidate, baseline, SourceKind.JIOSAAVN)
        assertTrue(accepts(aac, opus))
        assertTrue(accepts(aac, StreamFormat("AAC", 128)))
        assertFalse(accepts(aac.copy(kbps = 160), opus))
        assertFalse(accepts(aac.copy(kbps = null), opus))
        assertFalse(accepts(aac, opus.copy(kbps = 256)))
        assertFalse(accepts(aac, null))
        assertFalse(accepts(aac, StreamFormat("FLAC", 900)))
        assertFalse(accepts(aac, StreamFormat("eac3-joc", 128)))
        assertFalse(SourceResolver.worthSwapping(aac, opus, SourceKind.YOUTUBE))
        assertFalse(SourceResolver.isBetter(aac, opus))
    }

    @Test fun losslessFidelityUsesDecodedPrecisionRatherThanCompressionRate() {
        val cd = StreamFormat("flac", 1600, 44_100, 16, verified = true)
        val hiRes = StreamFormat("flac", 1000, 96_000, 24, verified = true)
        assertTrue(SourceResolver.isBetter(hiRes, cd))
        assertFalse(SourceResolver.isBetter(cd, hiRes))
        assertTrue(SourceResolver.worthSwapping(hiRes, cd))
        assertFalse(SourceResolver.worthSwapping(cd, cd))
        assertFalse(SourceResolver.worthSwapping(StreamFormat("aac", 1000), cd))
        assertFalse(SourceResolver.isBetter(cd.copy(kbps = 9999), cd))
    }

    @Test fun verifiedLosslessWinsOverAProviderThatOnlyClaimsLossless() = runTest {
        StreamVerification.register(object : StreamVerification.Verifier {
            override fun verify(url: String, headers: Map<String, String>, callback: StreamVerification.Callback) {
                if (url.endsWith("liar")) callback.onResult("mp3", 128, 44_100, 16)
                else callback.onResult("flac", 900, 96_000, 24)
            }
        })
        try {
            val selected = SourceResolver.bestAcross(listOf(ClaimingProvider("liar", 10), ClaimingProvider("actual", 100)),
                TrackMatcher.Target("Example", "Artist", 300), StreamRequest.Lossless)
            assertEquals("actual", selected?.first?.configId)
            assertEquals(24, selected?.second?.format?.bitDepth)
            assertTrue(selected?.second?.format?.verified == true)
        } finally { StreamVerification.register(null) }
    }

    private class ClaimingProvider(override val configId: String, val latency: Long) : MusicSource {
        override val kind = SourceKind.ADDON
        override val displayName = configId
        override suspend fun health(): SourceHealth = SourceHealth.Ok()
        override suspend fun search(query: String, limit: Int, waitForAll: Boolean, request: StreamRequest?) =
            listOf(Song(videoId = configId, title = "Example", artist = "Artist", durationText = "5:00"))
        override suspend fun stream(trackId: String, request: StreamRequest): SourceStream {
            delay(latency)
            return SourceStream("https://example.test/$configId", StreamFormat("flac", 9999, 192_000, 24))
        }
    }

    @Test fun reportsStayLocalToTheirLookupAndContainNoStreamUrls() = runTest {
        val one = SourceResolutionReport()
        val two = SourceResolutionReport()
        withContext(one) { SourceResolutionReport.record("timeout") }
        withContext(two) { SourceResolutionReport.record("provider_lossy") }
        assertTrue(one.summary()!!.contains("window"))
        assertTrue(two.summary()!!.contains("compressed"))
        assertFalse(one.summary()!!.contains("https://"))
    }

    @Test fun sourceFailuresAreNotReportedAsMissingTracks() = runTest {
        val failing = object : MusicSource {
            override val configId = "failing"
            override val kind = SourceKind.ADDON
            override val displayName = "Failing source"
            override suspend fun health(): SourceHealth = SourceHealth.Ok()
            override suspend fun search(query: String, limit: Int, waitForAll: Boolean, request: StreamRequest?): List<Song> =
                throw IllegalStateException("private service details")
            override suspend fun stream(trackId: String, request: StreamRequest): SourceStream = error("not reached")
        }
        val report = SourceResolutionReport()
        withContext(report) {
            SourceResolver.bestAcross(listOf(failing), TrackMatcher.Target("Example", "Artist", 300), StreamRequest.Lossless)
        }
        assertTrue(report.summary()!!.contains("failed"))
        assertFalse(report.summary()!!.contains("private service details"))
    }

    @Test fun incompatibleOutputIsNotReportedAsMissingRecording() = runTest {
        val report = SourceResolutionReport()
        withContext(report) {
            SourceResolutionReport.record("output_incompatible")
            SourceResolutionReport.record("no_match")
        }
        assertTrue(report.summary()!!.contains("output"))
    }
}
