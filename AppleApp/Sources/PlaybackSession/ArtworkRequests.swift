import Foundation

/// The image cache keeps at most this many pixels on the longest side.
enum PlaybackArtwork {
    static let pixels = 1200

    static func url(_ raw: String) -> String {
        if LocalArtwork.isReference(raw) { return LocalArtwork.sizedReference(raw, pixels: pixels) }
        if let source = URL(string: raw), source.scheme == "https", let host = source.host {
            if ["i.ytimg.com", "img.youtube.com"].contains(host),
               source.query == nil, source.path.hasPrefix("/vi/"),
               ["default.jpg", "mqdefault.jpg", "hqdefault.jpg", "sddefault.jpg"].contains(source.lastPathComponent) {
                return source.deletingLastPathComponent().appendingPathComponent("maxresdefault.jpg").absoluteString
            }
            if ["lh3.googleusercontent.com", "lh3.ggpht.com", "yt3.ggpht.com"].contains(host),
               let size = raw.range(of: #"=s[0-9]+(?=-|$)"#, options: .regularExpression) {
                return raw.replacingCharacters(in: size, with: "=s\(pixels)")
            }
        }
        guard OfflineArtworkStore.requestedPixels(raw) > 0 else { return raw }
        return raw.replacingOccurrences(of: #"w\d+-h\d+"#, with: "w\(pixels)-h\(pixels)", options: .regularExpression)
    }

    static func best(_ current: Data?, _ candidate: Data?) -> Data? {
        guard let candidate else { return current }
        guard let current else { return candidate }
        if current == candidate { return current }
        return (OfflineArtworkStore.pixels(candidate) ?? 0) >= (OfflineArtworkStore.pixels(current) ?? 0)
            ? candidate : current
    }

    static func needsFetch(_ data: Data?, url: String) -> Bool {
        needsFetch(size: data.flatMap(OfflineArtworkStore.pixels), url: url)
    }

    static func needsFetch(size: Int?, url: String) -> Bool {
        guard let size else { return true }
        if LocalArtwork.isReference(url) { return size < 1024 }
        return size < pixels && (OfflineArtworkStore.requestedPixels(url) > 0 || Self.url(url) != url)
    }

    /// Preserve the requested crop and avoid a 720p ceiling on larger sources.
    static func movieSize(source: CGSize, square: Bool) -> CGSize {
        let ratio: CGFloat = square ? 1 : 4.0 / 3.0
        let available = min(source.width, source.height / ratio)
        // Multiples of six give even dimensions for both square and 3:4 exports.
        let width = min(1080, max(720, floor(available / 6) * 6))
        return CGSize(width: width, height: square ? width : width / 3 * 4)
    }
}

/// Disk storage is shared across sizes. Only coalesce equivalent requests.
actor ArtworkRequests {
    static let shared = ArtworkRequests()
    private let store: OfflineArtworkStore
    private let fetch: @Sendable (String, [String: String]) async -> Data?
    private var flights: [String: Task<Data?, Never>] = [:]
    init(store: OfflineArtworkStore = .shared, fetch: @escaping @Sendable (String, [String: String]) async -> Data? = { url, headers in
        guard let endpoint = URL(string: url) else { return nil }
        var request = URLRequest(url: endpoint); request.timeoutInterval = 15
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        return try? await GuardedHTTP.shared.data(for: request)
    }) { self.store = store; self.fetch = fetch }
    /// A high-resolution video still may not exist. Keep the original URL
    /// usable on a cold cache and when only the old URL is available offline.
    func cover(original: String, headers: [String: String]) async -> Data? {
        let sized = PlaybackArtwork.url(original)
        if let image = await data(url: sized, headers: headers) { return image }
        guard sized != original, !Task.isCancelled else { return nil }
        return await data(url: original, headers: headers)
    }

    func data(url: String, headers: [String: String]) async -> Data? {
        // An in-flight list thumbnail must never satisfy a lock-screen request.
        let key = OfflineArtworkStore.key(url: url, headers: headers) + "|\(OfflineArtworkStore.requestedPixels(url))"
        if let task = flights[key] { return await task.value }
        let task = Task<Data?, Never> { [store, fetch] in
            if LocalArtwork.isReference(url) { return await LocalArtwork.shared.data(for: url) }
            if let saved = await store.cachedData(url: url, headers: headers) { return saved }
            // Offline, or the CDN refused: a smaller saved cover beats none.
            guard let data = await fetch(url, headers),
                  let image = await store.cache(data: data, url: url, headers: headers) else {
                return await store.cachedData(url: url, headers: headers, acceptSmaller: true)
            }
            return image
        }
        flights[key] = task
        let data = await task.value
        flights[key] = nil
        return data
    }
}

/// MediaSession may ask for the same art repeatedly across play/pause and
/// animated-art updates. Parse the embedded dimensions off-main once per revision.
actor CoverDimensions {
    nonisolated let data: Data?
    private lazy var measured = data.flatMap(OfflineArtworkStore.pixels)

    init(data: Data?) { self.data = data }

    func pixels() -> Int? { measured }
}
