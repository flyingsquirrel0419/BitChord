#if os(iOS)
import AVFoundation

@MainActor
final class DirectAudioPlayer {
    private let graph = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    private var queue = DirectAudioBuffer()
    private var timing = DirectPacketTiming()
    private var generation = 0
    private var invalid = 0
    private var lastDrainReport = -Double.infinity
    var expectingAudio = false {
        didSet {
            guard !expectingAudio else { return }
            timing.resetGap()
            // Drain a short final burst instead of replaying it on resume.
            if queue.queued > 0 && !node.isPlaying && graph.isRunning { node.play() }
        }
    }

    private func report(_ stats: String) {
        PlaybackDebugLog.shared.record("Direct audio rx \(stats) queuedMs=\(queue.queued * 40) targetMs=\(queue.target * 40) drainsTotal=\(queue.drains) dropsTotal=\(queue.drops) invalidTotal=\(invalid)")
    }

    init() {
        graph.attach(node)
        graph.connect(node, to: graph.mainMixerNode, format: format)
    }

    func stop() {
        generation &+= 1
        if PlaybackDebugLog.shared.developerEnabled, let stats = timing.flush() { report(stats) }
        queue = DirectAudioBuffer()
        node.stop()
        graph.stop()
    }

    func append(_ data: Data) throws {
        let frames = 1920
        let stats = PlaybackDebugLog.shared.developerEnabled ? timing.observe(ProcessInfo.processInfo.systemUptime) : nil
        defer { if let stats { report(stats) } }
        guard data.count == frames * 8,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channels = buffer.floatChannelData else { invalid += 1; return }
        if !graph.isRunning {
            try graph.start()
        }
        guard queue.enqueue() else { return }
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for i in 0..<frames {
                channels[0][i] = bytes.loadUnaligned(fromByteOffset: i*8, as: Float.self)
                channels[1][i] = bytes.loadUnaligned(fromByteOffset: i*8+4, as: Float.self)
            }
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        let stamp = generation
        node.scheduleBuffer(buffer, completionCallbackType: .dataRendered) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == stamp else { return }
                self.queue.rendered(expectingAudio: self.expectingAudio)
                if self.queue.queued == 0 {
                    self.node.pause()
                    guard PlaybackDebugLog.shared.developerEnabled else { return }
                    let now = ProcessInfo.processInfo.systemUptime
                    if self.expectingAudio && now - self.lastDrainReport >= 5 {
                        self.lastDrainReport = now
                        self.report("event=empty")
                    }
                }
            }
        }
        if !node.isPlaying && queue.queued >= queue.target { node.play() }
    }
}
#endif
