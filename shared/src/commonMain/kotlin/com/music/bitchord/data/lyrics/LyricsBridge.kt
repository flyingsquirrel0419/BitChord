package com.music.bitchord.data.lyrics

import com.music.bitchord.data.settings.AppSettings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Races every enabled lyrics source in the user's order.
 *
 * [fetch] keeps the existing Swift callback (lines only).
 * [fetchAttributed] also reports which source won, for "Lyrics by {source}".
 */
object LyricsBridge {

    /** Read only a recording already matched by an enabled provider. */
    fun knownRecordingCode(videoId: String): String? = LyricsRepository.rememberedIsrc(videoId)

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    fun interface RecordingCallback {
        fun onRecording()
    }

    fun interface LyricsCallback {
        fun onResult(lines: List<LyricLineDto>)
    }

    /** Swift: show "Lyrics by {sourceLabel}". Empty [source] means embedded file lyrics. */
    fun interface AttributedLyricsCallback {
        fun onResult(source: String, sourceLabel: String, lines: List<LyricLineDto>)
    }

    /**
     * What the per-source picker knows about one provider for the current
     * track — upstream's `LyricsProviderState`.
     */
    enum class LyricsProviderState { NOT_FETCHED, FETCHING, FOUND, NOT_FOUND, BLOCKED }

    /** Swift: one provider's state changed. [lines] is non-empty only for FOUND. */
    fun interface SourceStateCallback {
        fun onSourceState(source: String, sourceLabel: String, state: LyricsProviderState, lines: List<LyricLineDto>)
    }

    /**
     * [fetchAttributed] plus the provider picker's feed: every enabled source
     * is announced FETCHING when its attempt starts, then FOUND (with its
     * lines, so a tap can apply them from memory), NOT_FOUND, or BLOCKED when
     * the provider refuses third-party access
     * settles, and a cancelled race loser returns to NOT_FETCHED. The winner
     * also arrives through [callback], so the lyrics pane and the picker
     * cannot disagree about who won. A romanised retry reports its state changes
     * into the same stream so the picker can show the later result.
     *
     * [onSourceState] fires from the repository's provider jobs — background,
     * concurrently — so the host must hop to its main actor before touching
     * UI state. (The events of one source arrive in order; sources overlap.)
     */
    fun fetchWithSourceStates(
        title: String,
        artist: String,
        durationMs: Long,
        album: String?,
        videoId: String?,
        localPath: String?,
        refresh: Boolean,
        callback: AttributedLyricsCallback,
        onSourceState: SourceStateCallback,
        onCachedRecording: RecordingCallback?,
    ) {
        scope.launch {
            // The repository fires started and result from the provider job
            // itself — concurrently, on Dispatchers.Default — so the last state
            // per source sits behind a mutex. A retry can update an earlier miss.
            val lock = Mutex()
            val states = mutableMapOf<String, LyricsProviderState>()
            val found = mutableMapOf<String, List<LyricLineDto>>()
            // Embedded tags may change independently. Cache only identified catalogue tracks.
            val key = if (localPath == null && !videoId.isNullOrBlank() && AppSettings.syncedLyrics.value && durationMs > 0)
                listOf("original-v1", videoId, durationMs / 1000, AppSettings.lyricsSourcesSet(),
                    AppSettings.lyricsSourceOrderList(), AppSettings.prioritizeSyllableSync.value).joinToString("|")
            else null
            if (!refresh && key != null) {
                val original = TranslationCache.document(key)
                val cached = original?.let {
                    runCatching { Json.decodeFromString(CachedLyric.serializer(), it) }.getOrNull()
                }
                if (cached != null && cached.providers[cached.winner]?.isNotEmpty() == true) {
                    val video = videoId.orEmpty()
                    if (knownRecordingCode(video) == null) LyricsRepository.remember(video, cached.isrc)
                    for ((name, rows) in cached.providers) {
                        val provider = LyricsSource.entries.firstOrNull { it.name == name } ?: continue
                        onSourceState.onSourceState(name, provider.label, LyricsProviderState.FOUND, rows)
                    }
                    val winner = LyricsSource.entries.firstOrNull { it.name == cached.winner }
                    if (winner != null) {
                        callback.onResult(winner.name, winner.label, cached.providers.getValue(winner.name))
                        // Deliver cached lines first. Older documents omitted recording identity.
                        if (onCachedRecording != null && knownRecordingCode(video) == null &&
                            title.isNotBlank() && artist.isNotBlank() && AppSettings.syncedLyrics.value) {
                            val code = recoverRecording(title, artist, durationMs, album)
                            if (code != null && AppSettings.syncedLyrics.value && knownRecordingCode(video) == null) {
                                LyricsRepository.remember(video, code)
                                knownRecordingCode(video)?.let { valid ->
                                    onCachedRecording.onRecording()
                                    runCatching {
                                        if (TranslationCache.document(key) == original) {
                                            TranslationCache.store(key, Json.encodeToString(CachedLyric.serializer(), cached.copy(isrc = valid)))
                                        }
                                    }
                                }
                            }
                        }
                        return@launch
                    }
                }
            }
            suspend fun report(source: LyricsSource, state: LyricsProviderState, lines: List<LyricLineDto> = emptyList()) {
                val fresh = lock.withLock {
                    if (key != null && !lines.isNullOrEmpty()) found[source.name] = lines
                    if (states[source.name] == state) false
                    else { states[source.name] = state; true }
                }
                if (fresh) onSourceState.onSourceState(source.name, source.label, state, lines)
            }
            val (source, lines) = runCatching {
                lookup(
                    title, artist, durationMs, album, videoId, localPath,
                    onSourceStarted = { report(it, LyricsProviderState.FETCHING) },
                    onSourceResult = { source, result ->
                        if (result != null) report(source, LyricsProviderState.FOUND, result.lines)
                        else report(source, LyricsProviderState.NOT_FOUND)
                    },
                    onSourceCancelled = { report(it, LyricsProviderState.NOT_FETCHED) },
                    onSourceBlocked = { report(it, LyricsProviderState.BLOCKED) },
                )
            }.getOrElse { null to emptyList() }
            callback.onResult(source?.name.orEmpty(), source?.label.orEmpty(), lines)
            if (key != null && source != null && lines.isNotEmpty()) {
                val snapshot = lock.withLock { found.toMap() + (source.name to lines) }
                runCatching {
                    TranslationCache.store(key, Json.encodeToString(CachedLyric.serializer(), CachedLyric(source.name, snapshot, knownRecordingCode(videoId.orEmpty()))))
                }
            }
        }
    }

