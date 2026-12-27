import Foundation
import CommonCrypto
import CryptoKit
import Security

struct BackupEncryption: Codable {
    let app: String
    let version: Int
    let salt: Data
    let sealed: Data

    private static func key(_ password: String, salt: Data) throws -> SymmetricKey {
        guard salt.count == 16, !password.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = password.withCString { pointer in
            salt.withUnsafeBytes { buffer in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pointer, password.utf8.count,
                    buffer.bindMemory(to: UInt8.self).baseAddress!, 16,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &bytes, 32)
            }
        }
        guard status == kCCSuccess else { throw CocoaError(.fileReadCorruptFile) }
        return SymmetricKey(data: bytes)
    }

    static func encrypt(_ archive: BackupArchive, password: String) throws -> String {
        var random = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, 16, &random) == errSecSuccess else {
            throw CocoaError(.fileWriteUnknown)
        }
        let salt = Data(random)
        let plain = try PropertyListEncoder().encode(archive)
        let box = try AES.GCM.seal(plain, using: key(password, salt: salt))
        guard let combined = box.combined else { throw CocoaError(.fileWriteUnknown) }
        let file = BackupEncryption(app: "bitchord", version: 2, salt: salt, sealed: combined)
        return String(decoding: try JSONEncoder().encode(file), as: UTF8.self)
    }

    func decrypt(password: String) throws -> BackupArchive {
        guard app == "bitchord", version == 2 else { throw CocoaError(.fileReadCorruptFile) }
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: Self.key(password, salt: salt))
        return try PropertyListDecoder().decode(BackupArchive.self, from: plain)
    }
}
