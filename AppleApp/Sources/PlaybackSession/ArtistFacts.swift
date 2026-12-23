import Foundation
import BitChordShared

/// Replay only looks up missing local genres, in provider order. Consent is
/// device-local and separate from both scrobbling and exported preferences.
actor ArtistFacts {
    static let shared = ArtistFacts()
    typealias Provider = ReplayGenres.Provider
    typealias Results = [String: [String]]

    nonisolated static var genresEnabled: Bool {
        PlatformSettings.shared.getBoolean(key: "replay_genres", default: true)
    }

    nonisolated static var hasLastFMKey: Bool { !lastFMKey.isEmpty }

    private nonisolated static var lastFMKey: String {
        (PlatformSettings.shared.getSecret(key: "lastfm_api_key") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func allowed(_ source: Provider) -> Bool {
        source.isAllowed(enabled: genresEnabled, consent: UserDefaults.standard.bool(forKey: source.consentKey),
                         hasKey: hasLastFMKey)
    }

    private struct Cache: Codable {
        var known: Results = [:]
        var fetchedAt: [String: Date] = [:]

        func lookup(_ key: String) -> [String]? {
            if let tags = known[key], !tags.isEmpty { return tags }
            guard let date = fetchedAt[key], Date().timeIntervalSince(date) < 14 * 86400 else { return nil }
            return []
        }
    }

    private var caches: [Provider: Cache] = [:]
    private var nextRequest: [Provider: ContinuousClock.Instant] = [:]
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 10
        return URLSession(configuration: config, delegate: GenreRedirectPolicy(), delegateQueue: nil)
    }()

    private func file(_ source: Provider) -> URL {
        // The original file contains Last.fm tags only.
        DiskCache.cachesSubfolder("meta").appendingPathComponent(
            source == .lastFM ? "artist_facts.json" : "artist_facts_musicbrainz.json"
        )
    }

    private func loadCache(_ source: Provider) {
        guard caches[source] == nil else { return }
        var cache = Cache()
        if let data = try? Data(contentsOf: file(source)) {
            if let saved = try? JSONDecoder().decode(Cache.self, from: data) {
                cache = saved
            } else if let legacy = try? JSONDecoder().decode(Results.self, from: data) {
                cache.known = legacy
            }
        }
        caches[source] = cache
    }

    func resolve(artists: [String], tracks: [LocalTrack],
                 publish: @MainActor (Results) -> Void) async {
        guard Self.genresEnabled, !Task.isCancelled else { return }
        let start = PlaybackDebugLog.beginTiming()
        var failures = 0
        var requests = 0
        var dirty = Set<Provider>()
        var results: Results = [:]
        defer {
            for source in dirty {
                if let data = try? JSONEncoder().encode(caches[source]) {
                    try? data.write(to: file(source), options: .atomic)
                }
            }
            PlaybackDebugLog.finish(start, "Replay genres matched=\(results.count) requests=\(requests) failures=\(failures) cancelled=\(Task.isCancelled)")
        }

        let names = artists.prefix(40).filter {
            let key = ReplayGenres.key($0)
            return !key.isEmpty && key != "unknown artist"
        }
        guard !names.isEmpty else { return }
        let wanted = Set(names.map(ReplayGenres.key))
        var local: Results = [:]
        for track in tracks where !track.genre.isEmpty {
            guard !Task.isCancelled else { return }
            guard let artist = ListeningStore.primaryArtist(track.artist) else { continue }
            let key = ReplayGenres.key(artist)
            if wanted.contains(key) { local[key, default: []].append(track.genre) }
        }
        guard !Task.isCancelled, Self.genresEnabled else { return }
        let sources = Provider.allCases.filter(Self.allowed)
        for source in sources { loadCache(source) }
        for name in names {
            let key = ReplayGenres.key(name)
            let tags = ReplayGenres.local(local[key] ?? [])
            if !tags.isEmpty { results[name] = tags }
            for source in sources where results[name] == nil {
                if let cached = caches[source]?.lookup(key), !cached.isEmpty { results[name] = cached }
            }
        }
        guard !Task.isCancelled, sources.allSatisfy(Self.allowed) else { return }
        await publish(results)

        var unavailable = Set<Provider>()
        for name in names where results[name] == nil {
            let key = ReplayGenres.key(name)
            for source in sources where !unavailable.contains(source) {
                guard !Task.isCancelled, Self.genresEnabled else { return }
                if caches[source]?.lookup(key) != nil { continue }
                // Actor reentrancy during sleep must not allow a second
                // Replay window to start requests inside the same interval.
                while let deadline = nextRequest[source], deadline > .now {
                    do { try await Task.sleep(until: deadline, clock: .continuous) }
                    catch { return }
                }
                guard !Task.isCancelled, Self.allowed(source) else { return }
                if let cached = caches[source]?.lookup(key) {
                    if cached.isEmpty { continue }
                    results[name] = cached
                } else {
                    nextRequest[source] = .now.advanced(by: .milliseconds(1500))
                    requests += 1
                    let tags = await fetch(source, artist: name)
                    guard !Task.isCancelled, Self.allowed(source) else { return }
                    guard let tags else {
                        // Do not cache transport errors or continue hammering
                        // a failing service for the remaining artists.
                        failures += 1
                        unavailable.insert(source)
                        continue
                    }
                    caches[source]?.known[key] = tags
                    caches[source]?.fetchedAt[key] = Date()
                    dirty.insert(source)
                    if tags.isEmpty { continue }
                    results[name] = tags
                }
                guard sources.allSatisfy(Self.allowed) else { return }
                await publish(results)
                break
            }
        }
    }

    private func fetch(_ source: Provider, artist: String) async -> [String]? {
        guard let url = source.query(artist: artist, apiKey: source == .lastFM ? Self.lastFMKey : nil)
        else { return nil }
        var request = URLRequest(url: url)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.3.0"
        request.setValue("BitChord/\(version) (https://github.com/flyingsquirrel0419/BitChord)",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return source.genres(in: data, artist: artist)
    }
}

/// Never forward an artist query or API key to a redirect target.
private final class GenreRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
