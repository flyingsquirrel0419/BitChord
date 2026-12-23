import Foundation

struct Entry: Decodable, Identifiable, Hashable {
    struct Credit: Decodable, Hashable { let name: String }
    let id: String
    let name: String
    let type: String
    let artists: [Credit]?
    var link: URL { URL(string: "https://open.spotify.com")!.appendingPathComponent(type).appendingPathComponent(id) }
    var uri: String { "spotify:\(type):\(id)" }
}

struct Page: Decodable {
    struct Row: Decodable {
        let value: Entry?
        enum Key: CodingKey { case item, track }
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: Key.self)
            value = (try? box.decode(Entry.self, forKey: .item))
                ?? (try? box.decode(Entry.self, forKey: .track))
                ?? (try? Entry(from: decoder))
        }
    }
    let items: [Row?]
    let next: String?
    var entries: [Entry] {
        items.compactMap { $0?.value }.filter {
            ["playlist", "track"].contains($0.type) && !$0.id.isEmpty &&
                $0.id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }
    }
    struct Search: Decodable { let tracks: Page }
}

enum Shelf: Hashable {
    case playlists, songs, search(String), playlist(String)
    func request(_ offset: Int) -> URL {
        let path: String
        var query = [URLQueryItem(name: "limit", value: "10"), URLQueryItem(name: "offset", value: String(offset))]
        switch self {
        case .playlists: path = "me/playlists"
        case .songs: path = "me/tracks"
        case .playlist(let id): path = "playlists/\(id)/items"
        case .search(let term):
            path = "search"
            query += [.init(name: "type", value: "track"), .init(name: "q", value: term)]
        }
        return URL(string: "https://api.spotify.com/v1/\(path)")!.appending(queryItems: query)
    }
}
