package com.music.bitchord.data.lyrics

import kotlinx.serialization.json.Json
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class RecordingCacheTest {
    @Test
    fun cacheRestoresRecordingWithoutChangingLyrics() {
        val serializer = LyricsBridge.CachedLyric.serializer()
        val legacy = Json.decodeFromString(serializer, """{"winner":"LRC_RED","providers":{}}""")
        assertNull(legacy.isrc)
        val updated = legacy.copy(isrc = "USABC2401234")
        assertEquals(updated, Json.decodeFromString(serializer, Json.encodeToString(serializer, updated)))
    }

    @Test
    fun recordingIsScopedToTheVideoAndRejectsInvalidCodes() {
        val video = "test-recording-cache"
        LyricsRepository.remember(video, " us-abc-24-01234 ")
        LyricsRepository.remember(video, "invalid")
        assertEquals("USABC2401234", LyricsBridge.knownRecordingCode(video))
        assertNull(LyricsBridge.knownRecordingCode("another-test-video"))
        LyricsRepository.remember("", "USABC2401234")
        assertNull(LyricsBridge.knownRecordingCode(""))
    }
}
