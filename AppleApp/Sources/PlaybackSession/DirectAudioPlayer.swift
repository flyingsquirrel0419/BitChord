#if os(iOS)
import AVFoundation

/// Guest audio has no file, URL or persistent player queue. Buffer three
/// packets before starting and bound jitter so a stalled route cannot grow RAM.
@MainActor
final class DirectAudioPlayer {
    private let graph = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    private var queued = 0
    private var generation = 0

    init() {
        graph.attach(node)
        graph.connect(node, to: graph.mainMixerNode, format: format)
    }

    func stop() {
        generation &+= 1
        queued = 0
        node.stop()
        graph.stop()
    }

    func append(_ data: Data) throws {
        let frames = 1920
        guard data.count == frames * 8, queued < 10,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channels = buffer.floatChannelData else { return }
        if !graph.isRunning {
            try graph.start()
        }
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for i in 0..<frames {
                channels[0][i] = bytes.loadUnaligned(fromByteOffset: i*8, as: Float.self)
                channels[1][i] = bytes.loadUnaligned(fromByteOffset: i*8+4, as: Float.self)
            }
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        let stamp = generation
        queued += 1
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == stamp else { return }
                self.queued = max(0, self.queued - 1)
                if self.queued == 0 { self.node.pause() }
            }
        }
        if !node.isPlaying && queued >= 3 { node.play() }
    }
}
#endif
