package com.music.bitchord.data.lyrics

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class LyricsFallbackTest {
    private val plain = LyricsRepository.Result(
        LyricsSource.YOUTUBE_MUSIC, listOf(LyricLineDto(timeMs = 0, text = "Words")),
    )
    private val timed = LyricsRepository.Result(
        LyricsSource.LRCLIB, listOf(LyricLineDto(timeMs = 1000, text = "Words")),
    )

    /** Named so `null` is the answer; `CompletableDeferred(null)` can mean "no parent job", which never completes. */
    private fun missed() = CompletableDeferred<LyricsRepository.Result?>(value = null)

    @Test fun keepsSearchingAfterPlainLyrics() = runTest {
        val result = LyricsRepository.firstTimedOrPlain(listOf(
            CompletableDeferred(plain), missed(), CompletableDeferred(timed),
        ))
        assertEquals(timed, result)
    }

    @Test fun keepsPlainLyricsWhenAllTimedSourcesMiss() = runTest {
        assertEquals(plain, LyricsRepository.firstTimedOrPlain(listOf(
            CompletableDeferred(plain), missed(),
        )))
        assertNull(LyricsRepository.firstTimedOrPlain(listOf(missed())))
    }
}
