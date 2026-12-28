package com.music.bitchord.data.innertube

import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.InnerTubeLogger
import com.metrolist.innertubex.cipher.PlayerConfigRepository
import com.metrolist.innertubex.cipher.RemotePlayerConfigStore
import com.metrolist.innertubex.cipher.YouTubeCipherService
import com.metrolist.innertubex.extraction.AudioCodecPreference
import com.metrolist.innertubex.extraction.AudioQuality
import com.metrolist.innertubex.extraction.ContentHints
import com.metrolist.innertubex.extraction.ExtractedStream
import com.metrolist.innertubex.extraction.InnerTubeExtractor
import com.metrolist.innertubex.extraction.StreamResolveException
import com.metrolist.innertubex.extraction.generateClientPlaybackNonce
import com.metrolist.innertubex.models.YouTubeClient
import com.metrolist.innertubex.models.YouTubeLocale
import com.music.bitchord.data.DebugLog
import com.music.bitchord.data.http.Http
import com.music.bitchord.data.settings.PlatformSettings
import com.music.bitchord.data.settings.YtmCodecPreference
import io.ktor.client.statement.bodyAsText
import kotlin.concurrent.atomics.AtomicReference
import kotlin.concurrent.atomics.ExperimentalAtomicApi
import kotlin.time.TimeSource
import kotlin.time.TimeMark
import kotlin.time.Duration.Companion.minutes
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * The video side of a track: one AVC/MP4 rendition the Apple picture player can
 * actually decode.
 *
 * The extraction stack returns the single rendition *it* selected, which is
 * often VP9/WebM; `AVPlayer` cannot render that. So the video side is chosen
 * here from the same visitor-backed profile's player response, AVC only, and
 * only when the URL is a ready media URL. Null means the track has no usable
 * video side and the artwork stays.
 */
internal data class VideoSide(
    val url: String,
    val width: Int?,
    val height: Int?,
    val itag: Int?,
    val mimeType: String,
    val codecs: String?,
    val bitrate: Int?,
    val headers: Map<String, String>,
    val availableVideoHeights: List<Int>,
    val urlHasNParameter: Boolean,
    val clientName: String,
    val profileId: String,
    val musicVideoType: String?,
)

/** Same maintained extraction stack as Android upstream, on the shared Darwin transport. */
@OptIn(ExperimentalAtomicApi::class)
internal object UpstreamPlaybackExtractor {
    /** Upstream's deck caps a music video at 1080p (videoDeck.ts `maxHeight`). */
    private const val MAX_VIDEO_HEIGHT = 1080

    /**
     * The visitor-backed profile the audio path actually resolves through. Its
     * automatic video selection is refused ("legacy direct playback verified
     * for normal audio only"), but a direct request to it answers with both
     * AVC/MP4 and VP9/WebM renditions; only the former is decoded here.
     */
    private val VIDEO_CLIENT = YouTubeClient.VISIONOS_0_1
    private const val VIDEO_PROFILE = "VISIONOS_0_1"

    /** The extractor's own n-parameter test, which is private there. */
    private val N_PARAMETER_REGEX = Regex("(?:[?&]|%26)n(?:=|%3[dD])", RegexOption.IGNORE_CASE)
    private val CODECS_REGEX = Regex("codecs=\"([^\"]+)\"")

