#if os(iOS)
import ActivityKit
import Observation
import UIKit
import ImageIO
import BitChordShared

/// One publisher per player, independent of whether the lyrics pane is mounted.
/// Serial updates prevent a slow update from overtaking a seek or handoff.
@Observable @MainActor
final class LiveLyricsController {
    static let shared = LiveLyricsController()
    private typealias Card = ActivityKit.Activity<LiveLyricsAttributes>
    private let authorization = ActivityAuthorizationInfo()
    private(set) var failure: String?
    private var enabled: Bool?
    private var inPlayer = false
    private var worker: Task<Void, Never>?
    private var card: Card?
    private var suppressedTrack: String?
    private var recovery = LiveLyricsRecovery()
    private var delivery = LiveLyricsDelivery()
    private var usingFallback = false
    private var lastReport = Date.distantPast
    private var needsResync = false

    func foregrounded() {
        guard enabled == true, !inPlayer else { return }
        // ActivityKit may still report the submitted content after the visible
        // presentation stopped advancing. Re-publish once on the serial worker.
        delivery = LiveLyricsDelivery()
        needsResync = true
        if failure != nil { recovery = LiveLyricsRecovery() }
        PlaybackDebugLog.shared.record("Live Lyrics foreground card=\(card != nil)")
    }
    private var lastTrack: String?
    private var lastState: LiveLyricsState?
    private var pendingReadback = false
    private var lastPayload: LiveLyricsState?
    private var lastUpdate = Date.distantPast
    private var pausedAt: Date?
    private var artKey: String?
    private var cover: Data?
    private var artTask: Task<Void, Never>?

    func configure(_ player: PlaybackController, enabled value: Bool, inPlayer usePlayer: Bool) {
        guard enabled != value || inPlayer != usePlayer else { return }
        usingFallback = false
        delivery = LiveLyricsDelivery()
        inPlayer = usePlayer
        player.nowPlaying.setLyric(nil, for: nil, position: player.livePosition(at: Date()))
        enabled = value
        recovery = LiveLyricsRecovery()
        lastTrack = nil
        needsResync = false
        worker?.cancel()
        failure = nil
        suppressedTrack = nil
        forgetCover()
        pausedAt = nil
        let leftovers = Card.activities
        card = nil
        lastState = nil
        worker = Task { [weak player] in
            for old in leftovers { await old.end(nil, dismissalPolicy: .immediate) }
            guard value, !Task.isCancelled else { return }
            if usePlayer {
                PlaybackDebugLog.shared.record("Live Lyrics mode=nowPlaying")
            } else {
                PlaybackDebugLog.shared.record("Live Lyrics mode=activity frequentPushes=\(authorization.frequentPushesEnabled)")
            }
            while !Task.isCancelled, let player {
                if usePlayer { refreshSystemPlayer(player) }
                else { await refresh(player) }
                try? await Task.sleep(for: .milliseconds(player.playerPlaying ? 300 : 950))
            }
        }
    }

    private func refreshSystemPlayer(_ player: PlaybackController) {
        let position = player.livePosition(at: Date())
        let hidePaused = UserDefaults.standard.object(forKey: "live_lyrics_hide_paused") as? Bool ?? true
        guard !player.followsRoom, let track = player.current, track.id == player.lyricTrackID,
              player.state != .stopped, !player.isBuffering, player.isPlaying || !hidePaused,
              position.isFinite, (0...604800).contains(position) else {
            player.nowPlaying.setLyric(nil, for: nil, position: position)
            return
        }
        let line = player.previewLyric(at: position, offsetMs: LyricsOffsetBridge.offsetMs())
        player.nowPlaying.setLyric(line, for: track.id, position: position)
    }

    private func finish() async {
        guard let old = card else { return }
        card = nil
        lastState = nil
        forgetCover()
        PlaybackDebugLog.shared.record("Live Lyrics ending card")
        await old.end(nil, dismissalPolicy: .immediate)
    }

