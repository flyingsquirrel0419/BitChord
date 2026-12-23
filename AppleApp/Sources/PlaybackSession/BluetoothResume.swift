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

    static func isFreshOutput(_ uid: String?, previous: [String]) -> Bool {
        guard let uid, !uid.isEmpty, !previous.isEmpty else { return false }
        return !previous.contains(uid)
    }
}

#if os(iOS)
extension PlaybackController {
    private var canResumeOnConnection: Bool {
        autoResumeBluetooth && !wasInterrupted && !holdAfterLoad
            && loadingGeneration != playGeneration && current != nil && current?.id == engineLoadedId
            && (duration <= 0 || position < duration)
            && sleepDeadline == nil && !sleepAfterTrack
            && !PartyStore.shared.inParty && !DirectListening.shared.active
            && AudioSessionManager.isActive
    }

    func pauseForDisconnectedOutput(eligible: Bool) {
        bluetoothResume = nil
        guard isPlaying || isBuffering || wasInterrupted else { return }
        let remember = eligible && isPlaying && canResumeOnConnection
        pausePlayback()
        if remember, let current {
            bluetoothResume = BluetoothResume(
                entryID: current.id, selection: playGeneration, intent: resumeGeneration, pausedAt: .now
            )
            debugLog.record("Bluetooth resume waiting for a new output")
        }
    }

    func newOutputAvailable(_ uid: String?) {
        guard let pending = bluetoothResume else { return }
        bluetoothResume = nil
        guard let uid, state == .paused,
              pending.permits(entryID: current?.id, selection: playGeneration, intent: resumeGeneration, now: .now),
              validateAutomaticResume(on: uid) else {
            debugLog.record("Bluetooth resume skipped after route or playback change")
            return
        }
        togglePlayPause(recoveringInterruption: false, automaticOutput: uid)
    }

    func validateAutomaticResume(on uid: String) -> Bool {
        canResumeOnConnection && AudioSessionManager.permitsAutomaticResume(on: uid)
    }
}
#endif
