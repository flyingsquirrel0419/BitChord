package com.music.bitchord.data.innertube

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlin.test.Test
import kotlin.test.assertEquals

class ArtistPageParserTest {
    @Test
    fun readsArtistHeaderAndShelvesFromBothColumns() {
        val response = Json.parseToJsonElement("""
            {"contents":{"twoColumnBrowseResultsRenderer":{
              "tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[
                {"musicCarouselShelfRenderer":{
                  "header":{"musicCarouselShelfBasicHeaderRenderer":{"title":{"runs":[{"text":"Albums"}]}}},
                  "contents":[{"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"First album"}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb1"}}}}]
                }}
              ]}}}}],
              "secondaryContents":{"sectionListRenderer":{"contents":[
                {"musicShelfRenderer":{"contents":[{"musicResponsiveListItemRenderer":{
                  "playlistItemData":{"videoId":"song1"},
                  "flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"A song"}]}}}]
                }}]}}
              ]}},
              "primaryContents":{"musicVisualHeaderRenderer":{"title":{"runs":[{"text":"An artist"}]}}}
            }}}
        """).jsonObject
        val page = InnertubeParser.parseArtistPage(response)
        assertEquals("An artist", page.name)
        assertEquals(listOf("song1"), page.songs.map { it.videoId })
        assertEquals(listOf("Albums"), page.sections.map { it.title })
        assertEquals("MPREb1", page.sections.single().items.single().browseId)
    }
}
