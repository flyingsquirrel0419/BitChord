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
    private var worker: Task<Void, Never>?
    private var card: Card?
    private var suppressedTrack: String?
    private var lastTrack: String?
    private var lastState: LiveLyricsState?
    private var lastUpdate = Date.distantPast
    private var pausedAt: Date?
    private var artKey: String?
    private var cover: Data?
    private var artTask: Task<Void, Never>?

    func configure(_ player: PlaybackController, enabled value: Bool) {
        guard enabled != value else { return }
        enabled = value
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
            guard value else { return }
            while !Task.isCancelled, let player {
                await refresh(player)
                try? await Task.sleep(for: .milliseconds(player.playerPlaying ? 300 : 950))
            }
        }
    }

    private func finish() async {
        guard let old = card else { return }
        card = nil
        lastState = nil
        forgetCover()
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
            suppressedTrack = lastTrack
            self.card = nil
            lastState = nil
            forgetCover()
        }
        if suppressedTrack == track.id { return }
        suppressedTrack = nil
        let running = player.playerPlaying && !player.playerBuffering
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
        // Keep the existing card through a handoff, clearing the previous words immediately.
        guard synced || player.playerLyricsLoading || player.playerBuffering else {
            await finish()
            return
        }
        if card == nil && UIApplication.shared.applicationState != .active { return }

        let defaults = UserDefaults.standard
        let hide = !running && (defaults.object(forKey: "live_lyrics_hide_paused") as? Bool ?? true)
        let position = player.playerLyricPosition(at: now)
        let rate = player.followsRoom ? DirectListening.shared.lyricClock.rate : player.effectivePlaybackRate
        var line: String?, next: String?, translation: String?
        if synced && !hide {
            let rows = player.lyricPreview.liveRows(at: position, offsetMs: LyricsOffsetBridge.offsetMs())
            let lines = player.displayedLyrics
            if let i = rows.current, lines.indices.contains(i) {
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
                                                        duration: player.playerDuration, rate: rate) : nil)
        // Interpolate progress in the widget. A steady clock isn't a content change.
        if lastTrack == track.id, let previous = lastState {
            state.stabilizeProgress(against: previous)
            if state == previous && (!running || now.timeIntervalSince(lastUpdate) < 20) { return }
        }
        let content = ActivityContent(state: state.bounded(), staleDate: now.addingTimeInterval(running ? 35 : 120))
        lastTrack = track.id
        lastState = state
        lastUpdate = now
        if let card {
            await card.update(content)
        } else {
            do {
                card = try Card.request(attributes: LiveLyricsAttributes(), content: content, pushType: nil)
                failure = nil
            } catch {
                suppressedTrack = track.id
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
