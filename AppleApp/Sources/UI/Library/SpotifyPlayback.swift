import Foundation

// MARK: - Payloads

struct SpotifyPlaylistsPayload: Decodable {
    struct Item: Decodable, Identifiable {
        let id: String
        let name: String
        let trackCount: Int
    }

    let playlists: [Item]

    static func decode(_ json: String) -> Self? {
        json.data(using: .utf8).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }
}

struct SpotifyPlaylistPayload: Decodable {
    struct Track: Decodable {
        let title: String
        let artists: String
        let durationMs: Int64
        let album: String?
    }

    let id: String
    let name: String
    let tracks: [Track]

    static func decode(_ json: String) -> Self? {
        json.data(using: .utf8).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }
}

struct SpotifyMatchPayload: Decodable {
    let status: String
    let videoId: String?
    let title: String?
    let artist: String?
    let durationText: String?
    let thumbnailUrl: String?
    let confidence: Double

    static func decode(_ json: String) -> Self? {
        json.data(using: .utf8).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }
}

enum SpotifyMatchResult {
    case success(SpotifyMatchPayload)
    case failure(String)
}

/// Track positions identify occurrences, even when two rows resolve to the same recording.
struct SpotifyPlayback {
    private(set) var entries: [QueueEntry] = []
    private(set) var positions: [Int: Int] = [:]
    private(set) var completed = 0
    private(set) var failures = 0

    mutating func append(_ result: SpotifyMatchResult, for track: SpotifyPlaylistPayload.Track) {
        defer { completed += 1 }
        guard case .success(let match) = result else {
            failures += 1
            return
        }
        guard match.status == "MATCHED", let id = match.videoId,
              !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        positions[completed] = entries.count
        entries.append(.youtube(videoId: id, title: match.title ?? track.title,
                                artist: match.artist ?? track.artists, thumbnailUrl: match.thumbnailUrl,
                                durationText: match.durationText, albumName: track.album))
    }
}
