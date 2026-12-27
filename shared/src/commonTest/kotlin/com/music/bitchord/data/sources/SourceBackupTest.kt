package com.music.bitchord.data.sources

import kotlin.test.Test
import kotlin.test.assertFailsWith

class SourceBackupTest {
    @Test fun validateBeforeReplacingSources() {
        val builtins = listOf(SourceConfig(kind = SourceKind.JIOSAAVN), SourceConfig(kind = SourceKind.YOUTUBE))
        val addon = SourceConfig(kind = SourceKind.ADDON, baseUrl = "https://example.org", enabled = false)
        SourceRegistry.validateBackup(builtins + addon)
        assertFailsWith<IllegalArgumentException> { SourceRegistry.validateBackup(builtins + addon + addon) }
        assertFailsWith<IllegalArgumentException> { SourceRegistry.validateBackup(builtins + addon.copy(baseUrl = "file:///tmp")) }
        assertFailsWith<IllegalArgumentException> { SourceRegistry.validateBackup(builtins + addon.copy(refreshEnabled = true)) }
        assertFailsWith<IllegalArgumentException> { SourceRegistry.validateBackup(listOf(addon)) }
    }
}
