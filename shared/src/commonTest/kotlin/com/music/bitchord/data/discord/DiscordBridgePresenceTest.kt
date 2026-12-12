package com.music.bitchord.data.discord

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse

class DiscordBridgePresenceTest {
    @Test fun publicAlbumArtIsIncludedInPresence() {
        val payload = DiscordBridge.presencePayload(
            title = "Song", artist = "Artist", album = "Album",
            positionMs = 1000, durationMs = 100000, speed = 1f,
            videoId = "abcdefghijk", thumbnailUrl = "https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg",
        )
        val activity = Json.parseToJsonElement(payload).jsonObject["d"]!!.jsonObject["activities"]!!
            .jsonArray.first().jsonObject
        assertEquals("1411019391843172514", activity["application_id"]!!.jsonPrimitive.content)
        assertEquals("https://i.ytimg.com/vi/abcdefghijk/hqdefault.jpg",
            activity["assets"]!!.jsonObject["large_image"]!!.jsonPrimitive.content)
    }

    @Test fun localArtworkReferenceIsNotPublished() {
        val payload = DiscordBridge.presencePayload(
            title = "Song", artist = "Artist", album = null,
            positionMs = 0, durationMs = 100000, speed = 1f,
            videoId = null, thumbnailUrl = "local-artwork:/private/cover.jpg",
        )
        val activity = Json.parseToJsonElement(payload).jsonObject["d"]!!.jsonObject["activities"]!!
            .jsonArray.first().jsonObject
        assertFalse("assets" in activity)
    }

    @Test fun stableYoutubeImageTakesPriorityOverTransientArtworkUrl() {
        val payload = DiscordBridge.presencePayload(
            title = "Song", artist = "Artist", album = null,
            positionMs = 0, durationMs = 100000, speed = 1f,
            videoId = "fC3bOM8whxA", thumbnailUrl = "https://lh3.googleusercontent.com/signed-image=w544-h544",
        )
        val activity = Json.parseToJsonElement(payload).jsonObject["d"]!!.jsonObject["activities"]!!
            .jsonArray.first().jsonObject
        assertEquals("https://i.ytimg.com/vi/fC3bOM8whxA/hqdefault.jpg",
            activity["assets"]!!.jsonObject["large_image"]!!.jsonPrimitive.content)
    }
}