    private func refresh(_ player: PlaybackController) async {
        let now = Date()
        let background = UIApplication.shared.applicationState == .background
        let fallbackEnabled = UserDefaults.standard.bool(forKey: "live_lyrics_fallback")
        let canSwitch = !player.followsRoom && fallbackEnabled
        if usingFallback {
            if !needsResync && UIApplication.shared.applicationState != .active && canSwitch &&
                player.state != .stopped && authorization.areActivitiesEnabled {
                refreshSystemPlayer(player)
                return
            }
            usingFallback = false
            player.nowPlaying.setLyric(nil, for: nil, position: player.livePosition(at: now))
            PlaybackDebugLog.shared.record("Live Lyrics fallback ended")
        }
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
            self.card = nil
            lastState = nil
            forgetCover()
        }
        if suppressedTrack == track.id { return }
        suppressedTrack = nil
        if lastTrack != track.id {
            recovery = LiveLyricsRecovery()
            failure = nil
            lastTrack = track.id
            lastState = nil
        }
        let running = player.playerPlaying && !player.playerBuffering
        if running || player.playerBuffering { pausedAt = nil }
        else {
            if pausedAt == nil { pausedAt = now }
            if let pausedAt, now.timeIntervalSince(pausedAt) >= 120 {
                await finish()
                return
            }
        }

        if delivery.checking && (!background || !running || card == nil || lastState == nil) {
            delivery = LiveLyricsDelivery()
        }
        if !running && card == nil { return }
        let synced = player.lyricTrackID == track.id && player.lyricPreview.hasTimedLines
        // Keep the existing card through a handoff, clearing the previous words immediately.
        let pending = player.playerLyricsLoading || player.playerBuffering || player.lyricsAligning
        let keep = recovery.keepCard(synced: synced, pending: pending, now: now)
        guard synced || pending || (card != nil && keep) else {
            await finish()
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
        // Interpolate progress in the widget. A steady clock isn't a content change.
        if let card, let previous = lastState {
            state.stabilizeProgress(against: previous)
            let age = now.timeIntervalSince(lastUpdate)
            if let lastPayload, delivery.checking || (pendingReadback && age >= 1) {
                let observed = card.content.state
                if pendingReadback && age >= 1 {
                    pendingReadback = false
                    let active = UIApplication.shared.applicationState == .active
                    PlaybackDebugLog.shared.record("Live Lyrics readback sentRow=\(lastPayload.row ?? -1) observedRow=\(observed.row ?? -1) matched=\(observed.matchesLyrics(lastPayload)) foreground=\(active) background=\(background) fallbackEnabled=\(fallbackEnabled) followsRoom=\(player.followsRoom) stale=\(card.activityState == .stale)")
                }
                switch delivery.check(sent: lastPayload.row, observed: observed.row,
                                      background: background && running && synced && row != nil && lastPayload.playing,
                                      canSwitch: canSwitch, now: now) {
                case .wait: break
                case .retry:
                    // Republish only the current line, never replay a missed one.
                    needsResync = true
                    PlaybackDebugLog.shared.record("Live Lyrics stalled, refreshing current row canSwitch=\(canSwitch)")
                case .switchPlayer:
                    usingFallback = true
                    refreshSystemPlayer(player)
                    PlaybackDebugLog.shared.record("Live Lyrics stalled, switching to Now Playing")
                    await finish()
                    return
                }
            }
            if !needsResync && !state.shouldPublish(after: previous, age: age) { return }
        }
        let validity = synced ? player.lyricPreview.liveValidity(position: position, offsetMs: offset,
            rate: rate, duration: player.playerDuration) : 35
        let content = ActivityContent(state: state.bounded(), staleDate: now.addingTimeInterval(running ? validity : 120))
        pendingReadback = true
        needsResync = false
        lastPayload = content.state
        lastState = state
        lastUpdate = now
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
            await card.update(content)
            watchdog.cancel()
            guard !Task.isCancelled, self.card === card else { return }
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            if report || elapsed >= 1000 {
                PlaybackDebugLog.shared.record("Live Lyrics update row=\(row ?? -1) elapsedMs=\(elapsed) stale=\(card.activityState == .stale)")
            }
        } else {
            do {
                card = try Card.request(attributes: LiveLyricsAttributes(), content: content, pushType: nil)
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
