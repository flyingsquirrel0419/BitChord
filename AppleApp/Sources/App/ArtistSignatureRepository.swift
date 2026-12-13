import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct ArtistSignatureRequest: Equatable, Sendable {
    let browseID: String
    let name: String
    let endpoint: String

    init?(browseID: String, loadedArtistTitle: String?, initialTitle: String, enabled: Bool, endpoint: String) {
        guard enabled, let loadedArtistTitle else { return nil }
        let title = loadedArtistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        self.browseID = browseID
        let name = (title.isEmpty ? initialTitle : title).trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = [" - Topic", " - 주제", " - トピック"].first { name.hasSuffix($0) }
        self.name = String(name.dropLast(suffix?.count ?? 0))
        self.endpoint = endpoint
    }
}

struct ArtistSignature: Equatable, Sendable {
    let artistName: String
    let imageURL: URL
    let isSVG: Bool
    var isLogo = false
}

enum ArtistSignatureLookupResult: Equatable, Sendable {
    case found(ArtistSignature)
    case notFound
    case failed
}

/// Finds a Commons signature file by artist name. A configured URL may point at
/// a Wikimedia-compatible API endpoint; blank uses Commons' public API.
actor ArtistSignatureRepository {
    static let shared = ArtistSignatureRepository()
    static let defaultEndpoint = "https://commons.wikimedia.org/w/api.php"
    private static let cacheLimit = 64

    private var cache: [String: ArtistSignatureLookupResult] = [:]
    private var recency: [String] = []

    func signature(for artistName: String, endpointOverride: String, report: @Sendable (String) -> Void = { _ in }) async -> ArtistSignatureLookupResult {
        let name = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let url = Self.requestURL(artistName: name, endpointOverride: endpointOverride) else { return .notFound }
        let key = "\(url.absoluteString)|\(name.lowercased())"
        if let cached = cache[key] {
            recency.removeAll { $0 == key }
            recency.append(key)
            return cached
        }

        // Direct filename lookups also work when the search service is unavailable.
        let direct = Self.directURL(from: url, name: name)
        var logo: ArtistSignature?
        var result = ArtistSignatureLookupResult.notFound
        if let direct {
            result = await fetch(direct, name: name, allowLogo: true, report: report)
            if case .found(let mark) = result, mark.isLogo {
                logo = mark
                result = .notFound
            }
        }
        if result == .notFound || result == .failed {
            result = await fetch(url, name: name, report: report)
        }
        if result == .notFound, !Task.isCancelled,
           let alternate = Self.requestURL(artistName: name, endpointOverride: endpointOverride, autograph: true) {
            result = await fetch(alternate, name: name, report: report)
        }
        if let logo, !Task.isCancelled {
            if result == .failed { return .found(logo) }
            if result == .notFound { result = .found(logo) }
        }
        guard result != .failed, !Task.isCancelled else { return .failed }
        recency.removeAll { $0 == key }
        cache[key] = result
        recency.append(key)
        if recency.count > Self.cacheLimit {
            cache.removeValue(forKey: recency.removeFirst())
        }
        return result
    }

    func imageData(for signature: ArtistSignature) async -> Data? {
        let url = signature.imageURL
        guard let host = url.host, (retryAfter[host] ?? .distantPast) <= Date() else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("BitChord/1.0 (https://github.com/flyingsquirrel0419/BitChord)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 429 {
            retryAfter[host] = Date().addingTimeInterval(max(1, Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30))
        }
        guard http.statusCode == 200, !data.isEmpty, data.count <= 8_000_000 else { return nil }
        return data
    }

    private var retryAfter: [String: Date] = [:]

    static func directURL(from url: URL, name: String) -> URL? {
        guard !name.contains("|"), !name.contains("#"),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var items = (parts.queryItems ?? []).filter { !["generator", "gsrsearch", "gsrnamespace", "gsrlimit", "titles"].contains($0.name) }
        let titles = ["signature", "Signature", "Autograph", "Logo", "logo"].flatMap { kind in
            ["svg", "png"].map { ext in "File:\(name) \(kind).\(ext)" }
        }
        items.append(URLQueryItem(name: "titles", value: titles.joined(separator: "|")))
        parts.queryItems = items
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }

    private func fetch(_ url: URL, name: String, allowLogo: Bool = false, report: @Sendable (String) -> Void) async -> ArtistSignatureLookupResult {
        let host = url.host ?? ""
        guard !Task.isCancelled, (retryAfter[host] ?? .distantPast) <= Date() else { return .failed }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("BitChord/1.0 (https://github.com/flyingsquirrel0419/BitChord)", forHTTPHeaderField: "User-Agent")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            if !Task.isCancelled { report("network code=\((error as NSError).code)") }
            return .failed
        }
        guard let http = response as? HTTPURLResponse else { return .failed }
        if http.statusCode == 429 {
            let delay = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30
            retryAfter[host] = Date().addingTimeInterval(max(1, delay))
        }
        guard http.statusCode == 200 else {
            report("HTTP \(http.statusCode)")
            return .failed
        }
        let result = Self.parseResponse(data, requestedArtist: name, allowLogo: allowLogo)
        if result == .failed { report("invalid or error response") }
        return result
    }

    static func requestURL(artistName: String, endpointOverride: String, autograph: Bool = false) -> URL? {
        let raw = endpointOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: raw.isEmpty ? defaultEndpoint : raw),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              components.host != nil else { return nil }
        var query = components.queryItems ?? []
        let phrase = artistName.replacingOccurrences(of: "\"", with: " ")
        let keyword = autograph ? "autograph" : "signature"
        let values = [
            "action": "query",
            "generator": "search",
            "gsrsearch": "intitle:\"\(phrase)\" intitle:\(keyword)",
            "gsrnamespace": "6",
            "gsrlimit": "10",
            "prop": "imageinfo",
            "iiprop": "url|mime",
            "iiurlwidth": "1600",
            "format": "json",
            "origin": "*",
        ]
        for (name, value) in values.sorted(by: { $0.key < $1.key }) {
            query.removeAll { $0.name == name }
            query.append(URLQueryItem(name: name, value: value))
        }
        components.queryItems = query
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        components.percentEncodedQuery = query.map { item in
            let encodedName = item.name.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
            let encodedValue = (item.value ?? "").addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
            return "\(encodedName)=\(encodedValue)"
        }.joined(separator: "&")
        return components.url
    }

    static func parseResponse(_ data: Data, requestedArtist: String, allowLogo: Bool = false) -> ArtistSignatureLookupResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["error"] == nil else { return .failed }
        guard let query = root["query"] as? [String: Any] else {
            return root["batchcomplete"] != nil ? .notFound : .failed
        }
        guard let pages = query["pages"] as? [String: [String: Any]] else { return .notFound }
        let artist = normalize(requestedArtist)
        guard !artist.isEmpty else { return .notFound }
        let candidates: [(score: Int, signature: ArtistSignature)] = pages.values.compactMap { page in
            guard let title = page["title"] as? String,
                  title.lowercased().hasSuffix(".svg") || title.lowercased().hasSuffix(".png") || title.lowercased().hasSuffix(".jpg") || title.lowercased().hasSuffix(".jpeg"),
                  let imageInfo = (page["imageinfo"] as? [[String: Any]])?.first,
                  let rawURL = (imageInfo["thumburl"] as? String) ??
                    (title.lowercased().hasSuffix(".svg") ? nil : imageInfo["url"] as? String),
                  let imageURL = URL(string: rawURL),
                  ["http", "https"].contains(imageURL.scheme?.lowercased() ?? "") else { return nil }
            let filename = String(title.split(separator: ":", maxSplits: 1).last ?? "")
            let searchableTitle = normalize((filename as NSString).deletingPathExtension)
            let words = searchableTitle.split(separator: " ")
            let logo = allowLogo && searchableTitle == artist + " logo"
            guard logo || words.contains("signature") || words.contains("autograph") else { return nil }
            // A short name such as Jin must not match Park Jinyoung or Choi Jin-sil.
            let owner = words.filter {
                !["signature", "autograph", "transparent", "of", "vector", "cropped"].contains(String($0))
                    && !(Int($0).map { (1800...2100).contains($0) } ?? false)
            }
            let exact = words.filter { !["signature", "autograph"].contains(String($0)) }.joined()
            let key = artist.replacingOccurrences(of: " ", with: "")
            guard logo || exact == key || owner.joined() == key else { return nil }
            let mime = (imageInfo["mime"] as? String)?.lowercased() ?? ""
            let svg = mime == "image/svg+xml" || title.lowercased().hasSuffix(".svg")
            let score = (logo ? -200 : 0) + (svg ? 100 : 0) + (searchableTitle.contains("signature") ? 10 : 0)
            return (score, ArtistSignature(artistName: requestedArtist, imageURL: imageURL, isSVG: svg, isLogo: logo))
        }
        guard let best = candidates.max(by: { $0.score < $1.score })?.signature else { return .notFound }
        return .found(best)
    }

    private static func normalize(_ value: String) -> String {
        value.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX")).lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .filter { $0.isLetter || $0.isNumber || $0.isWhitespace }
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