    private class Session(val generation: Long, val innerTube: InnerTube, val extractor: InnerTubeExtractor, val cipher: YouTubeCipherService)
    private data class Issued(val id: String, val profile: String, val generation: Long)
    private val refreshScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val issued = AtomicReference<Map<String, Issued>>(emptyMap())
    private val excluded = AtomicReference<Map<String, TimeMark>>(emptyMap())
    fun onRefused(url: String, excludeClient: Boolean = false) {
        val origin = issued.load()[url] ?: return
        if (origin.generation != Innertube.sessionGeneration) return
        // The URL was minted for a visitor googlevideo has now refused.
        if (origin.profile == CleanVisionClient.PROFILE) CleanVisionClient.forgetVisitor()
        if (excludeClient) while (true) {
            val old = excluded.load()
            val next = (if (old.size >= 64) emptyMap() else old) + ("${origin.generation}:${origin.id}:${origin.profile}" to TimeSource.Monotonic.markNow())
            if (excluded.compareAndSet(old, next)) break
        }
        refreshScope.launch {
            lock.withLock { listOfNotNull(session, uploadSession).filter { it.generation == origin.generation } }
                .forEach { runCatching { it.cipher.refreshAfterStreamRejection() } }
        }
    }
    /**
     * Starts extraction over for [videoId]: a new player config, cipher and
     * PoToken binding, with the clients that refused this track forgiven.
     *
     * For when every client refused the same track within seconds. That is far
     * more often a session that has fallen out of favour (a stale player config,
     * a token bound to an old challenge) than a track that cannot play, and the
     * clients it refused deserve one more ask once the session is new.
     */
    suspend fun rebuildSession(videoId: String) {
        lock.withLock {
            listOfNotNull(session, uploadSession).forEach { it.innerTube.close(); it.cipher.dispose() }
            session = null
            uploadSession = null
        }
        while (true) {
            val old = excluded.load()
            val next = old.filterKeys { it.split(":").getOrNull(1) != videoId }
            if (excluded.compareAndSet(old, next)) break
        }
        PlaybackTokenBridge.invalidate()
        CleanVisionClient.forgetVisitor()
    }
    private val lock = Mutex()
    private var session: Session? = null
    /** The en-US session uploads need, kept so its player config is fetched once. */
    private var uploadSession: Session? = null
    private const val UPLOADS_KEY = "known_upload_ids"
    private const val MAX_UPLOADS = 5_000
    private val uploads by lazy {
        AtomicReference(PlatformSettings.getString(UPLOADS_KEY, "").split(',').filter { it.isNotEmpty() }.toSet())
    }
    private val uploadWrites = Mutex()
    private val warming = Mutex()
    /** Tracks known to be the account's own uploads, kept so a launch knows them before Library loads. */
    suspend fun rememberUploads(ids: Collection<String>, generation: Long): Unit = uploadWrites.withLock {
        Innertube.checkSession(generation)
        while (true) {
            val old = uploads.load()
            Innertube.checkSession(generation)
            val next = (old + ids).toList().takeLast(MAX_UPLOADS).toSet()
            if (next == old) return
            if (uploads.compareAndSet(old, next)) {
                PlatformSettings.putString(UPLOADS_KEY, next.joinToString(","))
                // A sign-out may have cleared the set while preferences were being written.
                if (uploads.load() !== next) PlatformSettings.putString(UPLOADS_KEY, "")
                return
            }
        }
    }
    fun forgetUploads() {
        uploads.store(emptySet())
        PlatformSettings.putString(UPLOADS_KEY, "")
    }
    /** Fetches the player config and cipher an upload needs, so the first one played does not wait for them. */
    fun prewarmUploads() {
        val generation = Innertube.sessionGeneration
        if (Innertube.cookie == null) return
        refreshScope.launch {
            if (uploads.load().isEmpty() || !warming.tryLock()) return@launch
            try {
                Innertube.checkSession(generation)
                val target = uploadSession(generation) ?: current()
                Innertube.checkSession(generation)
                target.extractor.prewarm()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                DebugLog.d("Upload prewarm failed, playback will prepare on demand")
            } finally {
                warming.unlock()
            }
        }
    }
    private val logger = InnerTubeLogger { event ->
        // Library diagnostics may contain signed URLs. The shared redactor is
        // applied before anything reaches the system log; never print details maps.
        DebugLog.d("ITX ${event.tag}: ${event.message}")
    }
    private suspend fun current(): Session {
        val generation = Innertube.sessionGeneration
        if (Innertube.cookie != null) Innertube.ensureSessionScope()
        Innertube.checkSession(generation)
        return lock.withLock {
            session?.takeIf { it.generation == generation }?.let { return@withLock it }
            session?.let { it.innerTube.close(); it.cipher.dispose() }
            newSession(generation).also { session = it }
        }
    }

    /** Null when the account's own language already is the one uploads need. */
    private suspend fun uploadSession(generation: Long): Session? {
        val locale = uploadLanguageFallback(current().innerTube.locale) ?: return null
        return lock.withLock {
            Innertube.checkSession(generation)
            uploadSession?.takeIf { it.generation == generation }?.let { return@withLock it }
            uploadSession?.let { it.innerTube.close(); it.cipher.dispose() }
            uploadSession = null
            newSession(generation).also {
                it.innerTube.locale = locale
                uploadSession = it
            }
        }
    }

