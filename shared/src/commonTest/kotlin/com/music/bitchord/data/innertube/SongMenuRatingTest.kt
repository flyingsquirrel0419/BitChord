package com.music.bitchord.data.innertube

import kotlinx.serialization.json.Json
import kotlin.test.Test
import kotlin.test.assertEquals

class SongMenuRatingTest {
    @Test fun readsRatingFromMatchingQueueItem() {
        val response = Json.parseToJsonElement("""{"items":[
          {"playlistPanelVideoRenderer":{"videoId":"other","likeButtonRenderer":{"likeStatus":"DISLIKE"}}},
          {"playlistPanelVideoRenderer":{"videoId":"wanted","likeButtonRenderer":{"likeStatus":"LIKE"}}}
        ]}""")
        assertEquals("LIKE", InnertubeParser.parseSongMenu(response, "wanted")?.likeStatus)
    }

    @Test fun readsRatingFromPlayerBarWhenQueueOmitsIt() {
        val response = Json.parseToJsonElement("""{"musicPlayerBarRenderer":{"likeButtonRenderer":{"likeStatus":"LIKE"}}}""")
        assertEquals("LIKE", InnertubeParser.parseSongMenu(response, "wanted")?.likeStatus)
    }
}
