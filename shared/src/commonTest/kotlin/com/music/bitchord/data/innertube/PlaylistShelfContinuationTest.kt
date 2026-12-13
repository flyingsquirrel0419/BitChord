package com.music.bitchord.data.innertube

import kotlinx.serialization.json.Json
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class PlaylistShelfContinuationTest {
    private fun row(id: String, member: Boolean): String {
        val setId = if (member) """, "playlistSetVideoId":"set-$id"""" else ""
        return """
            {"musicResponsiveListItemRenderer":{
                "playlistItemData":{"videoId":"$id"$setId},
                "flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{
                    "text":{"runs":[{"text":"Song $id"}]}
                }}]
            }}
        """
    }

    private fun initialPage(extra: String = "") = Json.parseToJsonElement("""
        {"contents":{"twoColumnBrowseResultsRenderer":{"secondaryContents":{
            "sectionListRenderer":{"contents":[
                {"musicPlaylistShelfRenderer":{"contents":[
                    ${(1..10).joinToString { row("track$it", true) }}$extra
                ]}},
                {"musicShelfRenderer":{
                    "contents":[${(1..7).joinToString { row("suggestion$it", false) }}],
                    "continuations":[{"nextContinuationData":{"continuation":"suggestions"}}]
                }}
            ]}
        }}}}
    """)

    @Test
    fun shortPlaylistEndsBeforeSuggestions() {
        val root = initialPage()
        assertEquals("suggestions", InnertubeParser.continuationToken(root))
        val page = assertNotNull(InnertubeParser.parsePlaylistShelf(root))
        assertEquals((1..10).map { "track$it" }, page.songs.map { it.videoId })
        assertEquals(7, page.suggested.size)
        assertNull(page.continuation)
    }

    @Test
    fun longPlaylistFollowsItsOwnCommand() {
        val root = initialPage(""",{"continuationItemRenderer":{
            "continuationEndpoint":{"continuationCommand":{"token":"tracks"}}
        }}""")
        assertEquals("tracks", InnertubeParser.parsePlaylistShelf(root)?.continuation)
    }

    @Test
    fun laterPagesOnlyFollowPlaylistTokens() {
        for (token in listOf("next", null)) {
            val next = token?.let { """{"nextContinuationData":{"continuation":"$it"}}""" }.orEmpty()
            val root = Json.parseToJsonElement("""
                {"continuationContents":{
                    "musicShelfContinuation":{
                        "continuations":[{"nextContinuationData":{"continuation":"suggestions"}}]
                    },
                    "musicPlaylistShelfContinuation":{
                        "contents":[${row("track11", true)}],"continuations":[$next]
                    }
                }}
            """)
            val page = assertNotNull(InnertubeParser.parsePlaylistShelf(root))
            assertEquals("track11", page.songs.single().videoId)
            assertEquals(token, page.continuation)
        }
    }
}
