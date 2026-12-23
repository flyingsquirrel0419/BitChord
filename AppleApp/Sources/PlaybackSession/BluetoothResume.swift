enum BluetoothPlaybackMode: String {
    case off, reconnect, connection

    static func restore(saved: String, legacyEnabled: Bool) -> Self {
        if saved.isEmpty { return legacyEnabled ? .reconnect : .off }
        return Self(rawValue: saved) ?? .off
    }

    func allowsPlayback(recentDisconnect: Bool) -> Bool {
        self == .connection || (self == .reconnect && recentDisconnect)
    }
}

/// Only single media outputs can start playback. Wired headphones can arm a reconnect.
struct BluetoothRoute {
    let ids: [String]
    var mediaID: String? = nil
    var headphones = false

    // A known loss followed by an empty route differs from an unknown launch route.
    var confirmedLoss = false

    func prior(_ reported: Self?) -> Self {
        guard let reported, !reported.ids.isEmpty else { return self }
        return reported
    }

    func baseline(for initial: Self, reported: Self?) -> Self {
        // A repeated notification can still carry the original pre-switch route.
        if let uid = initial.mediaID, ids.contains(uid) { return self }
        return prior(reported)
    }

    func isFresh(_ uid: String?) -> Bool {
        guard let uid, !uid.isEmpty, confirmedLoss || !ids.isEmpty else { return false }
        return !ids.contains(uid)
    }

    func lostHeadphones(to current: Self) -> Bool {
        headphones && ids.count == 1 && !current.ids.contains(ids[0])
    }
}

/// The notification can precede the actual route switch. Require two consecutive
/// samples of one fresh output and never follow a second device during settling.
struct BluetoothRouteSettlement {
    let previous: BluetoothRoute
    private var candidate: String?
    private var sampledCandidate = false

    init(previous: BluetoothRoute, initial: BluetoothRoute) {
        self.previous = previous
        if previous.isFresh(initial.mediaID) {
            candidate = initial.mediaID
        }
    }

    enum Result: Equatable { case waiting, rejected, ready(String) }

    mutating func sample(_ route: BluetoothRoute, otherAudio: Bool) -> Result {
        guard !otherAudio else { return .rejected }
        guard let uid = route.mediaID, previous.isFresh(uid) else {
            return candidate == nil ? .waiting : .rejected
        }
        if let candidate, candidate != uid { return .rejected }
        candidate = uid
        if sampledCandidate { return .ready(uid) }
        sampledCandidate = true
        return .waiting
    }
}

/// Only a pause caused by losing an output can authorize one reconnect.
/// Never persist this alongside the restored queue.
struct BluetoothResume {
    let entryID: String
    let selection: UInt64
    let intent: UInt64
    let pausedAt: ContinuousClock.Instant

    func permits(entryID: String?, selection: UInt64, intent: UInt64, now: ContinuousClock.Instant) -> Bool {
        self.entryID == entryID && self.selection == selection && self.intent == intent
            && now < pausedAt.advanced(by: .seconds(300))
    }
}

#if os(iOS)
extension PlaybackController {
    private var canResumeOnConnection: Bool {
        bluetoothPlayback != .off && started && !wasInterrupted && !holdAfterLoad
            && loadingGeneration != playGeneration && current != nil && current?.id == engineLoadedId
            && (duration <= 0 || position < duration)
            && sleepDeadline == nil && !sleepAfterTrack
            && !PartyStore.shared.inParty && !DirectListening.shared.active
            && AudioSessionManager.isActive
    }

    func cancelBluetoothRequest() {
        bluetoothSettleTask?.cancel()
        bluetoothSettleTask = nil
        bluetoothResume = nil
        if pendingBluetoothOutput != nil { pausePlayback() }
    }

    func handleBluetoothRoute(_ change: AudioSessionManager.RouteChange) {
        let route = AudioSessionManager.bluetoothRoute
        let cached = lastBluetoothRoute
        if !route.ids.isEmpty { lastBluetoothRoute = route }
        switch change {
        case .disconnected(let previous):
            let prior = cached.prior(previous)
            pauseForDisconnectedOutput(previous: prior, current: route)
        case .newDevice(let previous):
            scheduleBluetoothPlayback(previous: cached.baseline(for: route, reported: previous), initial: route)
        case .refresh:
            break
        }
        if let autoStartedBluetoothOutput, route.mediaID != autoStartedBluetoothOutput {
            // iOS can move to the speaker with only a configuration change.
            pauseForDisconnectedOutput(previous: cached, current: route)
        }
        if let pendingBluetoothOutput, route.mediaID != pendingBluetoothOutput {
            cancelBluetoothRequest()
        }
    }

