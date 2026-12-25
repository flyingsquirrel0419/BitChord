#if os(iOS)
import BitChordShared
import CoreHaptics
import MediaAccessibility
import Observation
import UIKit

@MainActor @Observable
final class PlaybackMusicHaptics: NSObject {
    let supported = UIDevice.current.userInterfaceIdiom == .phone &&
        CHHapticEngine.capabilitiesForHardware().supportsHaptics
    var appleEnabled = UserDefaults.standard.bool(forKey: "music_haptics_apple") {
        didSet {
            UserDefaults.standard.set(appleEnabled, forKey: "music_haptics_apple")
            refresh()
        }
    }
    var beatsEnabled = UserDefaults.standard.bool(forKey: "music_haptics_beats") {
        didSet {
            UserDefaults.standard.set(beatsEnabled, forKey: "music_haptics_beats")
            resetBeats()
        }
    }
    private(set) var active = false
    private(set) var applePlaying = false
    private(set) var available: Bool?
    private(set) var checking = false
    private(set) var code: String?
    private(set) var trackID: String?
    private(set) var grid: PlaybackBeatGrid?
    private(set) var running = false
    private(set) var failed = false
    var localCode: ((String) -> String?)?
    var videoID: ((String) -> String?)?
    var publish: ((String, String?) -> Void)?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var observer: NSCopying?
    @ObservationIgnored private var path: String?
    @ObservationIgnored private var probe: Task<Void, Never>?
    @ObservationIgnored private var nextProbe: TimeInterval = 0
    @ObservationIgnored private var engine: CHHapticEngine?
    @ObservationIgnored private var player: CHHapticPatternPlayer?
    @ObservationIgnored private var scheduled = -1
    @ObservationIgnored private var previous: Double?

    override init() {
        super.init()
        guard supported else { return }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(systemChanged), name: MAMusicHapticsManager.activeStatusDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(systemChanged), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(suspend), name: UIApplication.willResignActiveNotification, object: nil)
        active = MAMusicHapticsManager.shared.isActive
    }

    deinit {
        probe?.cancel()
        if let observer { MAMusicHapticsManager.shared.removeStatusObserver(observer) }
        engine?.stop(completionHandler: nil)
    }

    @objc nonisolated private func systemChanged() {
        Task { @MainActor [weak self] in self?.updateSystemStatus() }
    }

    private func updateSystemStatus() {
        let enabled = MAMusicHapticsManager.shared.isActive
        if enabled != active || available == false {
            active = enabled
            if !enabled { resetBeats() }
            refresh()
        }
    }

    func select(_ id: String?) {
        guard id != trackID else { return }
        trackID = id
        resetBeats()
        refresh(publishChange: false)
    }

    private func knownCode() -> String? {
        guard supported, appleEnabled, active, let trackID else { return nil }
        if let local = MusicHapticsPolicy.recordingCode(localCode?(trackID)) { return local }
        guard let video = videoID?(trackID) else { return nil }
        return MusicHapticsPolicy.recordingCode(LyricsBridge.shared.knownRecordingCode(videoId: video))
    }

    func recordingMatched(for id: String) {
        if trackID == id, knownCode() != code { refresh() }
    }

    private func refresh(publishChange: Bool = true) {
        revision &+= 1
        let request = revision
        guard supported else { return }
        let manager = MAMusicHapticsManager.shared
        if let observer { manager.removeStatusObserver(observer) }
        observer = nil
        available = nil
        checking = false
        applePlaying = false
        code = knownCode()
        guard let trackID else { return }
        if publishChange { publish?(trackID, code) }
        guard let code else { return }
        suspend()
        checking = true
        observer = manager.addStatusObserver { [weak self] recording, playing in
            Task { @MainActor in
                guard let self, self.revision == request, recording == code else { return }
                self.applePlaying = playing
                if playing { self.suspend() }
            }
        }
        let start = PlaybackDebugLog.beginTiming()
        manager.checkHapticTrackAvailabilityForMedia(matchingCode: code) { [weak self] result in
            Task { @MainActor in
                guard let self, self.revision == request else { return }
                PlaybackDebugLog.finish(start, "music haptics availability")
                PlaybackDebugLog.shared.record("music haptics available=\(result)")
                self.checking = false
                self.available = result
            }
        }
    }

    private func resetBeats() {
        suspend()
        path = nil
        grid = nil
        failed = false
        nextProbe = 0
    }

    @objc func suspend() {
        probe?.cancel()
        probe = nil
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
        engine?.stop(completionHandler: nil)
        engine = nil
        running = false
        scheduled = -1
        previous = nil
    }

    // Driven only by the existing playback clock. No timer or background assertion.
    func tick(id: String?, source: String?, position: Double, rate: Double) {
        guard beatsEnabled, supported else { return }
        guard let id, id == trackID, let source, source.hasPrefix("/") || source.hasPrefix("file://"),
              MusicHapticsPolicy.useBeats(systemActive: active && MAMusicHapticsManager.shared.isActive, enabled: beatsEnabled, foreground: UIApplication.shared.applicationState == .active,
                                           checking: checking, available: available, applePlaying: applePlaying) else {
            if engine != nil || probe != nil { suspend() }
            return
        }
        if path != source { resetBeats(); path = source }
        guard !failed else { return }
        guard let grid else {
            let now = ProcessInfo.processInfo.systemUptime
            guard probe == nil, now >= nextProbe else { return }
            nextProbe = now + 5
            probe = Task { [weak self] in
                let start = PlaybackDebugLog.beginTiming()
                let result = await Task.detached(priority: .utility) {
                    PlaybackBeatGrid(cachedPlaybackBeats(path: source))
                }.value
                guard !Task.isCancelled, let self, self.path == source else { return }
                if result != nil { PlaybackDebugLog.finish(start, "beat haptics cache hit") }
                self.grid = result
                self.probe = nil
            }
            return
        }
        if let previous, position <= previous || position - previous > rate * 0.8 {
            suspend()
        }
        defer { previous = position }
        guard previous != nil else { return }
        if engine == nil { startEngine(); return }
        guard running, let engine, let beat = grid.next(after: position, rate: rate),
              beat.index != scheduled, beat.delay <= 0.32 else { return }
        do {
            let event = CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.48),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.36)
            ], relativeTime: 0)
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            player = try engine.makePlayer(with: pattern)
            try player?.start(atTime: engine.currentTime + beat.delay)
            scheduled = beat.index
        } catch { fail() }
    }

    private func startEngine() {
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            self.engine = engine
            engine.stoppedHandler = { [weak self, weak engine] _ in
                Task { @MainActor in
                    guard let self, let engine, self.engine === engine else { return }
                    self.fail()
                }
            }
            engine.resetHandler = { [weak self, weak engine] in
                Task { @MainActor in
                    guard let self, let engine, self.engine === engine else { return }
                    self.fail()
                }
            }
            engine.start { [weak self, weak engine] error in
                Task { @MainActor in
                    guard let self, let engine, self.engine === engine else { return }
                    if error != nil { self.fail(); return }
                    self.running = true
                    PlaybackDebugLog.shared.record("beat haptics started")
                }
            }
        } catch { fail() }
    }

    private func fail() {
        suspend()
        failed = true
        PlaybackDebugLog.shared.record("beat haptics stopped after engine failure")
    }
}
#endif
