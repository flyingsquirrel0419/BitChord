import Foundation

/// Tag matching follows BitChord Android's ArtistFacts (99f43f42), with
/// separate parsing for local tags and each opt-in service.
enum ReplayGenres {
    enum Provider: String, CaseIterable {
        case musicBrainz, lastFM

        var consentKey: String { "replay.genreConsent." + rawValue }

        func isAllowed(enabled: Bool, consent: Bool, hasKey: @autoclosure () -> Bool) -> Bool {
            enabled && consent && (self != .lastFM || hasKey())
        }

        func query(artist: String, apiKey: String?) -> URL? {
            var parts = URLComponents()
            parts.scheme = "https"
            switch self {
            case .musicBrainz:
                parts.host = "musicbrainz.org"
                parts.path = "/ws/2/artist/"
                let escaped = artist.replacingOccurrences(of: #"\"#, with: #"\\"#)
                    .replacingOccurrences(of: #"""#, with: #"\""#)
                parts.queryItems = [
                    URLQueryItem(name: "query", value: "artist:\"\(escaped)\""),
                    URLQueryItem(name: "limit", value: "5"),
                    URLQueryItem(name: "fmt", value: "json"),
                ]
            case .lastFM:
                guard let apiKey, !apiKey.isEmpty else { return nil }
                parts.host = "ws.audioscrobbler.com"
                parts.path = "/2.0/"
                parts.queryItems = [
                    URLQueryItem(name: "method", value: "artist.getTopTags"),
                    URLQueryItem(name: "artist", value: artist),
                    URLQueryItem(name: "api_key", value: apiKey),
                    URLQueryItem(name: "format", value: "json"),
                ]
            }
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            return parts.url
        }

        /// nil means the response was not a successful lookup. Only a valid
        /// empty result may enter the negative cache.
        func genres(in data: Data, artist: String) -> [String]? {
            typealias Object = [String: Any]
            guard let json = try? JSONSerialization.jsonObject(with: data) as? Object,
                  json["error"] == nil else { return nil }
            let tags: [Object]
            switch self {
            case .musicBrainz:
                guard let artists = json["artists"] as? [Object] else { return nil }
                let wanted = key(artist)
                guard let match = artists.first(where: { row in
                    let aliases = (row["aliases"] as? [Object] ?? []).compactMap { $0["name"] as? String }
                    let names = [row["name"], row["sort-name"]].compactMap { $0 as? String }
                    return (names + aliases).contains { key($0) == wanted }
                }) else { return [] }
                tags = (match["tags"] as? [Object] ?? []).sorted {
                    ($0["count"] as? Int ?? 0) > ($1["count"] as? Int ?? 0)
                }
            case .lastFM:
                guard let top = json["toptags"] as? Object else { return nil }
                if let list = top["tag"] as? [Object] { tags = list }
                else if let single = top["tag"] as? Object { tags = [single] }
                else { return nil }
            }
            return Array(tags.compactMap { $0["name"] as? String }.compactMap(canonical).uniqued().prefix(2))
        }
    }

    static func local(_ values: [String]) -> [String] {
        let tags = values.flatMap { $0.components(separatedBy: CharacterSet(charactersIn: ";,/")) }
            .compactMap(canonical)
        let frequencies = Dictionary(grouping: tags, by: { $0 }).mapValues(\.count)
        return Array(frequencies.keys.sorted {
            let a = frequencies[$0] ?? 0
            let b = frequencies[$1] ?? 0
            return a == b ? $0 < $1 : a > b
        }.prefix(2))
    }

    static func key(_ artist: String) -> String { artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private static func canonical(_ tag: String) -> String? {
        var cleaned = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "&", with: "and")
        cleaned = cleaned.replacingOccurrences(of: #"[^a-z0-9 ]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if cleaned.isEmpty { return nil }
        if let hit = vocabulary[cleaned] { return hit }
        if let alias = aliases[cleaned], let hit = vocabulary[alias] { return hit }
        return nil
    }

    private static let spellings: [String: String] = [
        "randb": "R&B", "edm": "EDM", "lo fi": "Lo-Fi", "hip hop": "Hip-Hop",
        "k pop": "K-Pop", "j pop": "J-Pop", "j rock": "J-Rock", "c pop": "C-Pop",
        "drum and bass": "Drum & Bass", "singer songwriter": "Singer-Songwriter",
        "post punk": "Post-Punk", "post rock": "Post-Rock", "bossa nova": "Bossa Nova",
    ]

    private static let vocabulary: [String: String] = {
        let names = [
            "pop", "rock", "hip hop", "rap", "randb", "soul", "funk", "jazz", "blues",
            "country", "folk", "indie", "indie pop", "indie rock", "alternative",
            "alternative rock", "metal", "heavy metal", "punk", "punk rock", "hardcore",
            "electronic", "house", "deep house", "techno", "trance", "dubstep",
            "drum and bass", "edm", "ambient", "lo fi", "synthpop", "disco",
            "classical", "opera", "soundtrack", "instrumental", "acoustic",
            "reggae", "reggaeton", "dancehall", "ska", "latin", "salsa", "bossa nova",
            "afrobeats", "afrobeat", "k pop", "j pop", "j rock", "c pop",
            "bollywood", "punjabi", "desi", "bhangra", "hindi", "sufi", "ghazal",
            "singer songwriter", "emo", "grunge", "shoegaze", "psychedelic",
            "progressive rock", "hard rock", "garage rock", "post punk", "new wave",
            "gospel", "christian", "world", "experimental", "trap", "drill", "grime",
            "phonk", "hyperpop", "chillout", "downtempo", "jungle", "garage",
            "bluegrass", "americana", "swing", "big band", "motown", "britpop",
            "dream pop", "art pop", "noise", "industrial", "gothic", "doom metal",
            "black metal", "death metal", "thrash metal", "metalcore", "post rock",
            "math rock", "jam band", "surf rock", "rockabilly", "boom bap",
            "cloud rap", "conscious hip hop", "west coast rap", "east coast rap",
        ]
        var map: [String: String] = [:]
        for name in names {
            map[name] = spellings[name] ?? name.split(separator: " ").map { $0.capitalized }.joined(separator: " ")
        }
        return map
    }()

    private static let aliases: [String: String] = [
        "rnb": "randb", "r and b": "randb", "rhythm and blues": "randb",
        "contemporary randb": "randb", "hiphop": "hip hop", "hip hop rap": "hip hop",
        "lofi": "lo fi", "lo fi hip hop": "lo fi", "chillhop": "lo fi",
        "kpop": "k pop", "jpop": "j pop", "jrock": "j rock", "cpop": "c pop",
        "korean": "k pop", "dnb": "drum and bass", "drum n bass": "drum and bass",
        "drumandbass": "drum and bass", "electronica": "electronic", "electro": "electronic",
        "dance": "electronic", "electropop": "synthpop", "synth pop": "synthpop",
        "indierock": "indie rock", "indiepop": "indie pop", "alt rock": "alternative rock",
        "altrock": "alternative rock", "singersongwriter": "singer songwriter",
        "female vocalists": "pop", "hindi pop": "bollywood", "indian": "desi",
        "filmi": "bollywood", "afro beats": "afrobeats", "afropop": "afrobeats",
        "amapiano": "afrobeats", "regueton": "reggaeton", "latin pop": "latin",
        "trip hop": "downtempo", "nu metal": "metal", "classic rock": "rock",
        "soft rock": "rock", "pop rock": "rock", "pop punk": "punk",
        "hardcore punk": "hardcore", "orchestral": "classical", "film score": "soundtrack",
        "score": "soundtrack", "ost": "soundtrack", "chill": "chillout",
        "chillwave": "chillout", "worship": "christian", "rap rock": "rap",
        "gangsta rap": "rap", "underground hip hop": "hip hop",
    ]
}

private extension Sequence where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
