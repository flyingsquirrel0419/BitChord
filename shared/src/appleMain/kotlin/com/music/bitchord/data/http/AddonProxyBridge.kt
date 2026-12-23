package com.music.bitchord.data.http

import kotlin.concurrent.Volatile

/** Network.framework proxy configuration is supplied by the Apple host. */
object AddonProxyBridge {
    interface Impl {
        fun configure(key: String, session: Any): Boolean
    }

    @Volatile private var impl: Impl? = null
    fun setImpl(value: Impl) { impl = value }
    internal fun configure(key: String, session: Any) = impl?.configure(key, session) == true
}