    fun fetch(title: String, artist: String, durationMs: Long, callback: LyricsCallback) {
        fetch(title, artist, durationMs, album = null, callback)
    }

    fun fetch(
        title: String,
        artist: String,
        durationMs: Long,
        album: String?,
        callback: LyricsCallback,
    ) = fetch(title, artist, durationMs, album, videoId = null, callback)

    fun fetch(
        title: String,
        artist: String,
        durationMs: Long,
        album: String?,
        videoId: String?,
        callback: LyricsCallback,
    ) = fetchAttributed(title, artist, durationMs, album, videoId, localPath = null) { _, _, lines ->
        callback.onResult(lines)
    }

    /**
     * Same race as [fetch], plus source attribution and an optional local file
     * to read embedded lyrics from first (downloaded/local tracks).
     */
    fun fetchAttributed(
        title: String,
        artist: String,
        durationMs: Long,
        album: String?,
        videoId: String?,
        localPath: String?,
        callback: AttributedLyricsCallback,
    ) {
        scope.launch {
            val (source, lines) = runCatching {
                lookup(title, artist, durationMs, album, videoId, localPath)
            }.getOrElse { null to emptyList() }
            callback.onResult(source?.name.orEmpty(), source?.label.orEmpty(), lines)
        }
    }

    /** Read lyrics already tagged into a local/downloaded file. */
    fun fetchEmbedded(path: String, callback: LyricsCallback) {
        scope.launch {
            val lines = runCatching { EmbeddedLyrics.forPath(path) }.getOrNull().orEmpty()
            callback.onResult(lines)
        }
    }

    suspend fun lyrics(
        title: String,
        artist: String,
        durationMs: Long,
        album: String? = null,
        videoId: String? = null,
    ): List<LyricLineDto> = lookup(title, artist, durationMs, album, videoId, localPath = null).second

