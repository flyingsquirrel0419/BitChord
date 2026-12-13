package com.music.bitchord.data.sources

import com.music.bitchord.data.model.Song
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.time.TimeSource

/** The Addons tab browses enabled catalogues independently of playback quality. */
internal fun List<MusicSource>.addonCatalogues(): List<MusicSource> =
    filter { it.kind == SourceKind.ADDON || it.kind == SourceKind.JIOSAAVN }

internal data class CatalogueAnswer(
    val kind: SourceKind,
    val rows: List<Song>,
    val status: String,
    val elapsedMs: Long,
)

internal suspend fun searchCatalogue(source: MusicSource, query: String): CatalogueAnswer {
    val start = TimeSource.Monotonic.markNow()
    val report = SourceResolutionReport()
    fun answer(status: String, rows: List<Song> = emptyList()) =
        CatalogueAnswer(source.kind, rows, status, start.elapsedNow().inWholeMilliseconds)
    return try {
        val rows = withTimeoutOrNull(12_000L) {
            kotlinx.coroutines.withContext(report) { source.search(query, limit = 20) }
        }
        when {
            rows == null -> answer("timeout")
            rows.isNotEmpty() -> answer("ok", rows)
            report.summary() != null -> answer("failed")
            else -> answer("empty")
        }
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        answer("failed")
    }
}

internal suspend fun searchCatalogues(sources: List<MusicSource>, query: String): List<CatalogueAnswer> =
    coroutineScope { sources.map { async { searchCatalogue(it, query) } }.map { it.await() } }

internal fun List<CatalogueAnswer>.searchSummary(): String =
    "sources=$size " + joinToString(" ") {
        "${it.kind.name}=${it.status} rows=${it.rows.size} ms=${it.elapsedMs}"
    }
