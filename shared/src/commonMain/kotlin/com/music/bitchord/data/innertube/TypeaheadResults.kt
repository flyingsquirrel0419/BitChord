package com.music.bitchord.data.innertube

import com.music.bitchord.data.model.SearchHit

/** Alternate supplemental songs and browse cards before the client takes its visible prefix. */
internal fun mergeTypeaheadResults(mixed: List<SearchHit>, songs: List<SearchHit>): List<SearchHit> {
    val cards = mixed.distinctBy { it.videoId ?: it.browseId ?: it.title }
    if (songs.isEmpty() || cards.any { it.videoId != null }) return cards
    val tracks = songs.filter { it.videoId != null }.distinctBy { it.videoId }
    return buildList {
        repeat(maxOf(cards.size, tracks.size)) { index ->
            tracks.getOrNull(index)?.let { add(it) }
            cards.getOrNull(index)?.let { add(it) }
        }
    }
}
