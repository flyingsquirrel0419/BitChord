import Foundation
import BitChordShared
import CryptoKit
import Observation

@Observable @MainActor
final class StemDownload {
    static let shared = StemDownload()
    private let file = URL.cachesDirectory.appending(path: "stems_scnet_q8.onnx")
    private(set) var busy = false
    private(set) var failed = false
    private(set) var installed = false
    var path: String { file.path }

    private init() { installed = FileManager.default.fileExists(atPath: path) }

    func remove() {
        try? FileManager.default.removeItem(at: file)
        installed = FileManager.default.fileExists(atPath: path)
        failed = installed
    }

    func download() async {
        guard !busy else { return }
        busy = true
        failed = false
        defer { busy = false }
        do {
            try await Self.fetch(to: file)
            installed = true
            PlaybackDebugLog.shared.record("Karaoke stem model installed")
        } catch {
            failed = true
            PlaybackDebugLog.shared.record("Karaoke stem download or validation failed")
        }
    }

    private nonisolated static func fetch(to file: URL) async throws {
        let url = URL(string: "https://github.com/TeamBitChord/BitChord/releases/download/v1.12/model_stems_scnet_q8.onnx")!
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (part, response) = try await session.download(from: url)
        let data = try Data(contentsOf: part, options: .mappedIfSafe)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count == 26_844_182,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() ==
                "2b7ea1b451dc18a4c51d25ffbd4e4b3d4570bd9a1798425ba421f05b29abede5" else {
            throw URLError(.cannotDecodeContentData)
        }
        try data.write(to: file, options: .atomic)
    }
}

private actor KaraokeWorker {
    static let shared = KaraokeWorker()

    func prepare(job: KaraokeJob, source: String, model: String, index: Int, four: Bool) -> KaraokeStem? {
        job.prepareWindow(source: source, modelPath: model, start: Double(index) * 7.3, four: four)
    }
}

extension PlaybackController {
    var karaokeBypassed: Bool {
        followsRoom || dolbyRenderer != nil || outputDevice.bitPerfectActive || nerd?.channels == 1
    }

    func setKaraokeEnabled(_ enabled: Bool, requeue: Bool = true) {
        guard enabled != karaokeEnabled else { return }
        karaokeEnabled = enabled
        karaokeCooling = false
        clearKaraoke()
        if enabled {
            try? engine.cancelAutomixProcessing()
            updateVocalReduction(KaraokePolicy.initialReduction(vocalReduction, four: fourParts, backing: backingLevels))
        }
        updateCrossfade(seconds: Int(PlatformSettings.shared.getInt(key: "crossfade_seconds", default: 0)))
        syncSkipMixEnabled()
        if requeue { syncEngineQueueNext(force: true) }
        if started { applyVocalReduction() }
        if enabled { refreshKaraoke() }
    }

    func selectStemMode(_ four: Bool, limited: Bool = false) {
        clearKaraoke()
        fourParts = four
        karaokeLimited = limited
        if karaokeEnabled && (four ? !StemDownload.shared.installed : !AutomixModelStore.shared.status(of: .vocals).isInstalled) {
            setKaraokeEnabled(false)
        } else if karaokeEnabled {
            applyVocalReduction()
            refreshKaraoke()
        }
    }

    func updateBacking(_ index: Int, level: Double) {
        backingLevels[index] = level
        PlatformSettings.shared.putFloat(key: "karaoke_" + ["drums","bass","other"][index], value: Float(level))
        applyVocalReduction(logChange: false)
    }

    func clearKaraoke() {
        karaokeJob?.cancel()
        karaokeJob = nil
        karaokeRanges.removeAll()
        karaokeBusy = false
        karaokeFailed = false
        if fourParts { karaokeLimited = false }
        karaokeReady = false
        karaokeRetries = 0
        karaokeRetryAfter = .distantPast
        if started { try? engine.clearKaraokeWindows() }
    }

