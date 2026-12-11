package com.music.bitchord.data.sources.addon

import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.concurrent.Volatile

/**
 * Apple actual of the P-256 key seam. CommonCrypto's ECDSA is reached through a
 * Swift implementation rather than cinterop: key generation on the Keychain,
 * JWK encoding, and raw 64-byte signatures are each a few lines of Security
 * framework, and the Swift side already holds the reviewed Keychain accessor
 * ([AppleApp Keychain.swift]) this should share rather than duplicate.
 *
 * Until Swift installs an implementation — before the app's first task — every
 * call throws, which surfaces as "couldn't use this device's secure key store"
 * rather than a crash.
 */
internal actual object AddonAuthKeys {

    actual suspend fun attestKeys(): AddonAuthSession.Keys = keys()

    actual suspend fun requestKeys(): AddonAuthSession.Keys = keys()

    actual fun deleteKey() {
        runCatching { impl().deleteKey() }
    }

    private suspend fun keys(): AddonAuthSession.Keys {
        val bridge = impl()
        awaitUnit { bridge.ensureKey(it) }
        return KeysImpl(bridge)
    }

    private fun impl(): AddonAuthKeysBridge.Impl =
        implValue ?: throw IllegalStateException("The addon key store is not wired up yet")

    @Volatile
    private var implValue: AddonAuthKeysBridge.Impl? = null

    internal fun install(value: AddonAuthKeysBridge.Impl?) {
        implValue = value
    }

    private class KeysImpl(private val bridge: AddonAuthKeysBridge.Impl) : AddonAuthSession.Keys {
        override suspend fun publicKeyJwk(): String = awaitText { bridge.publicKeyJwk(it) }

        override suspend fun sign(message: ByteArray): ByteArray {
            val raw = awaitData { bridge.sign(message, it) }
            check(raw.size == 64) { "expected a 64-byte P-256 signature, got ${raw.size}" }
            return raw
        }
    }

    private suspend fun awaitUnit(call: (AddonAuthKeysBridge.Completion) -> Unit) {
        suspendCancellableCoroutine { cont ->
            call(AddonAuthKeysBridge.Completion { error ->
                if (error != null) cont.resumeWithException(IllegalStateException(error))
                else cont.resume(Unit)
            })
        }
    }

    private suspend fun awaitText(call: (AddonAuthKeysBridge.TextCompletion) -> Unit): String =
        suspendCancellableCoroutine { cont ->
            call(AddonAuthKeysBridge.TextCompletion { value, error ->
                if (error != null) cont.resumeWithException(IllegalStateException(error))
                else if (value != null) cont.resume(value)
                else cont.resumeWithException(IllegalStateException("no answer"))
            })
        }

    private suspend fun awaitData(call: (AddonAuthKeysBridge.DataCompletion) -> Unit): ByteArray =
        suspendCancellableCoroutine { cont ->
            call(AddonAuthKeysBridge.DataCompletion { value, error ->
                if (error != null) cont.resumeWithException(IllegalStateException(error))
                else cont.resume(value ?: ByteArray(0))
            })
        }
}

/**
 * Swift-facing registration surface (stable ObjC names for the app to call),
 * shaped like [com.music.bitchord.data.innertube.CipherUnlockBridge]: the app
 * installs an [Impl] at launch and every call completes through a callback.
 */
object AddonAuthKeysBridge {

    fun interface Completion {
        fun onResult(error: String?)
    }

    fun interface TextCompletion {
        fun onResult(value: String?, error: String?)
    }

    fun interface DataCompletion {
        fun onResult(value: ByteArray?, error: String?)
    }

    interface Impl {
        /** Generates the key on first use, restoring the stored one after that. */
        fun ensureKey(completion: Completion)

        /** The token-bound key's public half as a JSON JWK (`{kty,crv,x,y}`). */
        fun publicKeyJwk(completion: TextCompletion)

        /** A raw 64-byte `r || s` P-256 signature over [message]. */
        fun sign(message: ByteArray, completion: DataCompletion)

        fun deleteKey()
    }

    @Volatile
    private var impl: Impl? = null

    fun setImpl(value: Impl?) {
        AddonAuthKeys.install(value)
        impl = value
    }
}
