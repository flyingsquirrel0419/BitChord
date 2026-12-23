package com.music.bitchord.data.http

import io.ktor.client.HttpClient
import kotlinx.coroutines.withContext
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.coroutineContext

// Bind the route inside the shared-call worker. Two addons can share a host or CDN.
private class AddonRoute(proxyKey: String) : AbstractCoroutineContextElement(Key) {
    companion object Key : CoroutineContext.Key<AddonRoute>
    val session = lazy { Http.proxyClient(proxyKey) }
}

internal suspend fun routedClient(): HttpClient = coroutineContext[AddonRoute]?.session?.value ?: Http.client

internal suspend fun <T> withAddonRoute(key: String, block: suspend () -> T): T {
    if (key.isEmpty()) return block()
    val route = AddonRoute(key)
    try {
        return withContext(route) { block() }
    } finally {
        if (route.session.isInitialized()) route.session.value.close()
    }
}
