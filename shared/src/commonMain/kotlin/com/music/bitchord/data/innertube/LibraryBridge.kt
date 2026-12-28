package com.music.bitchord.data.innertube

import com.music.bitchord.data.model.HomeFeed
import com.music.bitchord.data.model.HomeShelf
import com.music.bitchord.data.model.Song
import com.music.bitchord.data.model.ShelfItem
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/**
 * Signed-in library shelves — playlists, albums, artists — matching upstream
 * `LibraryScreen`. Track lists are not drawn as card rows: a run of songs
 * from one album becomes a row of identical sleeves.
 */
object LibraryBridge {

    private const val LIBRARY_SONGS = "VLLM"

    private val bridgeScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val json = Json { ignoreUnknownKeys = true }

    private val FEEDS = listOf(
        "Playlists" to "FEmusic_liked_playlists",
        "Albums" to "FEmusic_liked_albums",
        "Artists" to "FEmusic_library_corpus_track_artists",
        "Subscriptions" to "FEmusic_library_corpus_artists",
        "Podcasts" to "FEmusic_library_non_music_audio_list",
    )

    fun interface FeedCallback {
        fun onResult(json: String?, message: String?)
    }

    /**
     * The account's Liked Music playlist, shared with the player's like button. Same
     * `[Song]` JSON contract as the history bridge, decoded Apple-side into
     * `[YouTubeSong]`.
     */
    fun librarySongs(callback: FeedCallback) {
        val generation = Innertube.sessionGeneration
        bridgeScope.launch {
            try {
                Innertube.checkSession(generation)
                Innertube.ensureSessionScope()
                if (Innertube.cookie == null) {
                    Innertube.checkSession(generation)
                    callback.onResult(
                        json.encodeToString(ListSerializer(Song.serializer()), emptyList()),
                        null,
                    )
                    return@launch
                }
                val songs = linkedMapOf<String, Song>()
                var page = Innertube.browse(LIBRARY_SONGS)
                val seenTokens = mutableSetOf<String>()
                for (attempt in 0 until 50) {
                    Innertube.checkSession(generation)
                    InnertubeParser.collectSongsDeep(page).forEach { song -> songs.getOrPut(song.videoId) { song } }
                    val token = InnertubeParser.continuationToken(page) ?: break
                    if (!seenTokens.add(token)) break
                    if (attempt == 49) break
                    page = Innertube.browseContinuation(token)
                }
                Innertube.checkSession(generation)
                com.music.bitchord.data.LikeState.seedLiked(songs.keys)
                callback.onResult(json.encodeToString(ListSerializer(Song.serializer()), songs.values.toList()), null)
            } catch (e: Throwable) {
                callback.onResult(null, e.message ?: e.toString())
            }
        }
    }

    // A partial uploads list is still useful if a continuation fails. Bound
    // both the number of pages and time spent holding up the other shelves.
    private suspend fun uploadsShelf(generation: Long): HomeShelf? {
        val items = linkedMapOf<String, ShelfItem>()
        try {
            withTimeoutOrNull(6_000L) {
                var page = Innertube.browse("FEmusic_library_privately_owned_tracks")
                val seen = mutableSetOf<String>()
                for (index in 1..20) {
                    Innertube.checkSession(generation)
                    for (song in InnertubeParser.collectSongsDeep(page)) {
                        if (song.videoId.isBlank()) continue
                        items.getOrPut(song.videoId) {
                            ShelfItem(song.title, song.artist, song.thumbnailUrl, videoId = song.videoId)
                        }
                    }
                    val token = InnertubeParser.continuationToken(page) ?: break
                    if (index == 20 || !seen.add(token)) break
                    page = Innertube.browseContinuation(token, requireIdentity = true)
                }
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            // The optional shelf must not prevent access to playlists and albums.
        }
        Innertube.checkSession(generation)
        UpstreamPlaybackExtractor.rememberUploads(items.keys, generation)
        UpstreamPlaybackExtractor.prewarmUploads()
        return if (items.isEmpty()) null else HomeShelf("Uploads", items.values.toList())
    }

    fun prewarmUploads() = UpstreamPlaybackExtractor.prewarmUploads()

    fun library(callback: FeedCallback) {
        val generation = Innertube.sessionGeneration
        bridgeScope.launch {
            try {
                Innertube.checkSession(generation)
                Innertube.ensureSessionScope()
                if (Innertube.cookie == null) {
                    Innertube.checkSession(generation)
                    callback.onResult(
                        json.encodeToString(HomeFeed.serializer(), HomeFeed(emptyList())),
                        null,
                    )
                    return@launch
                }
                val shelves = coroutineScope {
                    val uploads = async { uploadsShelf(generation) }
                    FEEDS.map { (title, browseId) ->
                        async {
                            val items = InnertubeParser.parseLibraryItems(Innertube.browse(browseId))
                            HomeShelf(title, items)
                        }
                    }.awaitAll().filter { it.items.isNotEmpty() } + listOfNotNull(uploads.await())
                }
                Innertube.checkSession(generation)
                callback.onResult(
                    json.encodeToString(HomeFeed.serializer(), HomeFeed(shelves)),
                    null,
                )
            } catch (e: Throwable) {
                callback.onResult(null, e.message ?: e.toString())
            }
        }
    }
}
