package com.metrolist.innertubex.extraction

import kotlin.test.Test
import kotlin.test.assertEquals

class PlaybackFailureDetailTest {
    @Test
    fun sameErrorStatusCanCarryDifferentSafeDetails() {
        fun detail(text: String?) = PlayabilityFailure("ERROR", text).reportDetail()
        assertEquals(PlaybackFailureDetail.NO_REASON, detail(null))
        assertEquals(PlaybackFailureDetail.TEMPORARY, detail("Temporarily unavailable"))
        assertEquals(PlaybackFailureDetail.REGION, detail("Not available in your country"))
        assertEquals(PlaybackFailureDetail.PRIVATE, detail("This video is private"))
        assertEquals(PlaybackFailureDetail.REMOVED, detail("This video has been removed"))
        assertEquals(PlaybackFailureDetail.UNAVAILABLE, detail("Video unavailable"))
        assertEquals(PlaybackFailureDetail.OTHER, detail("user@example.test private title"))
    }
}