    private suspend fun lookup(
        title: String,
        artist: String,
        durationMs: Long,
        album: String?,
        videoId: String?,
        localPath: String?,
        onSourceStarted: (suspend (LyricsSource) -> Unit)? = null,
        onSourceResult: (suspend (LyricsSource, LyricsRepository.Result?) -> Unit)? = null,
        onSourceCancelled: (suspend (LyricsSource) -> Unit)? = null,
        onSourceBlocked: (suspend (LyricsSource) -> Unit)? = null,
    ): Pair<LyricsSource?, List<LyricLineDto>> {
        val embedded = if (!localPath.isNullOrBlank()) EmbeddedLyrics.forPath(localPath) else null
        if (!embedded.isNullOrEmpty() && LyricsRepository.hasTiming(embedded)) return null to embedded
        if (!AppSettings.syncedLyrics.value) return null to embedded.orEmpty()
        val sources = AppSettings.lyricsSourcesSet()
        if (sources.isEmpty()) return null to embedded.orEmpty()
        // An unknown duration is not a reason to give up. Upstream defers and
        // re-runs when the length arrives rather than answering "no lyrics" for
        // the whole track — a length-dependent provider matching worse is a
        // better trade than nothing at all, and the host re-fetches on
        // `handleDuration` for exactly this case.
        val found = LyricsRepository.lyrics(
            videoId = videoId.orEmpty(),
            title = title,
            artist = artist,
            durationMs = durationMs,
            album = album,
            sources = sources,
            order = AppSettings.lyricsSourceOrderList(),
            prioritizeSyllableSync = AppSettings.prioritizeSyllableSync.value,
            onSourceStarted = onSourceStarted,
            onSourceResult = onSourceResult,
            onSourceCancelled = onSourceCancelled,
            onSourceBlocked = onSourceBlocked,
        )
        if (found != null && LyricsRepository.hasTiming(found.lines)) {
            return found.source to found.lines
        }

        // Retry non-Latin queries in Latin script when no timed lyric was found.
        if (title.any { isNonLatinLetter(it) } || artist.any { isNonLatinLetter(it) }) {
            val romanizedTitle = LyricsTranslation.romanizeText(title) ?: title
            val romanizedArtist = LyricsTranslation.romanizeText(artist) ?: artist
            if (romanizedTitle != title || romanizedArtist != artist) {
                com.music.bitchord.data.DebugLog.d("lyrics F13: retrying with romanised query '$romanizedTitle' - '$romanizedArtist'")
                val secondPass = LyricsRepository.lyrics(
                    videoId = "", // videoId was for native; empty forces provider text search
                    title = romanizedTitle,
                    artist = romanizedArtist,
                    durationMs = durationMs,
                    album = album,
                    sources = sources,
                    order = AppSettings.lyricsSourceOrderList(),
                    prioritizeSyllableSync = AppSettings.prioritizeSyllableSync.value,
                    onSourceStarted = onSourceStarted,
                    onSourceResult = onSourceResult,
                    onSourceCancelled = onSourceCancelled,
                    onSourceBlocked = onSourceBlocked,
                )
                if (secondPass != null && LyricsRepository.hasTiming(secondPass.lines)) {
                    return secondPass.source to secondPass.lines
                }
                if (found == null && embedded.isNullOrEmpty() && secondPass != null) {
                    return secondPass.source to secondPass.lines
                }
            }
        }
        if (!embedded.isNullOrEmpty()) return null to embedded
        return found?.source to found?.lines.orEmpty()
    }

    // ---- Translation -------------------------------------------------------

    /**
     * Translate the lyric into [targetLanguageTag].
     *
     * One call rather than an exposed [LyricsTranslation], because the answer is
     * three-valued and the host should not have to re-derive which: a
     * translation, "these are already in that language", or nothing. The last of
     * those is a normal outcome — an empty lyric, a failure, a language the
     * endpoint does not carry — and must not be reported as an error.
     */
    fun translate(
        trackId: String,
        linesJson: String,
        targetLanguageTag: String,
        callback: TranslationCallback,
    ) {
        scope.launch {
            val lines = decodeLines(linesJson)
            val result = if (lines.isEmpty()) {
                LyricsTranslation.Result.Unavailable
            } else {
                runCatching { LyricsTranslation.translate(trackId, lines, targetLanguageTag) }
                    .getOrElse { LyricsTranslation.Result.Unavailable }
            }
            when (result) {
                is LyricsTranslation.Result.Translated -> callback.onResult(
                    status = "translated",
                    document = encodeLines(result.lines),
                    sourceLanguage = result.sourceLanguage,
                    fromCache = result.fromCache,
                )
                is LyricsTranslation.Result.SameLanguage -> callback.onResult(
                    status = "same",
                    document = linesJson,
                    sourceLanguage = result.language,
                    fromCache = true,
                )
                LyricsTranslation.Result.Unavailable -> callback.onResult(
                    status = "unavailable", document = "", sourceLanguage = "", fromCache = false,
                )
            }
        }
    }

