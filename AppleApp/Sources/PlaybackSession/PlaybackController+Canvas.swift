import Foundation
import BitChordShared
import os
#if os(iOS)
import UIKit
#if DEBUG
import AVFoundation
#endif
#else
import AppKit
#endif

// Spotify Canvas lookups.
extension PlaybackController {
    /// Re-read the feature/network preferences and run the same lookup used
    /// when a track starts. Settings surfaces call this after changing a
    /// canvas preference.
    func refreshCanvasLookup() {
        guard let current else { return }
        fetchCanvas(for: current)
    }

    func fetchCanvas(for entry: QueueEntry) {
        let titleKey = entry.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let artistKey = entry.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let identity = "\(titleKey)|\(artistKey)"
        if canvasIdentity != identity {
            canvasURL = nil
            canvasFallbackURL = nil
            canvasSquareURL = nil
            canvasBackdropURL = nil
            canvasSource = nil
            canvasIdentity = identity
            nowPlaying.updateAnimatedArtwork(for: entry.id, url: nil)
        }
        canvasLookupGeneration &+= 1
        let generation = canvasLookupGeneration
        guard NetworkQuality.shared.canvasAllowed,
              // A catalogue track can have a local downloaded file while
              // retaining its catalogue id. A true library file uses its
              // path as both id and source and has no catalogue lookup.
              !(entry.isLocal && entry.id == entry.source) else {
            PlaybackDebugLog.shared.record("Now Playing animated lookup skipped id=\(entry.id) allowed=\(NetworkQuality.shared.canvasAllowed) local=\(entry.isLocal && entry.id == entry.source)")
            canvasURL = nil
            canvasFallbackURL = nil
            canvasSquareURL = nil
            canvasBackdropURL = nil
            canvasSource = nil
            nowPlaying.updateAnimatedArtwork(for: entry.id, url: nil)
            return
        }
        CanvasBridge.shared.lookup(title: entry.title, artist: entry.artist, album: entry.albumName, callback: CanvasAdapter { [weak self] json in
            Task { @MainActor in
                guard let self, self.canvasLookupGeneration == generation,
                      let active = self.current,
                      active.id == entry.id,
                      active.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == titleKey,
                      active.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == artistKey else { return }
                guard let json, let data = json.data(using: .utf8),
                      let payload = try? JSONDecoder().decode(CanvasPayload.self, from: data),
                      let url = URL(string: payload.url) else {
                    PlaybackDebugLog.shared.record("Now Playing animated lookup found no matching video id=\(entry.id) album=\(entry.albumName != nil)")
                    NSLog("[BitChord] no animated artwork found for '%@' by '%@'", entry.title, entry.artist)
                    return
                }
                PlaybackDebugLog.shared.record("Now Playing animated lookup matched id=\(entry.id) source=\(payload.source) host=\(url.host ?? "local") format=\(url.pathExtension.lowercased())")
                self.canvasURL = url
                self.canvasFallbackURL = payload.fallbackUrl.flatMap(URL.init(string:))
                self.canvasSquareURL = payload.squareUrl.flatMap(URL.init(string:)) ?? url
                self.canvasBackdropURL = payload.backdropUrl.flatMap(URL.init(string:)) ?? url
                self.canvasSource = payload.source
                self.prepareSystemArtwork(for: active.id, source: url,
                                          fallback: self.canvasFallbackURL, generation: generation)
                NSLog("[BitChord] animated artwork source=%@ host=%@ for '%@'",
                      payload.source, url.host ?? "unknown", entry.title)
            }
        })
        if entry.albumName == nil {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard let self, self.canvasLookupGeneration == generation,
                      let latest = self.current, latest.id == entry.id,
                      self.canvasURL == nil, let album = latest.albumName else { return }
                self.canvasLookupGeneration &+= 1
                let retryGeneration = self.canvasLookupGeneration
                CanvasBridge.shared.lookup(title: latest.title, artist: latest.artist, album: album, callback: CanvasAdapter { [weak self] json in
                    Task { @MainActor in
                        guard let self, self.canvasLookupGeneration == retryGeneration,
                              self.current?.id == latest.id else { return }
                        guard let json,
                              let data = json.data(using: .utf8),
                              let payload = try? JSONDecoder().decode(CanvasPayload.self, from: data),
                              let url = URL(string: payload.url) else {
                            PlaybackDebugLog.shared.record("Now Playing animated lookup found no matching video id=\(latest.id) album=true")
                            NSLog("[BitChord] no animated artwork found for '%@' by '%@' after album metadata arrived",
                                  latest.title, latest.artist)
                            return
                        }
                        PlaybackDebugLog.shared.record("Now Playing animated lookup matched id=\(latest.id) source=\(payload.source) host=\(url.host ?? "local") format=\(url.pathExtension.lowercased()) album=true")
                        self.canvasURL = url
                        self.canvasFallbackURL = payload.fallbackUrl.flatMap(URL.init(string:))
                        self.canvasSquareURL = payload.squareUrl.flatMap(URL.init(string:)) ?? url
                        self.canvasBackdropURL = payload.backdropUrl.flatMap(URL.init(string:)) ?? url
                        self.canvasSource = payload.source
                        self.prepareSystemArtwork(for: latest.id, source: url,
                                                  fallback: self.canvasFallbackURL, generation: retryGeneration)
                        NSLog("[BitChord] animated artwork source=%@ host=%@ for '%@' after album metadata arrived",
                              payload.source, url.host ?? "unknown", latest.title)
                    }
                })
            }
        }
    }

    private struct CanvasPayload: Codable {
        let url: String
        let source: String
        let fallbackUrl: String?
        let squareUrl: String?
        let backdropUrl: String?
    }

    private func prepareSystemArtwork(for entryID: String, source: URL, fallback: URL?, generation: UInt64) {
#if os(iOS)
        guard #available(iOS 27, *) else { return }
        Task { @MainActor [weak self] in
            for candidate in [source, fallback].compactMap({ $0 }) {
                guard self?.canvasLookupGeneration == generation, self?.current?.id == entryID else { return }
                guard await AnimatedArtworkAssets.shared.preparedVideo(for: candidate) != nil else { continue }
                guard let self, self.canvasLookupGeneration == generation, self.current?.id == entryID else { return }
                // Render both ratios from the original, never a square cropped from the tall export.
                self.nowPlaying.updateAnimatedArtwork(for: entryID, url: candidate)
                PlaybackDebugLog.shared.record("Now Playing Canvas ready format=\(candidate.pathExtension) alternate=\(candidate != source)")
                return
            }
            PlaybackDebugLog.shared.record("Now Playing Canvas unavailable, keeping still artwork")
        }
#endif
    }
}
