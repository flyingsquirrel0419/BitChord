import Foundation

/// Resolve the public cover on Discord before publishing the activity.
/// Keep the original payload intact if the proxy cannot supply a path.
struct DiscordArtwork {
    let urls: [String]
    var url: String { urls[0] }
    let application: String
    private let envelope: [String: Any]

    init?(_ payload: String, thumbnail: String? = nil) {
        guard let root = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              let body = root["d"] as? [String: Any],
              let activity = (body["activities"] as? [[String: Any]])?.first,
              let app = activity["application_id"] as? String, !app.isEmpty,
              app.allSatisfy({ $0.isASCII && $0.isNumber }),
              let assets = activity["assets"] as? [String: Any],
              let image = assets["large_image"] as? String, image.utf8.count <= 256,
              let parsed = URL(string: image), parsed.scheme == "https",
              parsed.user == nil, parsed.password == nil, parsed.port == nil,
              let host = parsed.host,
              ["i.ytimg.com", "lh3.googleusercontent.com", "lh3.ggpht.com", "yt3.ggpht.com"].contains(host)
        else { return nil }
        // Album-only tracks may have no usable video still. Ask for both
        // public renditions together and keep the real sleeve first.
        var candidates = [image]
        if let thumbnail, let source = URL(string: thumbnail), source.scheme == "https",
           source.query == nil, source.fragment == nil, source.port == nil,
           source.user == nil, source.password == nil,
           ["lh3.googleusercontent.com", "lh3.ggpht.com", "yt3.ggpht.com"].contains(source.host ?? "") {
            let sleeve = thumbnail.replacingOccurrences(of: #"w\d+-h\d+"#, with: "w600-h600", options: .regularExpression)
            if sleeve != image && sleeve.utf8.count <= 256 { candidates.insert(sleeve, at: 0) }
        }
        urls = candidates
        application = app
        envelope = root
    }

    func path(from data: Data) -> String? {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        for candidate in urls {
            guard let raw = entries.first(where: { $0["url"] as? String == candidate })?["external_asset_path"] as? String else { continue }
            let path = raw.hasPrefix("mp:") ? String(raw.dropFirst(3)) : raw
            if path.hasPrefix("external/"), path.count > 9,
               !path.contains(where: { $0.isWhitespace }) { return path }
        }
        return nil
    }

    func replacingImage(path: String) -> String? {
        var root = envelope
        guard var body = root["d"] as? [String: Any],
              var activities = body["activities"] as? [[String: Any]],
              var assets = activities.first?["assets"] as? [String: Any] else { return nil }
        assets["large_image"] = "mp:" + path
        activities[0]["assets"] = assets
        body["activities"] = activities
        root["d"] = body
        guard let data = try? JSONSerialization.data(withJSONObject: root) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
