import Foundation

struct DirectInvite: Equatable {
    let room: String
    let secret: String

    init() {
        room = "bc-" + UUID().uuidString.lowercased()
        secret = Data((0..<32).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
    }

    var link: String {
        let fragment = secret.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-").dropLast()
        return "bitchord://direct/" + room + "#" + fragment
    }

    init?(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "bitchord://direct/bc-"
        guard text.hasPrefix(prefix), text.utf8.count == prefix.utf8.count + 80 else { return nil }
        let parts = text.dropFirst(prefix.count).split(separator: "#")
        guard parts.count == 2, parts[0].count == 36, UUID(uuidString: String(parts[0])) != nil else { return nil }
        room = "bc-" + parts[0]
        secret = parts[1].replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "-", with: "+") + "="
        guard let data = Data(base64Encoded: secret), data.count == 32,
              data.base64EncodedString() == secret, link == text else { return nil }
    }
}

struct DirectSong: Codable, Equatable {
    let id: String
    let title: String
    let artist: String

    var valid: Bool {
        id.utf8.count == 11 && id.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        } && title.utf8.count <= 256 && artist.utf8.count <= 256
    }
}

struct DirectFrame: Codable {
    let songs: [DirectSong]
    let playing: Bool
    let position: Double

    func target(rtt: Double) -> Double? {
        guard songs.count <= 6, songs.allSatisfy({ $0.valid }),
              (0...86400).contains(position), (0...3000).contains(rtt) else { return nil }
        return position + (playing ? rtt / 2000 : 0)
    }
}

struct DirectDrift {
    private var previousMiss = false
    private var lastSeek = -Double.infinity

    mutating func needsSeek(target: Double, actual: Double, now: Double) -> Bool {
        let delta = abs(target - actual)
        guard delta > 0.45, now - lastSeek >= 3 else { previousMiss = false; return false }
        guard previousMiss || delta > 2 else { previousMiss = true; return false }
        previousMiss = false
        lastSeek = now
        return true
    }
}
