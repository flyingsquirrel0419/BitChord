import Foundation
#if os(iOS)
import AVFoundation
import UIKit

/// Prepares a local 3:4 movie and a matching first-frame preview for Now Playing.
/// Canvas providers commonly return portrait video, which the system ignores
/// when it is advertised as square or 3:4 without actually matching that ratio.
actor AnimatedArtworkAssets {
    static let shared = AnimatedArtworkAssets()
    private var pending: [String: Task<URL?, Never>] = [:]

    func preparedVideo(for source: URL, square: Bool = false) async -> URL? {
        let shape = square ? "square" : "tall"
        if source.isFileURL && source.lastPathComponent.hasSuffix("-now-playing-\(shape).mp4") {
            return source
        }
        let key = "\(source.absoluteString)|\(shape)"
        if let pending = pending[key] { return await pending.value }
        let task = Task { await self.makeVideo(for: source, square: square) }
        pending[key] = task
        let result = await task.value
        pending[key] = nil
        return result
    }

    private func makeVideo(for source: URL, square: Bool) async -> URL? {
        guard let local = await CanvasFileCache.shared.localArtworkVideo(for: source) else {
            PlaybackDebugLog.shared.record("Now Playing animated artwork has no local video")
            return nil
        }
        let shape = square ? "square" : "tall"
        let output = DiskCache.cachesSubfolder("canvas-now-playing").appendingPathComponent(
            "\(DiskCache.hashName(local.absoluteString))-now-playing-\(shape).mp4"
        )
        if FileManager.default.fileExists(atPath: output.path) {
            DiskCache.allowLockedPlayback(output)
            return output
        }
        let asset = AVURLAsset(url: local)
        let tracks = try? await asset.loadTracks(withMediaType: .video)
        guard let track = tracks?.first,
              let size = try? await track.load(.naturalSize),
              let preferred = try? await track.load(.preferredTransform) else {
            PlaybackDebugLog.shared.record("Now Playing animated artwork video track unavailable")
            return nil
        }
        let bounds = CGRect(origin: .zero, size: size).applying(preferred)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let target = square ? CGSize(width: 720, height: 720) : CGSize(width: 720, height: 960)
        let scale = max(target.width / bounds.width, target.height / bounds.height)
        let transform = preferred
            .concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(
                translationX: (target.width - bounds.width * scale) / 2,
                y: (target.height - bounds.height * scale) / 2
            ))
        let instruction = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        instruction.setTransform(transform, at: .zero)
        let sequence = AVMutableVideoCompositionInstruction()
        sequence.timeRange = CMTimeRange(start: .zero, duration: asset.duration)
        sequence.layerInstructions = [instruction]
        let composition = AVMutableVideoComposition()
        composition.instructions = [sequence]
        composition.renderSize = target
        composition.frameDuration = CMTime(value: 1, timescale: 30)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else { return nil }
        export.videoComposition = composition
        export.outputFileType = .mp4
        export.outputURL = output
        let succeeded = await withCheckedContinuation { continuation in
            export.exportAsynchronously {
                continuation.resume(returning: export.status == .completed)
            }
        }
        guard succeeded, FileManager.default.fileExists(atPath: output.path) else {
            PlaybackDebugLog.shared.record("Now Playing animated artwork conversion failed: \(export.error?.localizedDescription ?? "unknown")")
            try? FileManager.default.removeItem(at: output)
            return nil
        }
        DiskCache.allowLockedPlayback(output)
        PlaybackDebugLog.shared.record("Now Playing animated artwork prepared \(square ? "1:1" : "3:4") local video")
        return output
    }

    func previewData(for video: URL) -> Data? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        guard let image = try? generator.copyCGImage(at: .zero, actualTime: nil) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.86)
    }
}
#endif
