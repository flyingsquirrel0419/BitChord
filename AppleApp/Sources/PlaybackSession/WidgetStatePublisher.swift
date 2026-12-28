#if os(iOS)
import Foundation
import Observation
import WidgetKit
import ImageIO
import UIKit

@MainActor
final class WidgetStatePublisher {
    private let writer = DispatchQueue(label: "app.bitchord.widget", qos: .utility)
    private var previous: MediaWidgetSnapshot?
    private var initialized = false

    private func upcoming(_ player: PlaybackController) -> [String] {
        guard player.repeatMode != .one else { return player.current.map { [$0.title] } ?? [] }
        var index = player.playingIndex
        var titles: [String] = []
        while titles.count < 3, let next = player.nextPlayableIndex(after: index) {
            titles.append(player.queue[next].title)
            index = next
        }
        if titles.isEmpty, let next = player.upNextEntry { titles.append(next.title) }
        return titles
    }

    // Follow the actual player, including manual pause/resume, handoffs, queue
    // edits and late cover changes. Position updates do not trigger a write.
    func observe(_ player: PlaybackController) {
        let value = withObservationTracking {
            player.current.map {
                MediaWidgetSnapshot(title: $0.title, artist: $0.artist, playing: player.isPlaying,
                                    canNext: player.canPlayNext, canPrevious: player.canPlayPrevious,
                                    artwork: $0.artworkData, upcoming: self.upcoming(player))
            }
        } onChange: { [weak self, weak player] in
            Task { @MainActor in
                guard let self, let player else { return }
                self.observe(player)
            }
        }
        guard !initialized || previous != value else { return }
        initialized = true
        previous = value
        writer.async { [weak self] in
            guard let url = MediaWidgetSnapshot.file() else {
                PlaybackDebugLog.shared.record("widget shared container unavailable")
                return
            }
            do {
                if var snapshot = value {
                    snapshot.artwork = snapshot.artwork.flatMap(Self.thumbnail)
                    try snapshot.write(url)
                } else if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
                WidgetCenter.shared.reloadTimelines(ofKind: MediaWidgetSnapshot.kind)
                WidgetCenter.shared.reloadTimelines(ofKind: MediaWidgetSnapshot.coverKind)
                WidgetCenter.shared.reloadTimelines(ofKind: MediaWidgetSnapshot.controlsKind)
                #if os(iOS)
                WidgetCenter.shared.reloadTimelines(ofKind: MediaWidgetSnapshot.lockKind)
                #endif
                PlaybackDebugLog.shared.record("widget snapshot published")
            } catch {
                PlaybackDebugLog.shared.record("widget snapshot failed errorNumber=\((error as NSError).code)")
                Task { @MainActor in self?.initialized = false }
            }
        }
    }

    nonisolated private static func thumbnail(_ bytes: Data) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 192
        ]
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.82)
    }
}
#endif
