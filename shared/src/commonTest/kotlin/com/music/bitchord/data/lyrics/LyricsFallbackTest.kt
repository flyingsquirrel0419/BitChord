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

    @Test fun keepsSearchingAfterPlainLyrics() = runTest {
        val result = LyricsRepository.firstTimedOrPlain(listOf(
            CompletableDeferred(plain), CompletableDeferred(null), CompletableDeferred(timed),
        ))
        assertEquals(timed, result)
    }

    @Test fun keepsPlainLyricsWhenAllTimedSourcesMiss() = runTest {
        assertEquals(plain, LyricsRepository.firstTimedOrPlain(listOf(
            CompletableDeferred(plain), CompletableDeferred(null),
        )))
        assertNull(LyricsRepository.firstTimedOrPlain(listOf(CompletableDeferred(null))))
    }
}
