package com.music.bitchord.data.sources.addon

import com.music.bitchord.data.crypto.Sha256
import com.music.bitchord.data.http.Http
import com.music.bitchord.data.settings.PlatformSettings
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlin.concurrent.Volatile
import kotlin.time.Clock

/**
 * The token half of [AddonAuth] — one session at a time, shared by every addon
 * that asks. The check-in and the per-request signing run through
 * [AddonAuthKeys], which is where the platform supplies its P-256 key.
 */
internal object AddonAuthSession {

    @Serializable private data class ChallengeResponse(val challenge: String, val serverTime: Long = 0)
    @Serializable private data class AttestResponse(val token: String, val expiresAt: Long)

    @Serializable private data class ServiceError(val error: String = "", val message: String = "")

    /** What a proof-signing key does, in the shape the check-in needs. */
    interface Keys {
        /** The token-bound key's public half as the JWK the check-in body carries. */
        suspend fun publicKeyJwk(): String

        /** A raw 64-byte `r || s` P-256 signature over [message]. */
        suspend fun sign(message: ByteArray): ByteArray
    }

    private class Session(val token: String, val expiresAtMs: Long) {
        val tokenHash: String = b64url(Sha256.digest(token.encodeToByteArray()))
    }

    private class Refusal(val message: String, val untilMs: Long, val transient: Boolean) {
        fun raise(): Nothing = throw if (transient) AddonUnavailable(message) else AddonException(message)
    }

    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false }
    private val mutex = Mutex()
    private val proofMutex = Mutex()
    private val proofs = HashMap<String, Pair<Long, String>>()
    private var restoreAttempted = false // protected by mutex

    @Volatile private var session: Session? = null
    @Volatile private var refusal: Refusal? = null
    @Volatile private var clockOffsetMs = 0L

    private const val STORE_TOKEN = "addon_auth_token"
    private const val STORE_EXPIRES = "addon_auth_expires"
    private const val STORE_OFFSET = "addon_auth_offset"

    fun standingRefusal(): String? =
        refusal?.takeIf { it.untilMs > nowMs() }?.message

    suspend fun headersFor(normalizedHost: String, rejectedToken: String?): Map<String, String> {
        repeat(2) {
            val current = sessionFor(rejectedToken)
            try {
                return mapOf(
                    AddonAuth.TOKEN_HEADER to current.token,
                    AddonAuth.PROOF_HEADER to proof(current, normalizedHost),
                )
            } catch (e: KeyGone) {
                // A device restored from backup can name a key it no longer holds.
                drop(current)
            }
        }
        throw AddonException("BitChord couldn't use this device's secure key store")
    }

    suspend fun hasCredentials(): Boolean = runCatching { sessionFor(rejectedToken = null) }.isSuccess

    fun reset() {
        session?.let(::drop) ?: PlatformSettings.putSecret(STORE_TOKEN, null)
        refusal = null
    }

    private fun usable(s: Session?, rejectedToken: String?): Session? =
        s?.takeIf { it.token != rejectedToken && it.expiresAtMs - AddonAuth.REFRESH_BEFORE_MS > nowMs() }

    private fun nowMs(): Long = Clock.System.now().toEpochMilliseconds() + clockOffsetMs

    private suspend fun sessionFor(rejectedToken: String?): Session {
        usable(session, rejectedToken)?.let { return it }
        return mutex.withLock {
            usable(session, rejectedToken)?.let { return@withLock it }
            if (!restoreAttempted) {
                restoreAttempted = true
                session = restore()
                usable(session, rejectedToken)?.let { return@withLock it }
            }
            refusal?.takeIf { it.untilMs > nowMs() }?.raise()
            val fresh = try {
                attest()
            } catch (e: CancellationException) {
                throw e
            } catch (e: AttestRefused) {
                Refusal(e.message ?: "Verification refused", nowMs() + e.backoffMs, transient = false)
                    .also { refusal = it }.raise()
            } catch (e: Exception) {
                Refusal("Couldn't reach BitChord's addon verification service", nowMs() + AddonAuth.TRANSIENT_BACKOFF_MS, transient = true)
                    .also { refusal = it }.raise()
            }
            refusal = null
            session = fresh
            persist(fresh)
            fresh
        }
    }

    private fun drop(s: Session) {
        if (session === s) {
            session = null
            PlatformSettings.putSecret(STORE_TOKEN, null)
            AddonAuthKeys.deleteKey()
        }
    }

    private fun persist(s: Session) {
        PlatformSettings.putSecret(STORE_TOKEN, s.token)
        PlatformSettings.putString(STORE_EXPIRES, s.expiresAtMs.toString())
        PlatformSettings.putString(STORE_OFFSET, clockOffsetMs.toString())
    }

    private fun restore(): Session? {
        val token = PlatformSettings.getSecret(STORE_TOKEN) ?: return null
        val expires = PlatformSettings.getString(STORE_EXPIRES, "").toLongOrNull() ?: return null
        clockOffsetMs = PlatformSettings.getString(STORE_OFFSET, "0").toLongOrNull() ?: 0L
        return if (expires - AddonAuth.REFRESH_BEFORE_MS > nowMs()) Session(token, expires) else null
    }

    private class AttestRefused(message: String, val backoffMs: Long = AddonAuth.REFUSED_BACKOFF_MS) : Exception(message)
    private class KeyGone : Exception()

    private suspend fun attest(): Session {
        val started = Clock.System.now().toEpochMilliseconds()
        val challenge = json.decodeFromString<ChallengeResponse>(call(AddonAuth.AUTH_BASE + "/v1/challenge"))
        // NTP-style midpoint: proofs are timed against the addon's clock, and
        // phones and Macs drift too.
        clockOffsetMs = (challenge.serverTime - (started + Clock.System.now().toEpochMilliseconds()) / 2)
            .coerceIn(-86_400_000L, 86_400_000L)

        val keys = try {
            AddonAuthKeys.attestKeys()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw KeyGone()
        }
        val signature = try {
            keys.sign(AddonAuth.attestMessage(challenge.challenge).encodeToByteArray())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw KeyGone()
        }
        val body = AddonAuth.attestBody(challenge.challenge, keys.publicKeyJwk(), AddonAuth.b64url(signature))
        val answer = json.decodeFromString<AttestResponse>(
            call(AddonAuth.AUTH_BASE + "/v1/attest-desktop", body),
        )
        return Session(answer.token, answer.expiresAt)
    }

    /** One call to the verification service. Its refusals are [AttestRefused]; anything else is transient. */
    private suspend fun call(url: String, body: String? = null): String {
        val response = try {
            if (body == null) {
                Http.getRaw(url, headers = mapOf("Accept" to "application/json"), timeoutMillis = 20_000)
            } else {
                // requestRaw rather than postJson: a service refusal (400/403)
                // is an answer to read, and postJson throws on a non-2xx.
                Http.requestRaw(
                    url,
                    method = "POST",
                    body = body,
                    headers = mapOf("Accept" to "application/json", "Content-Type" to "application/json"),
                    timeoutMillis = 20_000,
                )
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw Exception("verification service unreachable")
        }
        val text = response.body.orEmpty()
        if (response.status in 200..299) return text
        if (response.status == 429 || response.status >= 500) throw Exception("verification service HTTP ${response.status}")
        val error = runCatching { json.decodeFromString<ServiceError>(text) }.getOrNull()
        // Fixable by updating rather than waiting: check again soon after.
        val backoff = if (error?.error == "outdated_app") AddonAuth.TRANSIENT_BACKOFF_MS else AddonAuth.REFUSED_BACKOFF_MS
        throw AttestRefused(
            "BitChord couldn't verify this device: " + (error?.message?.ifBlank { null } ?: "HTTP ${response.status}"),
            backoff,
        )
    }

    private suspend fun proof(s: Session, host: String): String = proofMutex.withLock {
        val cacheKey = "$host|${s.tokenHash}"
        val now = nowMs()
        proofs[cacheKey]?.let { (madeAt, header) -> if (now >= madeAt && now - madeAt < AddonAuth.PROOF_REUSE_MS) return@withLock header }

        val keys = try {
            AddonAuthKeys.requestKeys()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw KeyGone()
        }
        val timestamp = now
        val message = AddonAuth.proofMessage(host, timestamp, s.tokenHash)
        val raw = try {
            keys.sign(message.encodeToByteArray())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw KeyGone()
        }
        check(raw.size == 64) { "expected a 64-byte P-256 signature" }
        val header = "v1.$timestamp.${AddonAuth.b64url(raw)}"
        if (proofs.size > 64) proofs.clear()
        proofs[cacheKey] = now to header
        header
    }

    internal fun b64url(bytes: ByteArray): String = AddonAuth.b64url(bytes)
}

/**
 * The platform's P-256 key for addon proofs. One key per install, generated on
 * first use and kept in the Keychain; the token the verification service issues
 * is bound to its public half.
 */
internal expect object AddonAuthKeys {
    /** A key for the check-in: fresh if none is stored, else the stored one. */
    suspend fun attestKeys(): AddonAuthSession.Keys

    /** The stored key for request proofs. */
    suspend fun requestKeys(): AddonAuthSession.Keys

    /** Deletes the stored key. */
    fun deleteKey()
}
