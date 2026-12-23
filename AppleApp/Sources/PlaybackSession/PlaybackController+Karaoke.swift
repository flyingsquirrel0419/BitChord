import Foundation
import BitChordShared

private actor KaraokeWorker {
    static let shared = KaraokeWorker()

    // Serialize jobs even while cancellation waits for a model window to finish.
    func prepare(job: KaraokeJob, source: String, model: String) -> KaraokeStem? {
        job.prepareStem(source: source, modelPath: model)
    }
}

extension PlaybackController {
    var karaokeBypassed: Bool {
        usesTransparentUSB || dolbyRenderer != nil || outputDevice.bitPerfectActive
    }

    func setKaraokeEnabled(_ enabled: Bool) {
        guard enabled != karaokeEnabled else { return }
        karaokeEnabled = enabled
        PlatformSettings.shared.putBoolean(key: "karaoke_enabled", value: enabled)
        if enabled && vocalReduction == 0 { updateVocalReduction(0.8) }
        else if started { applyVocalReduction() }
        if !enabled { clearKaraoke(keepStem: true) }
        else { refreshKaraoke() }
    }

    func clearKaraoke(keepStem: Bool = false) {
        if let karaokeJob {
            karaokeJob.cancel()
            debugLog.record("AI karaoke preparation cancelled")
        }
        karaokeJob = nil
        if !keepStem { karaokeStem = nil }
        karaokeFailed = false
        karaokeRetryAfter = .distantPast
    }

    private var karaokeTooHot: Bool {
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical: return true
        default: return false
        }
    }

    private var canPrepareKaraoke: Bool {
        karaokeEnabled && vocalReduction > 0 && (state == .playing || state == .paused)
            && current != nil && engineLoadedId == current?.id
            && duration > 0 && duration <= 600 && !karaokeBypassed && !karaokeTooHot
    }

    // Reuse the existing playback timer to notice completed streams and model installs.
    func refreshKaraoke() {
        guard karaokeEnabled, karaokeStem == nil, !karaokeFailed else { return }
        if karaokeJob != nil {
            if karaokeBypassed || state == .stopped || karaokeTooHot {
                clearKaraoke()
                karaokeRetryAfter = Date().addingTimeInterval(5)
            }
            return
        }
        guard Date() >= karaokeRetryAfter, let entry = current,
              let source = loadedSourcePath, source.hasPrefix("/") else { return }
        guard let model = AutomixModelStore.shared.installedPath(.vocals), canPrepareKaraoke else {
            karaokeRetryAfter = Date().addingTimeInterval(3)
            return
        }
        let job = KaraokeJob()
        karaokeJob = job
        let local = (entry.isLocal && source == entry.source)
            || DownloadStore.shared.items.contains { $0.path == source }
        Task(priority: .utility) { [weak self] in
            if !local {
                let complete = await StreamFileCache.shared.isCompleteForKaraoke(source)
                guard let self, self.karaokeJob === job else { return }
                guard complete else {
                    self.karaokeJob = nil
                    self.karaokeRetryAfter = Date().addingTimeInterval(8)
                    return
                }
            }
            guard self?.karaokeJob === job else { return }
            self?.debugLog.record("AI karaoke preparation started")
            let start = self?.debugLog.developerEnabled == true ? ProcessInfo.processInfo.systemUptime : nil
            let result = await KaraokeWorker.shared.prepare(job: job, source: source, model: model)
            guard let self, self.karaokeJob === job else { return }
            self.karaokeJob = nil
            guard self.current?.id == entry.id, self.loadedSourcePath == source,
                  self.canPrepareKaraoke, AutomixModelStore.shared.installedPath(.vocals) == model else { return }
            if let start {
                self.debugLog.record("AI karaoke ready=\(result != nil) elapsed_s=\(ProcessInfo.processInfo.systemUptime - start)")
            }
            guard let result else {
                self.karaokeFailed = true
                self.debugLog.record("AI karaoke unavailable, keeping stereo")
                return
            }
            do {
                try self.engine.attachKaraoke(stem: result)
                self.karaokeStem = result
                self.debugLog.record("AI karaoke mix queued")
            } catch {
                self.karaokeFailed = true
                self.debugLog.record("AI karaoke mix rejected, keeping stereo")
            }
        }
    }
}
