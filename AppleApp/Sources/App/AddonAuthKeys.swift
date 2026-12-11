import CommonCrypto
import CryptoKit
import Foundation
import Security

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
        guard
            let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKey, nil)
        else { return nil }
        let tag = "app.bitchord.BitChord.addon-auth-key".data(using: .utf8)!
        // Try the stored key first.
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrApplicationTag as String: tag,
            kSecReturnRef as String: true,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let key = item as? SecKey, let pair = pair(from: key) {
            return pair
        }
        // None stored: generate. 256-bit EC, sign-only, this device only.
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: tag,
                kSecAttrAccessControl as String: access,
            ],
        ]
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
              let pair = pair(from: privateKey) else { return nil }
        return pair
    }

    private static func pair(from privateKey: SecKey) -> AddonKeyPair? {
        guard SecKeyIsValid(privateKey),
              privateKey.keyType == kSecAttrKeyTypeECSECPrimeRandom,
              let publicKey = SecKeyCopyPublicKey(privateKey) as SecKey?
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
        guard let keyPair = AddonKeyPair.load() else { return }
        AddonAuthKeysBridge.shared.setImpl(value: Impl(keyPair: keyPair))
    }

    private final class Impl: AddonAuthKeysBridgeImpl {
        private let keyPair: AddonKeyPair

        init(keyPair: AddonKeyPair) { self.keyPair = keyPair }

        func ensureKey(completion: @escaping AddonAuthKeysBridgeCompletion) {
            completion.onResult(error: nil)
        }

        func publicKeyJwk(completion: @escaping AddonAuthKeysBridgeTextCompletion) {
            do {
                completion.onResult(value: try keyPair.publicJwk(), error: nil)
            } catch {
                completion.onResult(value: nil, error: String(describing: error))
            }
        }

        func sign(_ message: Data, completion: @escaping AddonAuthKeysBridgeDataCompletion) {
            do {
                completion.onResult(value: try keyPair.sign(message: message), error: nil)
            } catch {
                completion.onResult(value: nil, error: String(describing: error))
            }
        }

        func deleteKey() {
            let tag = "app.bitchord.BitChord.addon-auth-key".data(using: .utf8)!
            let query: [String: Any] = [
                kSecClass as String: kSecClassKey,
                kSecAttrApplicationTag as String: tag,
            ]
            SecItemDelete(query as CFDictionary)
        }
    }
}

