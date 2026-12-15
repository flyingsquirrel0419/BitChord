import Foundation

struct ListeningActivity {
    let id: String
    let title: String
    let artist: String
    let art: String
    let fallbackArt: String
    let songURL: String
    let artistURL: String
    let start: UInt64
    let end: UInt64

    init?(id: String, title: String, artist: String, thumbnail: String?, local: Bool,
          videoID: String? = nil, artistID: String? = nil,
          position: Double, duration: Double, speed: Double, now: TimeInterval) {
        guard !local, !title.isEmpty else { return nil }
        self.id = id
        self.title = Self.field(title)
        self.artist = Self.field(artist)
        guard !self.title.isEmpty else { return nil }
        let video = Self.validID(videoID, length: 11)
        let channel = Self.validID(artistID, length: 24).flatMap { $0.hasPrefix("UC") ? $0 : nil }
        songURL = video.map { "https://music.youtube.com/watch?v=\($0)" }
            ?? Self.search(self.title + " " + self.artist)
        artistURL = channel.map { "https://music.youtube.com/channel/\($0)" }
            ?? Self.search(self.artist)
        let sleeve = Self.publicCover(thumbnail)
        let still = video.map { "https://i.ytimg.com/vi/\($0)/hqdefault.jpg" } ?? ""
        art = sleeve.isEmpty ? still : sleeve
        fallbackArt = art == still ? "" : still
        if position.isFinite, duration.isFinite, speed.isFinite, speed > 0,
           position >= 0, duration > position, now.isFinite,
           now > position / speed, now + duration / speed < 1e12 {
            start = UInt64((now - position / speed) * 1000)
            end = UInt64((now + (duration - position) / speed) * 1000)
        } else {
            start = 0
            end = 0
        }
    }

    // Keep UTF-8 intact at the SDK's field limit.
    private static func field(_ text: String) -> String {
        var result = ""
        for character in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            if character == "\0" || result.utf8.count + character.utf8.count > 128 { break }
            result.append(character)
        }
        return result
    }

    private static func validID(_ raw: String?, length: Int) -> String? {
        guard let raw, raw.utf8.count == length,
              raw.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") })
        else { return nil }
        return raw
    }

    // Build from public metadata only. Never pass through a provider's stream URL or ID.
    private static func search(_ query: String) -> String {
        let prefix = "https://music.youtube.com/search?q="
        var result = prefix
        for character in query.trimmingCharacters(in: .whitespacesAndNewlines) {
            guard let part = String(character).addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                  result.utf8.count + part.utf8.count <= 256 else { break }
            result += part
        }
        return result == prefix ? "" : result
    }

    private static func publicCover(_ raw: String?) -> String {
        guard let raw, raw.utf8.count <= 300, let url = URLComponents(string: raw),
              url.scheme == "https", let host = url.host?.lowercased(),
              ["i.ytimg.com", "img.youtube.com", "lh3.googleusercontent.com", "lh3.ggpht.com", "yt3.ggpht.com"].contains(host),
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil else { return "" }
        if host == "i.ytimg.com" || host == "img.youtube.com" { return raw }
        let sized = raw.replacingOccurrences(of: #"=(w\d+-h\d+|s\d+)(?=-|$)"#,
                                             with: "=w600-h600", options: .regularExpression)
        return sized.utf8.count <= 300 ? sized : raw
    }

    func changed(from previous: Self?) -> Bool {
        guard let old = previous else { return true }
        return id != old.id || title != old.title || artist != old.artist || art != old.art ||
            songURL != old.songURL || artistURL != old.artistURL ||
            abs(Double(start) - Double(old.start)) > 2000 || abs(Double(end) - Double(old.end)) > 2000
    }
}
