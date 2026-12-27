package com.music.bitchord.data.http

import kotlin.test.Test
import kotlin.test.assertEquals

class RedirectTargetTest {
    private val from = "https://a.example/videoplayback?id=1&mn=x%2Cy"

    @Test fun replacesTheQueryInsteadOfAddingToIt() {
        val location = "https://b.example/videoplayback?id=1&mn=z&met=17%2C&sig=A%3D%3D&redirect_counter=1"
        assertEquals(location, redirectTarget(from, location))
    }

    @Test fun resolvesARelativeLocation() {
        assertEquals("https://a.example/other?k=v", redirectTarget(from, "/other?k=v"))
    }

    @Test fun chainedRedirectsDoNotCarryOldParametersForward() {
        val second = redirectTarget(from, "https://b.example/audio?id=2&hop=1")
        val final = redirectTarget(second, "https://c.example/audio?id=3&hop=2")
        assertEquals("https://c.example/audio?id=3&hop=2", final)
        assertEquals("https://c.example/end", redirectTarget(final, "/end"))
    }
}
