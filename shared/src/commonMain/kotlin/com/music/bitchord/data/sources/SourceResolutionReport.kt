package com.music.bitchord.data.sources

import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext

/** Request-local, URL-free reasons shared by concurrent providers. */
internal class SourceResolutionReport : AbstractCoroutineContextElement(Key) {
    companion object Key : CoroutineContext.Key<SourceResolutionReport> {
        suspend fun record(reason: String) { currentCoroutineContext()[Key]?.reasons?.update { it + reason } }
        suspend fun recordTiming(stage: String, millis: Long) {
            currentCoroutineContext()[Key]?.timings?.update { it + "$stage=${millis}ms" }
        }
    }
    private val reasons = MutableStateFlow<Set<String>>(emptySet())
    private val timings = MutableStateFlow<List<String>>(emptyList())
    fun diagnostic(): String? {
        val reason = summary().orEmpty()
        val measured = timings.value
        return if (measured.isEmpty()) reason.ifEmpty { null }
        else reason + "\n@timing " + measured.joinToString(" ")
    }
    fun summary(): String? = when {
        "provider_lossy" in reasons.value -> "The provider supplied compressed audio instead of Lossless."
        "verification_timeout" in reasons.value -> "A preferred source's decoder verification timed out."
        "verification_failed" in reasons.value -> "A preferred source could not be verified by the audio decoder."
        "source_error" in reasons.value -> "A preferred source failed while searching or opening its stream. Check the source's connection and authorization."
        "output_incompatible" in reasons.value -> "A preferred addon requires a lossless-capable output; the current audio route does not qualify."
        "timeout" in reasons.value -> "Preferred sources did not answer within the lookup window."
        "no_match" in reasons.value -> "No matching recording was found on the preferred sources."
        else -> null
    }
}
