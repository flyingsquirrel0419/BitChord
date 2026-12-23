import Foundation

/// Only the controller and an in-flight load retain the temporary alternate.
/// Neither the queue nor the restored session ever points to it.
final class KaraokeAlternate: Sendable {
    let path: String
    init(path: String) { self.path = path }

    deinit {
        let path = path
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.removeItem(atPath: path)
            try? FileManager.default.removeItem(atPath: path + ".loudness.json")
        }
    }
}

private actor KaraokeWorker {
    static let shared = KaraokeWorker()

    // Serialize even when the previous job is finishing a non-interruptible inference.
    func prepare(job: KaraokeJob, source: String, model: String) -> KaraokeAlternate? {
        let folder = FileManager.default.temporaryDirectory
        let url = folder.appendingPathComponent("karaoke-\(UUID().uuidString).wav")
        guard let capacity = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
              capacity > 150_000_000,
              job.prepare(source: source, destination: url.path, modelPath: model) else { return nil }
        return KaraokeAlternate(path: url.path)
    }
}

extension PlaybackController {
    var playingKaraoke: Bool {
        guard let karaokeAlternate else { return false }
        return karaokeAlternate.path == loadedSourcePath
    }

    var canPrepareKaraoke: Bool {
        guard let entry = current, let path = loadedSourcePath, path.hasPrefix("/"),
              !playingKaraoke, engineLoadedId == entry.id,
              dolbyRenderer == nil, duration > 0, duration <= 600 else { return false }
        return vocalReduction == 0 && (state == .playing || state == .paused)
    }

    func clearKaraoke() {
        if let karaokeJob {
            karaokeJob.cancel()
            debugLog.record("AI karaoke preparation cancelled")
        }
        karaokeJob = nil
        karaokeAlternate = nil
        karaokeFailed = false
    }

    func prepareKaraoke() {
        guard canPrepareKaraoke, let entry = current, let source = loadedSourcePath, karaokeJob == nil,
              let model = AutomixModelStore.shared.installedPath(.vocals) else { return }
        let job = KaraokeJob()
        karaokeJob = job
        karaokeFailed = false
        debugLog.record("AI karaoke preparation started")
        let start = debugLog.developerEnabled ? ProcessInfo.processInfo.systemUptime : nil
        let local = (entry.isLocal && source == entry.source)
            || DownloadStore.shared.items.contains { $0.path == source }
        Task(priority: .utility) { [weak self] in
            var complete = local
            if !complete {
                complete = await StreamFileCache.shared.isCompleteForKaraoke(source)
            }
            guard self?.karaokeJob === job else { return }
            let result = complete
                ? await KaraokeWorker.shared.prepare(job: job, source: source, model: model)
                : nil
            guard let self, self.karaokeJob === job else { return }
            self.karaokeJob = nil
            guard self.current?.id == entry.id, self.loadedSourcePath == source else { return }
            self.karaokeAlternate = result
            self.karaokeFailed = result == nil
            if let start {
                self.debugLog.record("AI karaoke ready=\(result != nil) elapsed_s=\(ProcessInfo.processInfo.systemUptime - start)")
            }
        }
    }

    func switchKaraoke(to alternate: KaraokeAlternate?) {
        guard let entry = current, queue.indices.contains(playingIndex),
              queue[playingIndex].id == entry.id, queue[playingIndex].source == entry.source,
              engineLoadedId == entry.id, let ready = karaokeAlternate,
              alternate == nil ? loadedSourcePath == ready.path : (alternate === ready && canPrepareKaraoke)
        else { return }
        debugLog.record("AI karaoke switching alternate=\(alternate != nil)")
        engineLoadedId = nil
        loadCurrent(playingIndex, startAt: position, refreshAutoplay: false, karaoke: alternate)
    }
}
