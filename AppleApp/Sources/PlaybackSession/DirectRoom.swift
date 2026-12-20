import Foundation

struct DirectInvite: Equatable {
    let room: String
    let secret: String

    var isPublic: Bool { room.hasPrefix("open-") }

    init(isPublic: Bool = false) {
        room = (isPublic ? "open-" : "jam-") + UUID().uuidString.lowercased()
        secret = Data((0..<32).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
    }

    var link: String {
        let fragment = secret.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-").dropLast()
        return "bitchord://direct/" + room + "#" + fragment
    }

    init?(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = text.hasPrefix("bitchord://direct/open-") ? "open-" : "jam-"
        let prefix = "bitchord://direct/" + kind
        guard text.hasPrefix(prefix), text.utf8.count == prefix.utf8.count + 80 else { return nil }
        let parts = text.dropFirst(prefix.count).split(separator: "#")
        guard parts.count == 2, parts[0].count == 36, UUID(uuidString: String(parts[0])) != nil else { return nil }
        room = kind + parts[0]
        secret = parts[1].replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "-", with: "+") + "="
        guard let data = Data(base64Encoded: secret), data.count == 32,
              data.base64EncodedString() == secret, link == text else { return nil }
    }
}

struct PublicRoom: Decodable, Identifiable {
    let id, name, link: String
    let count, limit: Int

    static func nameError(_ name: String) -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Enter a name for your public party."
        }
        if name.count > 40 { return "Use 40 characters or fewer." }
        if name.utf16.count > 80 { return "Shorten the name or use fewer emojis." }
        if name.rangeOfCharacter(from: .controlCharacters.union(.newlines)) != nil {
            return "Use a single line without control characters."
        }
        return nil
    }

    static func validName(_ name: String) -> Bool { nameError(name) == nil }

    var valid: Bool {
        guard let invite = DirectInvite(link), invite.isPublic, invite.room == id else { return false }
        return Self.validName(name) && (2...99).contains(limit) && (1...limit).contains(count)
    }
}

struct DirectSong: Codable, Equatable {
    enum Kind: String, Codable { case youtube, addon, library }
    let id: String
    let title: String
    let artist: String
    var kind: Kind = .youtube

    var valid: Bool {
        guard title.utf8.count <= 180, artist.utf8.count <= 180 else { return false }
        if kind != .youtube { return id.isEmpty && !title.isEmpty }
        return id.utf8.count == 11 && id.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }
}

/// A single public YouTube Music cover identifier. Never follow a URL supplied
/// by a peer or forward a provider's query string, headers or local references.
struct RoomCover: Codable, Equatable {
    enum CDN: String, CaseIterable {
        case music = "lh3.googleusercontent.com"
        case google = "lh3.ggpht.com"
        case youtube = "yt3.ggpht.com"
        case channel = "yt3.googleusercontent.com"
    }
    let host: String
    let asset: String

    init?(_ thumbnail: String?) {
        guard let thumbnail, thumbnail.utf8.count <= 1024,
              let cdn = CDN.allCases.map({ $0.rawValue }).first(where: { thumbnail.hasPrefix("https://" + $0 + "/") }) else { return nil }
        host = cdn
        let path = thumbnail.dropFirst(9 + cdn.count)
        asset = String(path.prefix { $0 != "=" && $0 != "?" && $0 != "#" })
        guard url != nil else { return nil }
    }

    var url: String? {
        guard CDN(rawValue: host) != nil, (8...512).contains(asset.utf8.count),
              asset.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) ||
                  (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        return "https://" + host + "/" + asset + "=w1200-h1200-l90-rj"
    }

    /// 4:3 YouTube stills contain a 16:9 picture with horizontal bars.
    static func squareSide(width: Int, height: Int) -> Int {
        width * 3 == height * 4 ? width * 9 / 16 : min(width, height)
    }
}

// The wire queue is a window starting at the playing song. Only send an
// opaque version and the section boundary, never local file identifiers.
struct RoomQueueWindow: Codable, Equatable {
    let revision: UUID
    let count: Int
    let autoplayStart: Int

    var valid: Bool { (1...8).contains(count) && (1...count).contains(autoplayStart) }

    func allows(from: Int, to: Int?) -> Bool {
        guard valid, from > 0, from < count else { return false }
        guard let to else { return true }
        return to > 0 && to < count && to != from && (from < autoplayStart) == (to < autoplayStart)
    }
}

struct DirectFrame: Codable {
    let songs: [DirectSong]
    let playing: Bool
    let position: Double
    var duration: Double = 0
    // Optional for compatibility with build 65.
    var buffering: Bool? = nil
    var hasPrevious: Bool? = nil
    var hasNext: Bool? = nil
    var supportsSelection: Bool? = nil
    var supportsPlayNextBatch: Bool? = nil
    var rate: Double? = nil
    var cover: RoomCover? = nil
    var window: RoomQueueWindow? = nil

    var valid: Bool {
        if let window, !window.valid || window.count != songs.count { return false }
        return (0.5...2).contains(rate ?? 1) && songs.count <= 8 && songs.allSatisfy({ $0.valid }) &&
            (0...604800).contains(position) && (0...604800).contains(duration)
    }
}