    var karaokeTooHot: Bool {
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical: return true
        default: return false
        }
    }

    func refreshKaraoke() {
        guard karaokeEnabled else { return }
        let phase = KaraokePolicy.state(enabled: karaokeEnabled,
                                        available: !karaokeBypassed && state != .stopped,
                                        hot: karaokeTooHot)
        let cooling = phase == .cooling
        if cooling != karaokeCooling {
            karaokeCooling = cooling
            debugLog.record(cooling ? "Karaoke thermal hold" : "Karaoke thermal hold ended")
        }
        guard phase == .prepare else {
            if karaokeJob != nil { clearKaraoke() }
            return
        }
        guard let source = loadedSourcePath, source.hasPrefix("/"),
              let id = current?.id, engineLoadedId == id, position.isFinite,
              state == .playing || state == .paused else { return }
        let model = fourParts ? StemDownload.shared.path : AutomixModelStore.shared.installedPath(.vocals)
        guard let model else {
            if karaokeJob != nil { clearKaraoke() }
            return
        }
        let now = max(0, position)
        karaokeReady = karaokeRanges.contains { Double($0.0) * 7.3 <= now && now < $0.1 }
        guard !karaokeBusy, !karaokeFailed, Date() >= karaokeRetryAfter else { return }
        let first = Int(now / 7.3)
        guard let index = (first...(first + 2)).first(where: { i in
            (duration <= 0 || Double(i) * 7.3 < duration - 0.05) &&
            !karaokeRanges.contains(where: { $0.0 == i })
        }) else { return }

        if karaokeJob == nil { applyVocalReduction(logChange: false) }
        let job = karaokeJob ?? KaraokeJob()
        karaokeJob = job
        karaokeBusy = true
        let four = fourParts
        Task(priority: .utility) { [weak self] in
            let began = ProcessInfo.processInfo.systemUptime
            let result = await KaraokeWorker.shared.prepare(job: job, source: source, model: model, index: index, four: four)
            guard let self, self.karaokeJob === job else { return }
            self.karaokeBusy = false
            guard self.current?.id == id, self.loadedSourcePath == source, self.karaokeEnabled,
                  !self.karaokeBypassed, !self.karaokeTooHot else { return }
            let elapsed = ProcessInfo.processInfo.systemUptime - began
            let firstNeeded = Int(max(0, self.position) / 7.3)
            if four && (result == nil || elapsed * self.playbackRate > 6.5) {
                if AutomixModelStore.shared.installedPath(.vocals) != nil {
                    self.debugLog.record("Karaoke falling back to vocals")
                    self.selectStemMode(false, limited: true)
                } else {
                    self.karaokeFailed = true
                    self.karaokeLimited = true
                    self.debugLog.record("Karaoke stopped preparing because vocal fallback is unavailable")
                }
                return
            }
            guard (firstNeeded...(firstNeeded+2)).contains(index) else { return }
            guard let result else {
                self.karaokeRetries += 1
                self.karaokeFailed = self.karaokeRetries >= 4
                self.karaokeRetryAfter = Date().addingTimeInterval(2)
                if self.debugLog.developerEnabled {
                    self.debugLog.record("Karaoke window unavailable attempt=\(self.karaokeRetries) stopped=\(self.karaokeFailed)")
                }
                return
            }
            do {
                try self.engine.attachKaraoke(stem: result)
                if self.karaokeRanges.count == 3 { self.karaokeRanges.removeFirst() }
                self.karaokeRanges.append((index, result.endTime()))
                if self.karaokeRetries > 0 || self.karaokeRanges.count == 1, self.debugLog.developerEnabled {
                    self.debugLog.record("Karaoke ready elapsed_s=\(elapsed) retries=\(self.karaokeRetries)")
                }
                self.karaokeRetries = 0
                self.refreshKaraoke()
            } catch {
                self.karaokeFailed = true
                self.debugLog.record("Karaoke mix rejected")
            }
        }
    }
}