    private suspend fun newSession(generation: Long): Session {
        Innertube.checkSession(generation)
        val snapshot = Innertube.requestSession()
        val tube = InnerTube(Http.client, logger = logger)
        tube.replaceSession(snapshot.cookie, snapshot.visitor, snapshot.dataSyncId,
            snapshot.authUser ?: "0", useLoginForBrowse = snapshot.cookie != null)
        val repository = object : PlayerConfigRepository {
            override val enabled = true
            override val sourceUrl = "https://raw.githubusercontent.com/ZemerTeam/zemer-cipher/master/library/src/main/assets/player_configs.json"
            override val defaultSourceUrl = sourceUrl
            override var cachedJson = ""
            override var cachedAtMs = 0L
            override var cachedSourceUrl = ""
            override var cachedEtag = ""
        }
        val store = RemotePlayerConfigStore(Http.client, repository, logger)
        val cipher = YouTubeCipherService(Http.client, store, logger)
        cipher.setPreprocessedPlayerCache(
            read = { PreprocessedPlayerStore.read(it) },
            write = { key, value -> PreprocessedPlayerStore.write(key, value) },
        )
        val extractor = InnerTubeExtractor(
            configParser = com.metrolist.innertubex.extraction.YtConfigParserImpl(Http.client, tube, store, cipherService = cipher),
            cipherService = cipher, innerTube = tube, tokenProvider = PlaybackTokenBridge.tokenProvider(), logger = logger)
        return Session(generation, tube, extractor, cipher)
    }

    suspend fun extract(
        videoId: String,
        maxKbps: Int,
        codecPreference: YtmCodecPreference = YtmCodecPreference.AUTO,
    ): StreamResolver.ResolvedStream? {
        val generation = Innertube.sessionGeneration
        val started = TimeSource.Monotonic.markNow()
        val known = Innertube.cookie != null && videoId in uploads.load()
        return uploadFirst(
            known,
            upload = {
                extractStream(videoId, maxKbps, codecPreference, uploaded = true, isolated = uploadSession(generation))
                    ?.let { resolved(it, videoId, maxKbps, generation) }
                    ?.also { DebugLog.d("Known upload resolved in ${started.elapsedNow().inWholeMilliseconds}ms") }
            },
            ordinary = { extractOrdinary(videoId, maxKbps, codecPreference, generation, started) },
        )
    }

    private suspend fun extractOrdinary(
        videoId: String,
        maxKbps: Int,
        codecPreference: YtmCodecPreference,
        generation: Long,
        started: TimeMark,
    ): StreamResolver.ResolvedStream? {
        var clean: CleanVisionClient.Outcome? = null
        val stream = try {
            extractWithPaths(
                videoId, maxKbps, codecPreference,
                authenticated = Innertube.cookie != null,
                cleanVision = { id, limit, pref ->
                    Innertube.checkSession(generation)
                    clean = cleanFirst(id, limit, pref)
                    (clean as? CleanVisionClient.Outcome.Served)?.stream
                },
                vendor = { id, limit, pref ->
                    Innertube.checkSession(generation)
                    extractStream(id, limit, pref)?.let { resolved(it, id, limit, generation) }
                },
            ).also { Innertube.checkSession(generation) }
        } catch (failure: StreamResolveException) {
            Innertube.checkSession(generation)
            if (!shouldRetryUpload(
                    signedIn = Innertube.cookie != null,
                    decline = (clean as? CleanVisionClient.Outcome.Declined)?.reason,
                    failure = failure,
                )
            ) throw failure
            currentCoroutineContext().ensureActive()
            val upload = retryUpload(
                failure,
                watchPage = {
                    DebugLog.d("Retrying possible upload attempt=1 with the signed-in watch page")
                    extractStream(videoId, maxKbps, codecPreference, uploaded = true)
                },
                language = { error, attempt ->
                    Innertube.checkSession(generation)
                    currentCoroutineContext().ensureActive()
                    // Never mutate the locale of parallel playback or prefetch requests.
                    val isolated = uploadSession(generation) ?: throw error
                    DebugLog.d("Retrying possible upload attempt=$attempt with en-US")
                    Innertube.checkSession(generation)
                    extractStream(videoId, maxKbps, codecPreference, uploaded = true, isolated = isolated)
                },
            )
            upload?.let { resolved(it, videoId, maxKbps, generation) }?.also {
                rememberUploads(listOf(videoId), generation)
                DebugLog.d("Upload resolved by retry in ${started.elapsedNow().inWholeMilliseconds}ms")
            }
        }
        return stream
    }