    /**
     * Put the lyric into Latin script.
     *
     * Distinct from translating, and reported distinctly: a Japanese lyric asked
     * for in English is a translation, and the same lyric asked for as romaji is
     * a pronunciation. Conflating the two produced requests nothing could answer.
     */
    fun romanize(
        trackId: String,
        linesJson: String,
        targetLanguageTag: String,
        callback: TranslationCallback,
    ) {
        scope.launch {
            val lines = decodeLines(linesJson)
            val result = if (lines.isEmpty()) {
                LyricsTranslation.RomanizationResult.Unavailable
            } else {
                runCatching { LyricsTranslation.romanize(trackId, lines, targetLanguageTag) }
                    .getOrElse { LyricsTranslation.RomanizationResult.Unavailable }
            }
            when (result) {
                is LyricsTranslation.RomanizationResult.Romanized -> callback.onResult(
                    status = "translated",
                    document = encodeLines(result.lines),
                    sourceLanguage = result.sourceLanguage,
                    fromCache = result.fromCache,
                )
                // Already Latin: not a failure, and not a translation either. The
                // host shows the original and says there was nothing to do.
                LyricsTranslation.RomanizationResult.AlreadyRomanized -> callback.onResult(
                    status = "same", document = linesJson, sourceLanguage = "", fromCache = true,
                )
                LyricsTranslation.RomanizationResult.Unavailable -> callback.onResult(
                    status = "unavailable", document = "", sourceLanguage = "", fromCache = false,
                )
            }
        }
    }

    /**
     * Every language the translate and romanise buttons offer.
     *
     * One document rather than two calls, because the host draws one picker and
     * the two lists differ; making it ask twice would mean it could render a
     * half-loaded list.
     */
    fun languagesJson(): String {
        val translate = TRANSLATION_LANGUAGES.joinToString(",", prefix = "[", postfix = "]") {
            """{"code":${quote(it.code)},"name":${quote(it.fallbackName)},"romanizable":false}"""
        }
        val romanize = ROMANIZATION_LANGUAGES.joinToString(",", prefix = "[", postfix = "]") {
            """{"code":${quote(it.code)},"name":${quote(it.fallbackName)},"romanizable":true}"""
        }
        return """{"translate":$translate,"romanize":$romanize}"""
    }

    private suspend fun recoverRecording(title: String, artist: String, durationMs: Long, album: String?): String? =
        withTimeoutOrNull(2500L) {
            val name = title.forLyricsSearch(artist)
            val performer = artist.artistForLyricsSearch()
            if (!name.isUsableLyricsQuery() || performer.isBlank()) return@withTimeoutOrNull null
            for (source in AppSettings.lyricsSourceOrderList()) {
                if (!AppSettings.syncedLyrics.value || source !in AppSettings.lyricsSourcesSet()) continue
                val code = try {
                    when (source) {
                        LyricsSource.BINI_LYRICS -> BiniLyrics.identify(name, performer, durationMs, album)?.isrc
                        LyricsSource.LRC_RED -> LrcRed.search(name, performer, durationMs)?.takeIf { it.duration != null }?.isrc
                        else -> null
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                    null
                }
                if (!code.isNullOrBlank()) return@withTimeoutOrNull code
            }
            null
        }

    @Serializable
    internal data class CachedLyric(
        val winner: String,
        val providers: Map<String, List<LyricLineDto>>,
        val isrc: String? = null,
    )

    fun cachedDeviceLyrics(key: String): String? = TranslationCache.document("device-v1|$key")
    fun storeDeviceLyrics(key: String, document: String) = TranslationCache.store("device-v1|$key", document)

    fun clearTranslationCache() = TranslationCache.clear()

    private fun decodeLines(document: String): List<LyricLineDto> = runCatching {
        lyricsJson.decodeFromString(LyricLineList.serializer(), document).lines
    }.getOrDefault(emptyList())

    private fun encodeLines(lines: List<LyricLineDto>): String = runCatching {
        lyricsJson.encodeToString(LyricLineList.serializer(), LyricLineList(lines))
    }.getOrDefault(EMPTY_LINES)

    private fun quote(value: String): String = buildString {
        append('"')
        value.forEach { ch ->
            when {
                ch == '"' -> append("\\\"")
                ch == '\\' -> append("\\\\")
                ch == '\n' -> append("\\n")
                ch == '\r' -> append("\\r")
                ch == '\t' -> append("\\t")
                ch.code < 0x20 -> append("\\u").append(ch.code.toString(16).padStart(4, '0'))
                else -> append(ch)
            }
        }
        append('"')
    }
}

/** A lyric as it crosses the bridge. */
@Serializable
internal data class LyricLineList(val lines: List<LyricLineDto> = emptyList())

private const val EMPTY_LINES = """{"lines":[]}"""

/** The host-facing shape of a translation or a romanisation. */
interface TranslationCallback {
    /**
     * @param status `translated`, `same` (already in that language or already
     *   Latin) or `unavailable`. None of the three is an error.
     * @param document the lyric as a [LyricLineList]; empty when unavailable.
     * @param sourceLanguage what it was translated from, when known.
     * @param fromCache whether this came off disk rather than off the network —
     *   exposed so the host can say "already translated" rather than showing a
     *   spinner for something that is about to appear instantly.
     */
    fun onResult(
        status: String,
        document: String,
        sourceLanguage: String,
        fromCache: Boolean,
    )
}
