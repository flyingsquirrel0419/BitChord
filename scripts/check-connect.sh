#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d .connect-test.XXXXXX)
trap 'rm -rf "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation
var queue = (0..<200).map { QueueEntry.youtube(videoId: String(format: "%011d", $0),
                                              title: "Track", artist: "Artist", durationText: "3:45") }
func load(_ index: Int) -> ConnectLoad? {
    ConnectLoad(queue: queue, current: index, seconds: 12.5, playing: true, mode: "all", shuffle: true)
}
precondition(load(25)?.tracks.count == 171 && load(25)?.index == 20)
queue[21].isLocal = true
queue[22].source = "yt:invalid"
queue[23].thumbnailUrl = "https://example.com/private"
precondition(load(21) == nil && load(22) == nil && load(200) == nil)
let payload = load(25)!
precondition(payload.index == 18 && payload.tracks.count == 169)
precondition(payload.tracks[18].id == queue[25].id && payload.tracks[18].durationMs == 225000)
let data = try JSONEncoder().encode(payload)
let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
precondition(json["t"] as? String == "load" && json["repeat"] as? String == "all")
precondition(json["positionMs"] as? Int == 12500 && json["shuffle"] as? Bool == true)
precondition(!String(decoding: data, as: UTF8.self).contains("private"))
print("PASS Connect queue window, filtered index, metadata and load fields")

#if canImport(CryptoKit)
import CryptoKit
// Published compatibility vector from kushagrasinghx/BitChord@99f43f42 ConnectCryptoTest.
func hex(_ string: String) -> Data {
    var result = Data()
    var rest = string[...]
    while !rest.isEmpty {
        result.append(UInt8(rest.prefix(2), radix: 16)!)
        rest = rest.dropFirst(2)
    }
    return result
}
let client = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0x11, count: 32))
let server = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0x22, count: 32))
let nonces = Data(0..<32)
let pair = try ConnectChannel.pair(client: "pc-1", server: "phone-1", nonces: nonces,
                                   peer: client.publicKey.x963Representation, own: server)
precondition(pair.code == "015679")
precondition(pair.key == hex("4395c41fe2edb50476682d294cc441beb83c3721cb756b86afe3a516db84d6bb"))
var channel = ConnectChannel(key: pair.key, nonces: nonces)
let frame = hex("0000000000000001127adc3851297a36a8a24bdb9988b8f379cba30a0503bff86b86cd81b0")
var damaged = frame
damaged[8] ^= 1
precondition((try? channel.open(damaged)) == nil)
let ready = Data(#"{"t":"ready"}"#.utf8)
precondition((try? channel.open(frame)) == ready)
precondition((try? channel.open(frame)) == nil)
let outbound = try channel.seal(ready)
let box = try AES.GCM.SealedBox(combined: Data(repeating: 0, count: 4) + outbound)
let serverKey = SymmetricKey(data: hex("5e0773202f352971f0ee9669dadf26d312e69dcb487e563f048af3bf45471565"))
precondition((try? AES.GCM.open(box, using: serverKey)) == ready)
print("PASS Connect pairing, directional keys, authenticated frames and replay rejection")
#else
print("SKIP CryptoKit vector requires macOS")
#endif
SWIFT
swiftc AppleApp/Sources/PlaybackSession/QueueEntry.swift AppleApp/Sources/Connect/ConnectWire.swift "$work/main.swift" -o "$work/test"
"$work/test"
