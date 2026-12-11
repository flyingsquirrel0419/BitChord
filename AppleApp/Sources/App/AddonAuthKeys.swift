import CommonCrypto
import CryptoKit
import Foundation
import Security
import BitChordShared

/// The P-256 key pair addon auth signs with, held in the Keychain.
///
/// The verification service binds every token it issues to the public half of
/// one key; the private half never leaves the device. A per-install key rather
/// than a per-session one, so a token survives the process being killed and a
/// new check-in only happens when the token expires or is refused.
private struct AddonKeyPair {
    let privateKey: SecKey
    let publicKey: SecKey

    static func load() -> AddonKeyPair? {
        let tag = "app.bitchord.BitChord.addon-auth-key".data(using: .utf8)!
        // Try the stored key first.
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrApplicationTag as String: tag,
            kSecReturnRef as String: true,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let item {
            return pair(from: item as! SecKey)
        }
        // None stored: generate. 256-bit EC, sign-only, this device only.
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: tag,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ],
        ]
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
              let pair = pair(from: privateKey) else { return nil }
        return pair
    }

    private static func pair(from privateKey: SecKey) -> AddonKeyPair? {
        guard let publicKey = SecKeyCopyPublicKey(privateKey)
        else { return nil }
        return AddonKeyPair(privateKey: privateKey, publicKey: publicKey)
    }

    /// The public half as the JWK the check-in body carries: `{kty,crv,x,y}`,
    /// with x and y the raw 32-byte coordinates in unpadded base64url.
    func publicJwk() throws -> String {
        var error: Unmanaged<CFError>?
        guard let data = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw error!.takeRetainedValue() as Error
        }
        // An EC public key's external form is 0x04 || X || Y.
        let bytes = [UInt8](data)
        guard bytes.count == 65, bytes[0] == 0x04 else {
            throw NSError(domain: "AddonAuth", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "unexpected public key form"])
        }
        let x = Data(bytes[1...32]).base64URLEncoded()
        let y = Data(bytes[33...64]).base64URLEncoded()
        return "{\"kty\":\"EC\",\"crv\":\"P-256\",\"x\":\"\(x)\",\"y\":\"\(y)\"}"
    }

    /// A raw 64-byte `r || s` P-256 signature over `message` — the fixed form
    /// JOSE, WebCrypto and the addon-side verifiers expect, not CommonCrypto's
    /// DER.
    func sign(message: Data) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let der = SecKeyCreateSignature(
            privateKey, .ecdsaSignatureMessageX962SHA256, message as CFData, &error) as Data?
        else { throw error!.takeRetainedValue() as Error }
        // DER: SEQUENCE { INTEGER r, INTEGER s } → r || s, each left-padded to 32.
        let bytes = [UInt8](der)
        var offset = 2 // 0x30, total length (one-byte length is guaranteed at 70 bytes)
        func integer() -> [UInt8] {
            offset += 2 // 0x02, length
            var value = Array(bytes[offset..<(offset + Int(bytes[offset - 1]))])
            offset += value.count
            while value.first == 0 { value.removeFirst() } // ASN.1 sign pad
            return Array(repeating: 0, count: 32 - value.count) + value
        }
        let r = integer()
        let s = integer()
        return Data(r + s)
    }
}

extension Data {
    func base64URLEncoded() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Wires the shared module's addon-key seam to the Keychain-backed key at launch.
enum AddonAuthKeysWiring {
    static func install() {
        AddonAuthKeysBridge.shared.setImpl(value: Impl())
    }

    private final class Impl: AddonAuthKeysBridgeImpl {
        private let lock = NSLock()
        private var keyPair: AddonKeyPair?

        private func withKey<T>(_ body: (AddonKeyPair) throws -> T) throws -> T {
            lock.lock()
            defer { lock.unlock() }
            if keyPair == nil { keyPair = AddonKeyPair.load() }
            guard let keyPair else { throw NSError(domain: "AddonAuth", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not load the secure key"]) }
            return try body(keyPair)
        }

        func ensureKey(completion: AddonAuthKeysBridgeCompletion) {
            do { try withKey { _ in () }; completion.onResult(error: nil) }
            catch { completion.onResult(error: String(describing: error)) }
        }

        func publicKeyJwk(completion: AddonAuthKeysBridgeTextCompletion) {
            do {
                completion.onResult(value: try withKey { try $0.publicJwk() }, error: nil)
            } catch {
                completion.onResult(value: nil, error: String(describing: error))
            }
        }

        func sign(message: KotlinByteArray, completion: AddonAuthKeysBridgeDataCompletion) {
            do {
                let data = Data((0..<message.size).map { UInt8(bitPattern: message.get(index: $0)) })
                let signed = try withKey { try $0.sign(message: data) }
                let result = KotlinByteArray(size: Int32(signed.count))
                for (index, byte) in signed.enumerated() { result.set(index: Int32(index), value: Int8(bitPattern: byte)) }
                completion.onResult(value: result, error_: nil)
            } catch {
                completion.onResult(value: nil, error_: String(describing: error))
            }
        }

        func deleteKey() {
            lock.lock()
            defer { lock.unlock() }
            keyPair = nil
            let tag = "app.bitchord.BitChord.addon-auth-key".data(using: .utf8)!
            let query: [String: Any] = [
                kSecClass as String: kSecClassKey,
                kSecAttrApplicationTag as String: tag,
            ]
            SecItemDelete(query as CFDictionary)
        }
    }
}