    /** Signed-out playback keeps the reliable anonymous fast path; accounts try authenticated formats first. */
    internal suspend fun extractWithPaths(
        videoId: String,
        maxKbps: Int,
        codecPreference: YtmCodecPreference,
        authenticated: Boolean,
        cleanVision: suspend (String, Int, YtmCodecPreference) -> StreamResolver.ResolvedStream?,
        vendor: suspend (String, Int, YtmCodecPreference) -> StreamResolver.ResolvedStream?,
    ): StreamResolver.ResolvedStream? {
        if (!authenticated) cleanVision(videoId, maxKbps, codecPreference)?.let { return it }
        var failure: Throwable? = null
        val stream = try {
            vendor(videoId, maxKbps, codecPreference)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            failure = e
            null
        }
        if (stream != null) return stream
        if (authenticated) cleanVision(videoId, maxKbps, codecPreference)?.let { return it }
        failure?.let { throw it }
        return null
    }

    private fun resolved(stream: ExtractedStream, videoId: String, maxKbps: Int, generation: Long): StreamResolver.ResolvedStream? {
        Innertube.checkSession(generation)
        check(stream.sabrBootstrap == null) { "This audio engine requires a progressive stream" }
        if (!withinBudget(stream.bitrate, maxKbps)) {
            DebugLog.d("$videoId: upstream ${stream.profileId} exceeded the ${maxKbps}kbps budget")
            return null
        }
        remember(stream.audioUrl, Issued(videoId, stream.profileId, Innertube.sessionGeneration))
        DebugLog.d("$videoId: upstream ${stream.profileId} selected ${(stream.bitrate ?: 0) / 1000}kbps")
        return StreamResolver.ResolvedStream(stream.audioUrl, (stream.bitrate ?: 0) / 1000,
            stream.mimeType.orEmpty() + (stream.codecs?.let { "; codecs=\"$it\"" } ?: ""),
            stream.headers, stream.loudnessDb, stream.mediaMetadata?.durationSeconds?.takeIf { it > 0 },
            stream.profileId)
    }

    internal fun withinBudget(bitrateBps: Int?, maxKbps: Int): Boolean {
        if (maxKbps == Int.MAX_VALUE) return true
        return bitrateBps != null && bitrateBps > 0 &&
            bitrateBps.toLong() <= maxKbps.toLong() * 1_000L
    }

    private fun YtmCodecPreference.toVendor(): AudioCodecPreference = when (this) {
        YtmCodecPreference.AUTO -> AudioCodecPreference.AUTO
        YtmCodecPreference.OPUS -> AudioCodecPreference.OPUS
        YtmCodecPreference.AAC -> AudioCodecPreference.AAC
    }

    /**
     * [CleanVisionClient] for anonymous reliability and as the signed-in fallback,
     * unless it already failed this track at the CDN. Null hands the track to the
     * extraction stack or returns its failure.
     */
    private suspend fun cleanFirst(videoId: String, maxKbps: Int, codecPreference: YtmCodecPreference): CleanVisionClient.Outcome? {
        val generation = Innertube.sessionGeneration
        if (excludedProfiles(generation, videoId).contains(CleanVisionClient.PROFILE)) return null
        val served = CleanVisionClient.resolve(videoId, maxKbps, codecPreference)
        if (served !is CleanVisionClient.Outcome.Served) return served
        Innertube.checkSession(generation)
        remember(served.stream.url, Issued(videoId, CleanVisionClient.PROFILE, generation))
        DebugLog.d("$videoId: clean visionOS selected ${served.stream.kbps}kbps")
        return served
    }

