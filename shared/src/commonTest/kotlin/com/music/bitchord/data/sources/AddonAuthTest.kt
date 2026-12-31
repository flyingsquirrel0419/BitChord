package com.music.bitchord.data.sources

import com.music.bitchord.data.sources.addon.AddonAuth
import com.music.bitchord.data.sources.addon.AddonException
import com.music.bitchord.data.sources.addon.AddonManifest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * The wire-level pieces of addon auth that run without a device: the exact
 * proof message, the DER-to-raw signature conversion, host normalization, and
 * the manifest flag that turns authentication on before any request is sent.
 * What is *not* tested here is the check-in itself, which needs the platform
 * key store.
 */
class AddonAuthTest {

    @Test
    fun `the signed message matches the protocol exactly`() {
        assertEquals(
            "bitchord-addon-proof/v1\naddon.example.com\n1762300000000\nabc",
            AddonAuth.proofMessage("addon.example.com", 1762300000000, "abc"),
        )
        assertEquals(
            "bitchord-desktop-attest/v1\nthe-challenge",
            AddonAuth.attestMessage("the-challenge"),
        )
    }

    @Test
    fun `hosts are normalized the way the addon-side verifiers compare them`() {
        assertEquals("addon.example.com", AddonAuth.normalizeHost(" Addon.Example.COM. "))
        assertEquals("addon.example.com", AddonAuth.normalizeHost("addon.example.com:443"))
        assertEquals("addon.example.com", AddonAuth.normalizeHost("[addon.example.com]"))
        assertEquals("::1", AddonAuth.normalizeHost("[::1]:8443"))
        assertEquals("fe80::1", AddonAuth.normalizeHost("fe80::1"))
        assertEquals("addon.example.com", AddonAuth.normalizeHost("ADDON.example.com..."))
    }

    @Test
    fun `DER signatures become the 64-byte r-s form the verifiers expect`() {
        // A hand-built DER for r = 1, s = 2 — every field a parser can get wrong
        // is at its most explicit at these values.
        val der = byteArrayOf(
            0x30, 0x06, // SEQUENCE, 6 bytes
            0x02, 0x01, 0x01, // INTEGER 1
            0x02, 0x01, 0x02, // INTEGER 2
        )
        val raw = AddonAuth.derToRaw(der)
        assertEquals(64, raw.size)
        assertEquals(1, raw[31].toInt() and 0xff) // r right-aligned in the first half
        assertEquals(0, raw[0].toInt() and 0xff)
        assertEquals(2, raw[63].toInt() and 0xff) // s right-aligned in the second
        assertEquals(0, raw[32].toInt() and 0xff)
    }

    @Test
    fun `DER with leading zeros is left-padded not truncated`() {
        // r = 0x7f (two DER bytes, one a pad), s = 0x0100…00 (33 DER bytes,
        // the first 0x00 being ASN.1's sign byte, not data).
        val s = ByteArray(32); s[0] = 1
        val der = byteArrayOf(0x30, 0x44.toByte()) +
            byteArrayOf(0x02, 0x02, 0x00, 0x7f) +
            byteArrayOf(0x02, 0x21.toByte(), 0x00) + s
        val raw = AddonAuth.derToRaw(der)
        assertEquals(64, raw.size)
        assertEquals(0x7f, raw[31].toInt() and 0xff)
        assertEquals(0, raw[0].toInt() and 0xff)
        assertEquals(1, raw[32].toInt() and 0xff)
        assertEquals(0, raw[63].toInt() and 0xff)
    }

    @Test
    fun `base64url is standard and unpadded`() {
        assertEquals("", AddonAuth.b64url(ByteArray(0)))
        assertEquals("AA", AddonAuth.b64url(byteArrayOf(0)))
        assertEquals("AAA", AddonAuth.b64url(byteArrayOf(0, 0)))
        assertEquals("AAAA", AddonAuth.b64url(byteArrayOf(0, 0, 0)))
        assertEquals("Zm9vYmFy", AddonAuth.b64url("foobar".encodeToByteArray()))
        assertEquals("-_8", AddonAuth.b64url(byteArrayOf(0xfb.toByte(), 0xff.toByte())))
    }

    @Test
    fun `the attest body carries the fields the service checks`() {
        val body = AddonAuth.attestBody(
            challenge = "the-challenge",
            publicKeyJwk = """{"kty":"EC","crv":"P-256","x":"AA","y":"BB"}""",
            signature = "the-signature",
        )
        val document = Json.parseToJsonElement(body).jsonObject
        assertEquals("the-challenge", (document["challenge"] as JsonPrimitive).content)
        assertEquals("the-signature", (document["signature"] as JsonPrimitive).content)
        assertEquals("ios", (document["platform"] as JsonPrimitive).content)
        assertEquals(AddonAuth.APP_VERSION, (document["version"] as JsonPrimitive).content)
        assertEquals("EC", (document["publicKey"] as JsonObject)["kty"].let { (it as JsonPrimitive).content })
        assertTrue(body.contains(""""publicKey":{"kty":"EC","crv":"P-256","x":"AA","y":"BB"}"""))
    }

    @Test
    fun `jsonString escapes what would break the document`() {
        assertEquals("\"\"", AddonAuth.jsonString(""))
        assertEquals("\"a\\\"b\"", AddonAuth.jsonString("a\"b"))
        assertEquals("\"a\\\\b\"", AddonAuth.jsonString("a\\b"))
        assertEquals("\"a\\nb\"", AddonAuth.jsonString("a\nb"))
    }

    @Test
    fun `a manifest declaring bitchordAuth reads as requiring verification`() {
        val json = Json { ignoreUnknownKeys = true }
        assertTrue(
            json.decodeFromString<AddonManifest>(
                """{"id":"t","resources":["search","stream"],"bitchordAuth":true}""",
            ).requiresBitChordAuth,
        )
        assertTrue(
            json.decodeFromString<AddonManifest>(
                """{"id":"t","resources":["search","stream"],"bitchordAuth":1}""",
            ).requiresBitChordAuth,
        )
        assertFalse(
            json.decodeFromString<AddonManifest>(
                """{"id":"t","resources":["search","stream"],"bitchordAuth":0}""",
            ).requiresBitChordAuth,
        )
        assertFalse(
            json.decodeFromString<AddonManifest>(
                """{"id":"t","resources":["search","stream"]}""",
            ).requiresBitChordAuth,
        )
    }

    @Test
    fun `refusal messages name what the listener can do about them`() {
        assertEquals(
            "This device's clock may be wrong — check the date and time settings",
            AddonAuth.rejectionMessage("stale_proof"),
        )
        assertEquals(
            "This addon didn't accept BitChord's verification (invalid_proof)",
            AddonAuth.rejectionMessage("invalid_proof"),
        )
        assertEquals(
            "This addon didn't accept BitChord's verification",
            AddonAuth.rejectionMessage(null),
        )
    }

    @Test
    fun `header names are the protocol's`() {
        assertEquals("X-BitChord-Token", AddonAuth.TOKEN_HEADER)
        assertEquals("X-BitChord-Proof", AddonAuth.PROOF_HEADER)
    }
}
