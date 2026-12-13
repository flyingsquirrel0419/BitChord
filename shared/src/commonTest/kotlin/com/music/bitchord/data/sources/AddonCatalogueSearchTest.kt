package com.music.bitchord.data.sources

import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runTest
import kotlin.test.*

class AddonCatalogueSearchTest {
    private fun saavn(response: suspend () -> String) =
        JioSaavnSource(SourceConfig(kind = SourceKind.JIOSAAVN)) { _, _ -> response() }

    @Test fun saavnAloneIsSearchableAndKeepsItsSourceKey() = runTest {
        val provider = saavn { """{"results":[{"id":"track1","title":"Private title","more_info":{"duration":"190"}}]}""" }
        val active = listOf(provider).addonCatalogues()
        assertEquals(1, active.size)
        val answers = searchCatalogues(active, "private query")
        val row = answers.single().rows.single()
        assertEquals(provider.configId to "track1", SourceRegistry.parseTrackKey(row.videoId))
        assertEquals("ok", answers.single().status)
        val log = answers.searchSummary()
        assertTrue(log.contains("JIOSAAVN=ok rows=1"))
        assertFalse(log.contains("private", ignoreCase = true))
        assertFalse(log.contains("track1"))
    }

    @Test fun youtubeIsExcludedAndOneTimeoutDoesNotHideAnotherAnswer() = runTest {
        val provider = saavn { """{"results":[{"id":"song","title":"Song","more_info":{}}]}""" }
        val youtube = object : MusicSource by provider { override val kind = SourceKind.YOUTUBE }
        val slow = object : MusicSource by saavn({ delay(15_000); "[]" }) { override val kind = SourceKind.ADDON }
        assertTrue(listOf(youtube).addonCatalogues().isEmpty())
        val answers = searchCatalogues(listOf(slow, provider, youtube).addonCatalogues(), "query")
        assertEquals(listOf("timeout", "ok"), answers.map { it.status })
        assertEquals("Song", answers.last().rows.single().title)
    }

    @Test fun distinguishesEmptyResultsFromInvalidOrFailedRequests() = runTest {
        val answers = searchCatalogues(listOf(
            saavn { """{"results":[]}""" },
            saavn { """{"error":"private"}""" },
            saavn { error("private") },
        ), "query")
        assertEquals(listOf("empty", "failed", "failed"), answers.map { it.status })
        assertFalse(answers.searchSummary().contains("private"))
    }
}
