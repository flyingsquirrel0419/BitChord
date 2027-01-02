#if os(iOS)
import ActivityKit
import Observation
import UIKit
import ImageIO
import BitChordShared

/// Cover one submission through acknowledgement or a single retry. Expiration and
/// normal completion can race, so both release the same identifier on MainActor.
@MainActor
private final class LyricsUpdateTask {
    private var id: UIBackgroundTaskIdentifier = .invalid
    private var timeout: Task<Void, Never>?
    var granted: Bool { id != .invalid }

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Live Lyrics update") { [weak self] in
            self?.end()
            PlaybackDebugLog.shared.record("Live Lyrics background task expired")
        }
        guard granted else { return }
        timeout = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard let self, self.granted else { return }
            self.end()
            PlaybackDebugLog.shared.record("Live Lyrics background task timed out")
        }
    }

    func end() {
        guard granted else { return }
        timeout?.cancel()
        let current = id
        id = .invalid
        UIApplication.shared.endBackgroundTask(current)
    }
}

/// One publisher per player, independent of whether the lyrics pane is mounted.
/// Serial updates prevent a slow update from overtaking a seek or handoff.
@Observable @MainActor
final class LiveLyricsController {
    static let shared = LiveLyricsController()
    private typealias Card = ActivityKit.Activity<LiveLyricsAttributes>
    private let authorization = ActivityAuthorizationInfo()
    private(set) var failure: String?
    let syncSession = LyricsSyncSession()
    private var hasTimedLyrics = false
    private var intent = LyricsSyncIntent()
    private var lastReadbackReport = Date.distantPast

    static let extendedKey = "live_lyrics_extended_sync"

    func disableExtendedSync() {
        intent = LyricsSyncIntent()
        syncSession.stop()
    }

    func playbackRequested(_ player: PlaybackController) {
        guard #available(iOS 26.0, *), enabled == true, !syncSession.requested,
              UserDefaults.standard.bool(forKey: Self.extendedKey),
              authorization.areActivitiesEnabled, UIApplication.shared.applicationState == .active,
              player.intentSuppression == 0, player.playerPlaying || player.playerBuffering,
              let track = player.playerTrack, suppressedTrack != track.id else { return }
        intent.request(track: track.id, now: ProcessInfo.processInfo.systemUptime)
    }

    private func startIfReady(track: String, playing: Bool, timed: Bool) {
        guard #available(iOS 26.0, *), !syncSession.requested,
              intent.consume(track: track, now: ProcessInfo.processInfo.systemUptime,
                             foreground: UIApplication.shared.applicationState == .active,
                             ready: playing && timed && card != nil) else { return }
        syncSession.start(ready: true)
        delivery = LiveLyricsRetry()
        needsResync = true
    }

    @available(iOS 26.0, *)
    func startSync() {
        intent = LyricsSyncIntent()
        syncSession.start(ready: enabled == true && card != nil && lastState?.playing == true
                          && hasTimedLyrics)
        if syncSession.requested { needsResync = true }
    }

    private var enabled: Bool?
    private var worker: Task<Void, Never>?
    private var card: Card?
    private var suppressedTrack: String?
    private var recovery = LiveLyricsRecovery()
    private var lastReport = Date.distantPast
    private var needsResync = false

    func foregrounded() {
        guard enabled == true else { return }
        // ActivityKit may still report the submitted content after the visible
        // presentation stopped advancing. Re-publish once on the serial worker.
        releasePendingTask()
        delivery = LiveLyricsRetry()
        needsResync = true
        if failure != nil { recovery = LiveLyricsRecovery() }
        PlaybackDebugLog.shared.record("Live Lyrics foreground card=\(card != nil)")
    }
    private var lastTrack: String?
    private var lastState: LiveLyricsState?
    private var pendingTask: LyricsUpdateTask?

    private func releasePendingTask() {
        pendingTask?.end()
        pendingTask = nil
    }

    private var delivery = LiveLyricsRetry()
    private var lastPayload: LiveLyricsState?
    private var lastUpdate = Date.distantPast
    private var pausedAt: Date?
    private var artKey: String?
    private var cover: Data?
    private var artTask: Task<Void, Never>?

    func configure(_ player: PlaybackController, enabled value: Bool) {
        guard enabled != value else { return }
        intent = LyricsSyncIntent()
        enabled = value
        recovery = LiveLyricsRecovery()
        delivery = LiveLyricsRetry()
        lastTrack = nil
        needsResync = false
        worker?.cancel()
        syncSession.stop()
        releasePendingTask()
        failure = nil
        suppressedTrack = nil
        forgetCover()
        pausedAt = nil
        let leftovers = Card.activities
        card = nil
        lastState = nil
        worker = Task { [weak player] in
            for old in leftovers { await old.end(nil, dismissalPolicy: .immediate) }
            guard value else { return }
            while !Task.isCancelled, let player {
                await refresh(player)
                try? await Task.sleep(for: .milliseconds(player.playerPlaying ? 300 : 950))
            }
        }
    }

