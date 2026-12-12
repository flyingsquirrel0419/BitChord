import Foundation
#if os(iOS)
import AVFoundation
import UIKit
import CryptoKit

/// Prepares a local 3:4 movie and a matching first-frame preview for Now Playing.
/// Canvas providers commonly return portrait video, which the system ignores
/// when it is advertised as square or 3:4 without actually matching that ratio.
actor AnimatedArtworkAssets {
    static let shared = AnimatedArtworkAssets()
    private var pending: [String: Task<URL?, Never>] = [:]

    /// A short, seamless motion version of the actual sleeve for recordings
    /// without a publisher-supplied Canvas. It uses the same local-file path as
    /// a real Canvas, so the system can request it on the lock screen.
    func preparedCoverMotion(for data: Data, id: String, square: Bool) async -> URL? {
        let shape = square ? "square" : "tall"
        let identity = id + SHA256.hash(data: data).description
        let output = DiskCache.cachesSubfolder("canvas-now-playing").appendingPathComponent(
            "\(DiskCache.hashName(identity))-cover-now-playing-\(shape).mp4"
        )
        if let pending = pending[output.path] { return await pending.value }
        if FileManager.default.fileExists(atPath: output.path) {
            DiskCache.allowLockedPlayback(output)
            DiskCache.touch(output)
            return output
        }
        let key = output.path
        let task = Task.detached(priority: .utility) { Self.writeCoverMotion(data: data, to: output, square: square) }
        pending[key] = task
        let result = await task.value
        pending[key] = nil
        if let result {
            DiskCache.trimFolder(result.deletingLastPathComponent(), limitBytes: 100 * 1024 * 1024,
                                 keepingPrefix: result.deletingPathExtension().lastPathComponent)
        }
        return result
    }

    private nonisolated static func writeCoverMotion(data: Data, to output: URL, square: Bool) -> URL? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let width = 540, height = square ? 540 : 720, fps: Int32 = 15, frames = 90
        do {
            let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_000_000]
            ])
            input.expectsMediaDataInRealTime = false
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
            guard writer.canAdd(input) else { return nil }
            writer.add(input)
            guard writer.startWriting() else { return nil }
            writer.startSession(atSourceTime: .zero)
            let deadline = ProcessInfo.processInfo.systemUptime + 10
            var appended = 0
            for frame in 0..<frames {
                while !input.isReadyForMoreMediaData && writer.status == .writing && ProcessInfo.processInfo.systemUptime < deadline {
                    Thread.sleep(forTimeInterval: 0.005)
                }
                guard writer.status == .writing, input.isReadyForMoreMediaData else { break }
                var buffer: CVPixelBuffer?
                guard let pool = adaptor.pixelBufferPool,
                      CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                      let buffer else { break }
                CVPixelBufferLockBaseAddress(buffer, [])
                let context = CGContext(
                    data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
                )
                if let context {
                    context.setFillColor(UIColor.black.cgColor)
                    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                    let phase = Double(frame) / Double(frames)
                    let zoom = 1.02 + 0.04 * (1 - cos(phase * 2 * .pi)) / 2
                    let scale = max(Double(width) / Double(image.width), Double(height) / Double(image.height)) * zoom
                    let w = Double(image.width) * scale, h = Double(image.height) * scale
                    context.draw(image, in: CGRect(x: (Double(width) - w) / 2,
                                                   y: (Double(height) - h) / 2, width: w, height: h))
                }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                guard context != nil,
                      adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: fps)) else { break }
                appended += 1
            }
            input.markAsFinished()
            let done = DispatchSemaphore(value: 0)
            writer.finishWriting { done.signal() }
            done.wait()
            guard writer.status == .completed, appended == frames else {
                try? FileManager.default.removeItem(at: output)
                return nil
            }
            DiskCache.allowLockedPlayback(output)
            DiskCache.touch(output)
            return output
        } catch {
            try? FileManager.default.removeItem(at: output)
            return nil
        }
    }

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
            DiskCache.touch(output)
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
        DiskCache.trimFolder(output.deletingLastPathComponent(), limitBytes: 100 * 1024 * 1024, keepingPrefix: output.deletingPathExtension().lastPathComponent)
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
