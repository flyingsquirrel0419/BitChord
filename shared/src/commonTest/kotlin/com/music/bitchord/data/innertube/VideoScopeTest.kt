package com.music.bitchord.data.innertube

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class VideoScopeTest {
    @Test
    fun acceptsSwiftRawValuesAndEnumNames() {
        for (scope in listOf("videos", "VIDEOS", "Videos")) assertTrue(SearchBridge.isVideoScope(scope))
        for (scope in listOf("all", "songs", "artists", "")) assertFalse(SearchBridge.isVideoScope(scope))
    }
}