    private func finish() async {
        intent = LyricsSyncIntent()
        syncSession.stop("The lyrics card closed.")
        releasePendingTask()
        guard let old = card else { return }
        card = nil
        lastState = nil
        forgetCover()
        PlaybackDebugLog.shared.record("Live Lyrics ending card")
        await old.end(nil, dismissalPolicy: .immediate)
    }

    private func refresh(_ player: PlaybackController) async {
        let now = Date()
        guard authorization.areActivitiesEnabled,
              player.followsRoom || player.state != .stopped,
              let track = player.playerTrack else {
            pausedAt = nil
            await finish()
            return
        }
        if let card, card.activityState == .dismissed || card.activityState == .ended {
            if card.activityState == .dismissed { suppressedTrack = lastTrack }
            PlaybackDebugLog.shared.record("Live Lyrics activity ended")
            releasePendingTask()
            intent = LyricsSyncIntent()
            syncSession.stop("The lyrics card closed.")
            self.card = nil
            lastState = nil
            forgetCover()
        }
        if suppressedTrack == track.id { return }
        suppressedTrack = nil
        if lastTrack != track.id {
            releasePendingTask()
            recovery = LiveLyricsRecovery()
            failure = nil
            delivery = LiveLyricsRetry()
            lastTrack = track.id
            lastState = nil
        }
        let running = player.playerPlaying && !player.playerBuffering
        if !running && !player.playerBuffering { intent = LyricsSyncIntent() }
        if syncSession.requested {
            let speed = player.followsRoom ? DirectListening.shared.lyricClock.rate : player.effectivePlaybackRate
            let remaining = (player.playerDuration - player.playerPosition) / max(0.01, Double(speed))
            syncSession.tick(playing: running, remaining: remaining)
        }
        if running || player.playerBuffering { pausedAt = nil }
        else {
            if pausedAt == nil { pausedAt = now }
            if let pausedAt, now.timeIntervalSince(pausedAt) >= 120 {
                await finish()
                return
            }
        }

        if !running && card == nil { return }
        let synced = player.lyricTrackID == track.id && player.lyricPreview.hasTimedLines
        hasTimedLyrics = synced
        startIfReady(track: track.id, playing: running, timed: synced)
        // Keep the existing card through a handoff, clearing the previous words immediately.
        let pending = player.playerLyricsLoading || player.playerBuffering || player.lyricsAligning
        let keep = recovery.keepCard(synced: synced, pending: pending, now: now)
        guard synced || pending || (card != nil && keep) else {
            // The loader can start a tick after playback. Keep a pending
            // foreground action until its deadline while no card exists.
            if card != nil { await finish() }
            return
        }
        if card == nil {
            guard UIApplication.shared.applicationState == .active, recovery.canRequest(at: now) else { return }
        }

        let defaults = UserDefaults.standard
        let hide = !running && (defaults.object(forKey: "live_lyrics_hide_paused") as? Bool ?? true)
        let position = player.playerLyricPosition(at: now)
        let rate = player.followsRoom ? DirectListening.shared.lyricClock.rate : player.effectivePlaybackRate
        let offset = LyricsOffsetBridge.offsetMs()
        var row: Int?
        var line: String?, next: String?, translation: String?
        if synced && !hide {
            let rows = player.lyricPreview.liveRows(at: position, offsetMs: offset)
            let lines = player.displayedLyrics
            if let i = rows.current, lines.indices.contains(i) {
                row = i
                line = lines[i].text
                if defaults.bool(forKey: "live_lyrics_translation") {
                    translation = player.lyricsTranslator.subtitle(at: i, original: lines[i])
                }
            }
            if let i = rows.next, lines.indices.contains(i),
               defaults.object(forKey: "live_lyrics_next") as? Bool ?? true {
                next = lines[i].text
            }
        }
        prepareCover(id: track.id, data: track.artworkData)
        var state = LiveLyricsState(title: track.title, artist: track.artist, line: line,
            next: next, translation: translation, playing: running,
            tint: defaults.object(forKey: "live_lyrics_tint") as? Bool ?? true, cover: cover,
            progress: running ? LiveLyricsState.interval(at: now, position: position,
                                                        duration: player.playerDuration, rate: rate) : nil, row: row)
        let uptime = ProcessInfo.processInfo.systemUptime
        var retry = false
        state.style = LiveLyricsStyle(defaults: defaults)
        // Interpolate progress in the widget. A steady clock isn't a content change.
        if let card, let previous = lastState {
            state.stabilizeProgress(against: previous)
            let age = now.timeIntervalSince(lastUpdate)
            // A successful update can release its task on the first poll.
            // For a mismatch allow a second for delivery before retrying.
            if let deadline = delivery.checkAt, let lastPayload,
               uptime >= deadline || (pendingTask?.granted == true && card.content.state.matchesLyrics(lastPayload)) {
                let observed = card.content.state
                let matched = observed.matchesLyrics(lastPayload)
                let active = UIApplication.shared.applicationState == .active
                let lastWasRetry = delivery.attempts > 0
                let eligible = !active && !needsResync && state.progress == previous.progress &&
                    state.shouldRetry(sent: lastPayload, observed: observed)
                let firstCheck = !delivery.deferred
                retry = delivery.observe(at: uptime, matched: matched, eligible: eligible)
                if firstCheck && UIApplication.shared.applicationState == .background {
                    LoadingMonitor.shared.readback(matched)
                }
                if !retry { releasePendingTask() }
                if !matched || lastWasRetry || now.timeIntervalSince(lastReadbackReport) >= 15 {
                    lastReadbackReport = now
                    PlaybackDebugLog.shared.record("Live Lyrics readback sentRow=\(lastPayload.row ?? -1) observedRow=\(observed.row ?? -1) matched=\(matched) wasRetry=\(lastWasRetry) attempts=\(delivery.attempts) retry=\(retry) foreground=\(active) extended=\(syncSession.running) stale=\(card.activityState == .stale)")
                }
            }
            if !retry && !needsResync && !state.shouldPublish(after: previous, age: age) { return }
        }
        let validity = synced ? player.lyricPreview.liveValidity(position: position, offsetMs: offset,
            rate: rate, duration: player.playerDuration) : 35
        let content = ActivityContent(state: state.bounded(), staleDate: now.addingTimeInterval(running ? validity : 120))
        if card == nil { delivery = LiveLyricsRetry() }
        delivery.submitted(at: uptime, retry: retry)
        needsResync = false
        lastPayload = content.state
        lastState = state
        if !retry { lastUpdate = now }
        if let card {
            let report = now.timeIntervalSince(lastReport) >= 15
            if report {
                lastReport = now
                let active = UIApplication.shared.applicationState == .active
                PlaybackDebugLog.shared.record("Live Lyrics submit row=\(row ?? -1) position=\(position.rounded()) playing=\(running) foreground=\(active) synced=\(synced)")
            }
            let start = ProcessInfo.processInfo.systemUptime
            let watchdog = Task { @MainActor in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                guard !Task.isCancelled, self.card === card else { return }
                PlaybackDebugLog.shared.record("Live Lyrics update pending over 5s row=\(row ?? -1)")
            }
            let background = UIApplication.shared.applicationState != .active
            let extended = syncSession.running
            let reuse = retry && !extended && background && pendingTask?.granted == true
            if !reuse { releasePendingTask() }
            let updateTask = reuse ? pendingTask : (background && !extended ? LyricsUpdateTask() : nil)
            pendingTask = updateTask
            let granted = updateTask?.granted ?? false
            await card.update(content)
            if retry || Task.isCancelled || self.card !== card || !granted {
                updateTask?.end()
                if pendingTask === updateTask { pendingTask = nil }
            }
            watchdog.cancel()
            guard !Task.isCancelled, self.card === card else { return }
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            if report || retry || (background && !extended && !granted) || elapsed >= 1000 {
                PlaybackDebugLog.shared.record("Live Lyrics update row=\(row ?? -1) elapsedMs=\(elapsed) background=\(background) extended=\(extended) granted=\(granted) reusedTask=\(reuse) retry=\(retry) stale=\(card.activityState == .stale)")
            }
        } else {
            do {
                card = try Card.request(attributes: LiveLyricsAttributes(), content: content, pushType: nil)
                startIfReady(track: track.id, playing: running, timed: synced)
                failure = nil
                recovery = LiveLyricsRecovery()
                PlaybackDebugLog.shared.record("Live Lyrics activity started")
            } catch {
                recovery.requestFailed(at: now)
                lastState = nil
                failure = "Couldn’t start Live Lyrics. Check that Live Activities are allowed and the widget extension is installed. Then toggle Live Lyrics off and on."
                PlaybackDebugLog.shared.record("Live Lyrics request failed activityErrorNumber=\((error as NSError).code)")
            }
        }
    }

    private func forgetCover() {
        artTask?.cancel()
        artTask = nil
        artKey = nil
        cover = nil
    }

    private func prepareCover(id: String, data: Data?) {
        let key = id + ":" + String(data?.count ?? 0)
        guard key != artKey else { return }
        forgetCover()
        artKey = key
        guard let data else { return }
        artTask = Task {
            let result = await Task.detached(priority: .utility) {
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 36
                ]
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
                else { return Data?.none }
                return UIImage(cgImage: image).jpegData(compressionQuality: 0.48)
            }.value
            guard !Task.isCancelled, artKey == key else { return }
            cover = result
        }
    }
}
#endif
