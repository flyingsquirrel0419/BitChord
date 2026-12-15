import Foundation

struct ListeningActivity {
    let id: String
    let title: String
    let artist: String
    let art: String
    let start: UInt64
    let end: UInt64

    init?(id: String, title: String, artist: String, thumbnail: String?, local: Bool,
          position: Double, duration: Double, speed: Double, now: TimeInterval) {
        guard !local, !title.isEmpty else { return nil }
        self.id = id
        self.title = Self.field(title)
        self.artist = Self.field(artist)
        guard !self.title.isEmpty else { return nil }
        art = Self.publicCover(thumbnail)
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

    private static func publicCover(_ raw: String?) -> String {
        guard let raw, raw.utf8.count <= 256, let url = URLComponents(string: raw),
              url.scheme == "https", let host = url.host?.lowercased(),
              ["i.ytimg.com", "lh3.googleusercontent.com", "yt3.ggpht.com"].contains(host),
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil else { return "" }
        return raw
    }

    func changed(from previous: Self?) -> Bool {
        guard let old = previous else { return true }
        return id != old.id || title != old.title || artist != old.artist || art != old.art ||
            abs(Double(start) - Double(old.start)) > 2000 || abs(Double(end) - Double(old.end)) > 2000
    }
}
