package com.music.bitchord.data.sources.addon

/**
 * Proof, for the addons that ask for it, that a request comes from a BitChord
 * build and not a script or a browser.
 *
 * Upstream (Android) carries this in [upstream AddonAuth.kt]: a key minted in
 * the phone's secure hardware with Google-rooted attestation, and a verification
 * service that checks the chain once and answers with a short-lived token.
 * This platform has no Android Keystore and no attestation chain to offer, and
 * the verification service has a second door for exactly that — the same
 * `/v1/attest-desktop` check-in upstream's Electron app uses. A fresh P-256 key
 * signs the service's challenge; the token that comes back is marked
 * `sl: "desktop"` and is bound to that key. The key never leaves the device
 * (the Keychain, via the Swift bridge), and every addon request carries the
 * token plus a signature the key made over a message naming the addon's host,
 * so a token copied off one device is useless anywhere else.
 *
 * Opt-in per addon. Nothing is sent unless the manifest declares `bitchordAuth`
 * or an addon answers `401` with `WWW-Authenticate: BitChord`; other addons
 * never see the headers.
 *
 * Wire format: "Addon auth" in the BitChord addon docs, protocol version 1.
 */
object AddonAuth {

    const val TOKEN_HEADER = "X-BitChord-Token"
    const val PROOF_HEADER = "X-BitChord-Proof"

    /** What the token is signed over on the check-in, and what a proof signs per request. */
    internal const val DESKTOP_CONTEXT = "bitchord-desktop-attest/v1"
    internal const val PROOF_CONTEXT = "bitchord-addon-proof/v1"

    /** The verification service. Not configurable at runtime: addons trust one issuer. */
    internal const val AUTH_BASE = "https://bitchord-auth.kushagrasingh.in"

    /** Refreshed this long before expiry, so no request carries a token about to lapse. */
    internal const val REFRESH_BEFORE_MS = 5 * 60_000L

    /**
     * A proof is reused this long per host. Signing costs a few milliseconds and
     * a search fans out several requests at once, so one signature covers the
     * burst. Addons accept a proof for 120 s.
     */
    internal const val PROOF_REUSE_MS = 30_000L

    /** After the service or the device says no. Retrying sooner would get the same answer. */
    internal const val REFUSED_BACKOFF_MS = 15 * 60_000L

    /** After a network failure or a busy service. */
    internal const val TRANSIENT_BACKOFF_MS = 30_000L

    /** The verification service's own reported version, checked against the app's. */
    internal const val APP_VERSION = "1.0.12"

    /**
     * Why this device can't get a token right now, while a refusal's backoff runs,
     * or null when it may ask again. Read by the sources screen so an addon that
     * asks for auth is reported as unavailable rather than retried per track.
     */
    fun standingRefusal(): String? = AddonAuthSession.standingRefusal()

    /**
     * The two headers for one request to [host].
     *
     * [rejectedToken] is the token an addon just answered `expired` or
     * `invalid_token` to. A new one is fetched only if the held session still
     * carries it, so a burst of rejected requests triggers one refresh between
     * them, not one each.
     *
     * Throws [AddonException] with a reason the sources screen can show when this
     * device cannot get a token at all.
     */
    suspend fun headersFor(host: String, rejectedToken: String? = null): Map<String, String> =
        AddonAuthSession.headersFor(normalizeHost(host), rejectedToken)

    /** What to tell the listener when an addon refused credentials that were sent. */
    fun rejectionMessage(code: String?): String = when (code) {
        "stale_proof" -> "This device's clock may be wrong — check the date and time settings"
        "unavailable" -> "This addon couldn't check BitChord's verification right now"
        else -> "This addon didn't accept BitChord's verification" + (code?.let { " ($it)" } ?: "")
    }

    /**
     * Whether the session holds a token it can still prove with. For the sources
     * screen: an addon declaring `bitchordAuth` can be health-checked without
     * waiting for a track to fail.
     */
    suspend fun hasCredentials(): Boolean = AddonAuthSession.hasCredentials()

    /**
     * Drops the held token so the next request checks in again. Nothing on the
     * addon side needs this today — tokens expire on their own — but a listener
     * recovering from a refusal should not wait the backoff out with a reset.
     */
    fun reset() = AddonAuthSession.reset()

    /** Lowercase, no port, no brackets, no trailing dot: what the addon-side verifiers compare. */
    internal fun normalizeHost(host: String): String =
        host.trim().lowercase().replace(PORT, "$1").removePrefix("[").removeSuffix("]").trimEnd('.')

    /** A trailing port, on a name or a bracketed address; a bare IPv6 address has none to strip. */
    private val PORT = Regex("^(\\[[^\\]]*]|[^:]*):\\d+$")

    /** The exact bytes a proof signature covers. Protocol-fixed; addons verify in other languages. */
    internal fun proofMessage(host: String, timestampMs: Long, tokenHash: String) =
        "$PROOF_CONTEXT\n$host\n$timestampMs\n$tokenHash"

    /** The exact bytes the check-in signature covers. */
    internal fun attestMessage(challenge: String) = "$DESKTOP_CONTEXT\n$challenge"

    /** The check-in request body the service accepts. */
    internal fun attestBody(challenge: String, publicKeyJwk: String, signature: String): String {
        val head = """{"challenge":${jsonString(challenge)},"publicKey":$publicKeyJwk,"""
        val tail = """"signature":${jsonString(signature)},"platform":"ios","version":${jsonString(APP_VERSION)}}"""
        return head + tail
    }

    internal fun jsonString(value: String): String = buildString(value.length + 2) {
        append('"')
        value.forEach { c ->
            when (c) {
                '"' -> append("\\\"")
                '\\' -> append("\\\\")
                '\n' -> append("\\n")
                '\r' -> append("\\r")
                '\t' -> append("\\t")
                else ->
                    if (c.code < 0x20) append("\\u").append(c.code.toString(16).padStart(4, '0'))
                    else append(c)
            }
        }
        append('"')
    }

    /**
     * An ECDSA P-256 signature from DER (`SEQUENCE { INTEGER r, INTEGER s }`,
     * which is what CommonCrypto produces) to the fixed 64-byte `r || s` that
     * JOSE, WebCrypto and the addon-side verifiers expect.
     */
    internal fun derToRaw(der: ByteArray): ByteArray {
        var i = 0
        fun byte(): Int = der[i++].toInt() and 0xff
        fun length(): Int {
            val first = byte()
            if (first < 0x80) return first
            var n = 0
            repeat(first and 0x7f) { n = (n shl 8) or byte() }
            return n
        }
        fun integer(): ByteArray {
            check(byte() == 0x02) { "expected INTEGER" }
            val len = length()
            val value = der.copyOfRange(i, i + len)
            i += len
            val trimmed = value.dropWhile { it == 0.toByte() }.toByteArray()
            check(trimmed.size <= 32) { "integer too large for P-256" }
            return ByteArray(32 - trimmed.size) + trimmed
        }
        check(byte() == 0x30) { "expected SEQUENCE" }
        length()
        return integer() + integer()
    }

    internal fun b64url(bytes: ByteArray): String = buildString {
        val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
        var bits = 0
        var value = 0
        for (byte in bytes) {
            value = (value shl 8) or (byte.toInt() and 0xff)
            bits += 8
            while (bits >= 6) {
                bits -= 6
                append(alphabet[(value ushr bits) and 0x3f])
            }
        }
        if (bits > 0) append(alphabet[(value shl (6 - bits)) and 0x3f])
    }
}