struct RoomCommand: Codable {
    enum Action: String, Codable { case play, pause, previous, next, seek, add, playNext, playNextBatch, playNow, jump, remove, move }
    let action: Action
    var seconds: Double? = nil
    var song: DirectSong? = nil
    var batch: [DirectSong]? = nil
    var offset: Int? = nil
    var destination: Int? = nil
    var revision: UUID? = nil

    func editOffset(in window: RoomQueueWindow) -> Int? {
        guard action == .move || action == .remove, valid, revision == window.revision,
              let offset, window.allows(from: offset, to: destination) else { return nil }
        return offset
    }

    func selectedOffset(in songs: [DirectSong]) -> Int? {
        guard action == .jump, valid, let offset, songs.indices.contains(offset),
              songs[offset] == song else { return nil }
        return offset
    }

    // The batch must fit in one room message. A single command preserves the
    // local queue's whole-collection semantics even if the player is idle.
    static let maxPlayNextBatchCount = 40
    private static let maxPlayNextBatchBytes = 12_000

    func resolvePlayNextBatch<Entry>(_ resolve: (DirectSong) async -> Entry?) async -> [Entry]? {
        guard action == .playNextBatch, valid, let batch else { return nil }
        var entries: [Entry] = []
        for song in batch {
            guard !Task.isCancelled, let entry = await resolve(song) else { return nil }
            entries.append(entry)
        }
        return Task.isCancelled ? nil : entries
    }

    var valid: Bool {
        if action != .playNextBatch && batch != nil { return false }
        switch action {
        case .move, .remove:
            guard let offset, (1...7).contains(offset), revision != nil, seconds == nil, song == nil else { return false }
            if action == .remove { return destination == nil }
            guard let destination else { return false }
            return (1...7).contains(destination) && destination != offset
        case .playNextBatch:
            guard song == nil, offset == nil, destination == nil, revision == nil, seconds == nil, let batch,
                  (2...Self.maxPlayNextBatchCount).contains(batch.count),
                  batch.allSatisfy({ $0.kind != .library && $0.valid }),
                  let encoded = try? JSONEncoder().encode(batch) else { return false }
            return encoded.count <= Self.maxPlayNextBatchBytes
        case .seek: return seconds.map { (0...604800).contains($0) } == true
        case .jump:
            guard let offset, let song else { return false }
            return (1...7).contains(offset) && song.valid
        case .add, .playNext, .playNow:
            guard let song else { return false }
            return song.valid && song.kind != .library
        default: return song == nil && seconds == nil
        }
    }
}

/// Only fixed codes cross into diagnostics. Peer errors can contain invite data.
enum DirectFailure: String {
    case full, audio, invite, startup, signaling, missing, network, refused, lost, timeout, invalid, interrupted

    init(code: String?, connected: Bool) {
        switch code {
        case "full": self = .full
        case "peer-unavailable": self = .missing
        case "network", "server-error", "socket-error", "socket-closed", "unavailable-id": self = .signaling
        case "browser-incompatible", "startup": self = .startup
        case "timeout": self = .timeout
        case "invalid": self = .invalid
        case "closed": self = connected ? .lost : .refused
        default: self = connected ? .lost : .network
        }
    }

    var title: String {
        switch self {
        case .full: return "Party full"
        case .audio: return "Room audio stopped"
        case .invite: return "Incomplete invite"
        case .startup: return "Direct listening couldn’t start"
        case .signaling: return "Can’t reach the room service"
        case .missing: return "Room not found"
        case .network: return "Direct connection failed"
        case .refused: return "Couldn’t join the room"
        case .lost: return "Connection lost"
        case .timeout: return "Connection timed out"
        case .invalid: return "Couldn’t read playback updates"
        case .interrupted: return "Direct listening interrupted"
        }
    }

    var hint: String {
        switch self {
        case .full: return "Try again when someone leaves or choose another party."
        case .audio: return "Check your audio output and rejoin the room."
        case .invite: return "Copy the whole link from the host, including everything after #."
        case .startup: return "Reopen BitChord and try again. If this continues, send the app diagnostic report."
        case .signaling: return "Check your internet connection and try again in a moment."
        case .missing: return "Ask the host to open the room and share the latest invite."
        case .network: return "This network may block direct connections. Switch between Wi-Fi and mobile data."
        case .refused: return "Check that the room has space and you have the latest invite."
        case .lost: return "Check that the host still has BitChord open, then rejoin."
        case .timeout: return "Keep BitChord open on both devices. If it happens again, try another network."
        case .invalid: return "Check the invite and make sure both devices use the latest build."
        case .interrupted: return "Return to BitChord and reconnect when you’re ready."
        }
    }
}

/// Advance between room snapshots, but never keep singing indefinitely
/// when the sender stops updating. A seek replaces the anchor immediately.
struct RoomLyricsClock {
    var anchor = Date.distantPast
    var rate = 1.0

    func position(at now: Date, seconds: Double, duration: Double, running: Bool) -> Double {
        guard running else { return seconds }
        let elapsed = min(0.75, max(0, now.timeIntervalSince(anchor)))
        let projected = seconds + elapsed * rate
        return duration > 0 ? min(duration, projected) : projected
    }
}
