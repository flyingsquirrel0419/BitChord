package com.music.bitchord.data.innertube

import com.music.bitchord.data.model.SearchHit
import kotlin.test.Test
import kotlin.test.assertEquals

class TypeaheadResultsTest {
    private val artist = SearchHit(kind = "ARTIST", title = "Artist", browseId = "a")
    private val album = SearchHit(kind = "ALBUM", title = "Album", browseId = "b")
    private val cards = listOf(artist, album)
    private val songs = (1..20).map { SearchHit(kind = "SONG", title = "Track $it", videoId = "$it") }

    @Test
    fun longSupplementKeepsBothBrowseCardsVisible() {
        val visible = mergeTypeaheadResults(cards, songs).take(15)
        assertEquals(cards, visible.filter { it.browseId != null })
        assertEquals(songs.take(13), visible.filter { it.videoId != null })
    }

    @Test
    fun duplicatesDoNotConsumeVisibleSlots() {
        assertEquals(listOf(songs.first(), artist, album),
            mergeTypeaheadResults(cards + artist, listOf(songs.first(), songs.first(), album)))
    }

    @Test
    fun preserveOriginalOrderingWithoutSupplement() {
        assertEquals(cards, mergeTypeaheadResults(cards, emptyList()))
        assertEquals(cards + songs, mergeTypeaheadResults(cards + songs, songs))
        assertEquals(songs, mergeTypeaheadResults(emptyList(), songs))
    }
}