    private func pauseForDisconnectedOutput(previous: BluetoothRoute, current route: BluetoothRoute) {
        let lost = previous.lostHeadphones(to: route)
        if lost && route.ids.isEmpty { lastBluetoothRoute = BluetoothRoute(ids: [], confirmedLoss: true) }
        bluetoothSettleTask?.cancel()
        bluetoothSettleTask = nil
        guard isPlaying || isBuffering || wasInterrupted else { return }
        bluetoothResume = nil
        let remember = previous.headphones && isPlaying && canResumeOnConnection
            && bluetoothPlayback == .reconnect && pendingBluetoothOutput == nil
        pausePlayback()
        guard remember, let current else { return }
        let request = BluetoothResume(
            entryID: current.id, selection: playGeneration, intent: resumeGeneration, pausedAt: .now
        )
        if lost {
            bluetoothResume = request
            debugLog.record("Bluetooth resume waiting for a new output")
            return
        }
        // Pause immediately even when the old output is still visible. Only
        // arm the request once we have observed that output actually leave.
        bluetoothSettleTask = Task { @MainActor [weak self] in
            for _ in 1...8 {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                guard let self, !Task.isCancelled, self.state == .paused,
                      request.permits(entryID: self.current?.id, selection: self.playGeneration,
                                      intent: self.resumeGeneration, now: .now) else { return }
                let settled = AudioSessionManager.bluetoothRoute
                guard previous.lostHeadphones(to: settled) else { continue }
                self.lastBluetoothRoute = settled.ids.isEmpty ? BluetoothRoute(ids: [], confirmedLoss: true) : settled
                self.bluetoothResume = request
                self.bluetoothSettleTask = nil
                self.debugLog.record("Bluetooth disconnect confirmed after route change")
                return
            }
            self?.debugLog.record("Bluetooth disconnect unconfirmed after 8 samples")
        }
    }

    private var permitsConnection: Bool {
        let recent = bluetoothResume?.permits(
            entryID: current?.id, selection: playGeneration, intent: resumeGeneration, now: .now
        ) ?? false
        return state == .paused && bluetoothPlayback.allowsPlayback(recentDisconnect: recent)
            && canResumeOnConnection
    }

    private func scheduleBluetoothPlayback(previous: BluetoothRoute, initial: BluetoothRoute) {
        guard permitsConnection, !AudioSessionManager.otherAudioPresent else { return }
        // A duplicate notification with the same route must not replace a real transition.
        if let uid = initial.mediaID, !previous.isFresh(uid), bluetoothSettleTask != nil { return }
        bluetoothSettleTask?.cancel()
        let entryID = current?.id
        let selection = playGeneration
        let intent = resumeGeneration
        let deadline = ContinuousClock.now + .seconds(2)
        bluetoothSettleTask = Task { @MainActor [weak self] in
            defer {
                if !Task.isCancelled { self?.bluetoothSettleTask = nil }
            }
            var settlement = BluetoothRouteSettlement(previous: previous, initial: initial)
            for attempt in 1...12 {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                guard let self, !Task.isCancelled, ContinuousClock.now < deadline,
                      self.playGeneration == selection, self.resumeGeneration == intent,
                      self.current?.id == entryID, self.permitsConnection else { return }
                let route = AudioSessionManager.bluetoothRoute
                if !route.ids.isEmpty { self.lastBluetoothRoute = route }
                switch settlement.sample(route, otherAudio: AudioSessionManager.otherAudioPresent) {
                case .waiting:
                    continue
                case .rejected:
                    self.debugLog.record("Bluetooth playback skipped during route change")
                    return
                case .ready(let uid):
                    guard self.validateAutomaticResume(on: uid) else { continue }
                    self.bluetoothResume = nil
                    self.debugLog.record("Bluetooth output settled samples=\(attempt)")
                    self.togglePlayPause(recoveringInterruption: false, automaticOutput: uid)
                    return
                }
            }
            self?.debugLog.record("Bluetooth output did not settle after 12 samples")
        }
    }

    func validateAutomaticResume(on uid: String) -> Bool {
        canResumeOnConnection && AudioSessionManager.automaticFormat(on: uid) != nil
    }
}
#endif
