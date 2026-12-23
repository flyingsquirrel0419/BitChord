import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

// BitChord Connect v1, interoperable with kushagrasinghx/BitChord@99f43f42 and BitChord-PC.
struct ConnectLoad: Encodable {
    struct Track: Encodable {
        let id: String
        let title: String
        let artist: String
        let album: String?
        let durationMs: Int
        let explicit: Bool
        let video: Bool
    }

    let t = "load"
    let tracks: [Track]
    let index: Int
    let playing: Bool
    let positionMs: Int
    let `repeat`: String
    let shuffle: Bool

    static func portableID(_ entry: QueueEntry) -> String? {
        guard !entry.isLocal, entry.source.hasPrefix("yt:"), let id = entry.videoId, id.utf8.count == 11,
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") })
        else { return nil }
        return id
    }

    init?(queue: [QueueEntry], current: Int, seconds: Double, playing: Bool, mode: String, shuffle: Bool) {
        guard queue.indices.contains(current), Self.portableID(queue[current]) != nil else { return nil }
        var items = [Track]()
        var selected = 0
        for i in max(0, current - 20)...min(queue.count - 1, current + 150) {
            let item = queue[i]
            guard let id = Self.portableID(item) else { continue }
            if i == current { selected = items.count }
            items.append(Track(id: id, title: item.title, artist: item.artist, album: item.albumName,
                               durationMs: Self.milliseconds(item.durationSeconds),
                               explicit: item.isExplicit == true, video: item.isVideo))
        }
        tracks = items
        index = selected
        positionMs = Self.milliseconds(seconds)
        self.playing = playing
        self.repeat = mode
        self.shuffle = shuffle
    }

    private static func milliseconds(_ seconds: Double) -> Int {
        seconds.isFinite ? Int(max(0, min(seconds, 1e9)) * 1000) : 0
    }
}

enum ConnectFailure: Error { case invalid, storage }

#if canImport(CryptoKit)
struct ConnectChannel {
    static func pair(client: String, server: String, nonces: Data, peer: Data,
                     own: P256.KeyAgreement.PrivateKey) throws -> (code: String, key: Data) {
        let remote = try P256.KeyAgreement.PublicKey(x963Representation: peer)
        let secret = try own.sharedSecretFromKeyAgreement(with: remote)
        let input = Data("bitchord-connect/v1 pair\0\(client)\0\(server)\0".utf8)
        let hash = Data(SHA256.hash(data: input + nonces + peer + own.publicKey.x963Representation))
        let mac = HMAC<SHA256>.authenticationCode(for: hash, using: secret.withUnsafeBytes { SymmetricKey(data: $0) })
        let number = mac.prefix(4).reduce(UInt32.zero) { ($0 << 8) | UInt32($1) }
        let key = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: hash,
            sharedInfo: Data("bitchord-connect/v1 key".utf8), outputByteCount: 32)
        return (String(format: "%06u", (number & 0x7fffffff) % 1_000_000), key.withUnsafeBytes { Data($0) })
    }

    private let inbound: SymmetricKey
    private let outbound: SymmetricKey
    private var sent: UInt64 = 0
    private var received: UInt64 = 0

    init(key: Data, nonces: Data) {
        let keys = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: key), salt: nonces,
            info: Data("bitchord-connect/v1 session".utf8), outputByteCount: 64)
        let bytes = keys.withUnsafeBytes { Data($0) }
        inbound = SymmetricKey(data: bytes.prefix(32))
        outbound = SymmetricKey(data: bytes.suffix(32))
    }

    mutating func seal(_ data: Data) throws -> Data {
        guard sent < UInt64.max else { throw ConnectFailure.invalid }
        sent += 1
        let counter = withUnsafeBytes(of: sent.bigEndian) { Data($0) }
        let nonce = try AES.GCM.Nonce(data: Data(repeating: 0, count: 4) + counter)
        let box = try AES.GCM.seal(data, using: outbound, nonce: nonce)
        return counter + box.ciphertext + box.tag
    }

    mutating func open(_ frame: Data) throws -> Data {
        guard frame.count >= 24 else { throw ConnectFailure.invalid }
        let counter = frame.prefix(8).reduce(UInt64.zero) { ($0 << 8) | UInt64($1) }
        guard counter > received else { throw ConnectFailure.invalid }
        let box = try AES.GCM.SealedBox(combined: Data(repeating: 0, count: 4) + frame)
        let data = try AES.GCM.open(box, using: inbound)
        received = counter
        return data
    }
}
#endif