    private fun excludedProfiles(generation: Long, videoId: String): Set<String> =
        excluded.load().filter { (key, at) ->
            key.startsWith("$generation:$videoId:") && at.elapsedNow() < 5.minutes
        }.keys.map { it.substringAfterLast(":") }.toSet()

    private fun remember(url: String, origin: Issued) {
        while (true) {
            val old = issued.load()
            val next = (if (old.size >= 64) emptyMap() else old) + (url to origin)
            if (issued.compareAndSet(old, next)) break
        }
    }

    /**
     * The track's AVC/MP4 video side, from the same direct profile the audio
     * path resolves through.
     *
     * The extraction stack's own video selection picks VP9/WebM for a music
     * video (the vendored comparator ranks AVC and VP9 alike, then takes the
     * higher bitrate), which `AVPlayer` cannot decode. This makes the video-only
     * player request itself, keeps only `video/mp4` + `avc1` renditions at most
     * 1080p tall, requires a ready (n-free, allowed-host) URL, and takes the
     * highest bitrate among them. Everything unmoved stays exactly as it was:
     * the audio path never asks for video and never sees this function.
     */
    suspend fun videoSide(videoId: String): VideoSide? {
        val session = current()
        val visitor = Innertube.ensureVisitorData()
        // A failed request must reach the video UI. A successful response
        // with no compatible moving picture can still return null below.
        val response = session.innerTube.player(VIDEO_CLIENT, videoId, requestVisitorData = visitor)
        Innertube.checkSession(session.generation)
        check(response.status.value in 200..299) { "Video lookup HTTP ${response.status.value}" }
        val root = Json.parseToJsonElement(response.bodyAsText()).jsonObject
        val status = root["playabilityStatus"]?.jsonObject?.get("status")?.jsonPrimitive?.contentOrNull
        check(status == null || status == "OK") { "Video playability $status" }
        val formats = root["streamingData"]?.jsonObject?.get("adaptiveFormats")?.jsonArray
            ?: error("Missing video formats")
        val musicVideoType = root["videoDetails"]?.jsonObject?.get("musicVideoType")?.jsonPrimitive?.contentOrNull
        val heights = mutableSetOf<Int>()
        var best: VideoSide? = null
        for (element in formats) {
            val format = element.jsonObject
            val mimeType = format["mimeType"]?.jsonPrimitive?.contentOrNull ?: continue
            if (!mimeType.startsWith("video/")) continue
            val height = format["height"]?.jsonPrimitive?.intOrNull
            if (height != null && height > 0) heights += height
            // AVC in MP4 only: AVFoundation cannot decode WebM/VP9, and AV1 is
            // hardware-only on recent chips, so neither is offered as a video side.
            // A muxed rendition carries its own audio and is not this side either.
            if (!mimeType.startsWith("video/mp4", ignoreCase = true)) continue
            if (!mimeType.contains("avc1", ignoreCase = true)) continue
            if (mimeType.contains("mp4a", ignoreCase = true)) continue
            val width = format["width"]?.jsonPrimitive?.intOrNull
            if (width == null || width <= 0 || height == null || height <= 0 || height > MAX_VIDEO_HEIGHT) continue
            val url = format["url"]?.jsonPrimitive?.contentOrNull ?: continue
            if (!isAllowedVideoUrl(url)) continue
            if (N_PARAMETER_REGEX.containsMatchIn(url)) continue
            val bitrate = format["bitrate"]?.jsonPrimitive?.intOrNull
            if (best == null || (bitrate ?: 0) > (best.bitrate ?: 0)) {
                best = VideoSide(
                    url = url,
                    width = width,
                    height = height,
                    itag = format["itag"]?.jsonPrimitive?.intOrNull,
                    mimeType = mimeType,
                    codecs = CODECS_REGEX.find(mimeType)?.groupValues?.getOrNull(1),
                    bitrate = bitrate,
                    headers = emptyMap(),
                    availableVideoHeights = emptyList(),
                    urlHasNParameter = false,
                    clientName = VIDEO_CLIENT.clientName,
                    profileId = VIDEO_PROFILE,
                    musicVideoType = musicVideoType,
                )
            }
        }
        val chosen = best?.copy(availableVideoHeights = heights.sorted())
        if (chosen == null) {
            DebugLog.d("$videoId: no AVC/MP4 video side")
        } else {
            DebugLog.d("$videoId: video side itag=${chosen.itag} ${chosen.width}x${chosen.height} ${(chosen.bitrate ?: 0) / 1000}kbps")
        }
        return chosen
    }

    /** A media URL that can be fetched as it stands: an allowed host and no `n` left to transform. */
    internal fun isReadyMediaUrl(value: String): Boolean =
        isAllowedVideoUrl(value) && !N_PARAMETER_REGEX.containsMatchIn(value)

    /** The extractor's own media-host rule: https, port 443, `/videoplayback` on a Google host. */
    private fun isAllowedVideoUrl(value: String): Boolean =
        runCatching {
            val url = io.ktor.http.Url(value)
            url.protocol == io.ktor.http.URLProtocol.HTTPS &&
                url.port == 443 &&
                (url.host == "googlevideo.com" || url.host.endsWith(".googlevideo.com")) &&
                url.encodedPath == "/videoplayback"
        }.getOrDefault(false)

    private suspend fun extractStream(
        videoId: String,
        maxKbps: Int,
        codecPreference: YtmCodecPreference,
        uploaded: Boolean? = null, isolated: Session? = null,
    ): ExtractedStream? {
        val session = isolated ?: current()
        val authenticated = session.innerTube.hasSapCookieAuth()
        val stream = session.extractor.extract(
            videoId = videoId,
            hints = ContentHints(
                wantVideo = false, isUploaded = uploaded,
                maxAudioKbps = maxKbps,
                audioCodecPreference = codecPreference.toVendor(),
            ).withStreamCapabilities(allowHls = false, allowSabr = false, allowBoundedRange = true),
            excludedClients = excludedProfiles(session.generation, videoId) - CleanVisionClient.PROFILE,
            audioQuality = when {
                authenticated -> AudioQuality.HIGH
                maxKbps <= 64 -> AudioQuality.LOW
                else -> AudioQuality.AUTO
            },
            clientPlaybackNonce = generateClientPlaybackNonce()) ?: return null
        Innertube.checkSession(session.generation)
        return stream
    }
}

// A guest login prompt alone is ambiguous. Retry only the observed Music
// error. The watch page may already have been used by the first attempt.
internal fun shouldRetryUpload(signedIn: Boolean, decline: String?, failure: StreamResolveException): Boolean {
    if (!signedIn || decline != "playability:LOGIN_REQUIRED") return false
    if (failure.reason != StreamResolveException.Reason.UNAVAILABLE &&
        failure.reason != StreamResolveException.Reason.NO_PLAYABLE_STREAM
    ) return false
    val diagnostics = failure.diagnostics ?: return false
    return diagnostics.attempts.any {
        it.clientName in uploadErrorClients && it.outcome == "playability:ERROR"
    }
}

// Only an unavailable recording qualifies for the language fallback.
// An authenticated first pass already did the work of the watch-page retry.
internal inline fun <T> retryUpload(
    failure: StreamResolveException,
    watchPage: () -> T,
    language: (StreamResolveException, Int) -> T,
): T {
    val alreadyTried = failure.diagnostics?.usedAuthenticatedWatchPage == true
    val error = if (alreadyTried) failure else try {
        return watchPage()
    } catch (e: StreamResolveException) {
        e
    }
    if (error.reason != StreamResolveException.Reason.UNAVAILABLE) throw error
    return language(error, if (alreadyTried) 1 else 2)
}

// A known upload skips the pass that refuses it. A miss still gets that pass;
// a network failure would only fail there again.
internal inline fun <T : Any> uploadFirst(known: Boolean, upload: () -> T?, ordinary: () -> T?): T? {
    if (known) try {
        upload()?.let { return it }
    } catch (e: StreamResolveException) {
        if (e.reason == StreamResolveException.Reason.NETWORK) throw e
    }
    return ordinary()
}

private val uploadErrorClients = setOf("WEB_REMIX", "WEB_CREATOR", "VISIONOS")

internal fun uploadLanguageFallback(locale: YouTubeLocale): YouTubeLocale? =
    if (locale.hl.equals("en-US", ignoreCase = true)) null else locale.copy(hl = "en-US")
