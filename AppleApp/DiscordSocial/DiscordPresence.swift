import Foundation
import Observation
#if !DISCORD_TEST
import BitChordShared
#endif

@MainActor @Observable
final class DiscordPresence {
    static let shared = DiscordPresence()
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private let key = "discord.oauth.refresh.v1"
    private let enabled = "discord.oauth.linked.v1"
    private weak var player: PlaybackController?
    private var pump: Task<Void, Never>?
    private var previous: ListeningActivity?
    private var coverAttempt = 0
    private var retryAfter = Date.distantPast
    private var artistLookup: Task<Void, Never>?
    private var lookupName: String?
    private var lookupID: String?

    private func channel(for song: QueueEntry) -> String? {
        if let id = song.artistId, id.hasPrefix("UC") { return id }
        guard song.source.hasPrefix("yt:"), !song.isLocal, !song.artist.isEmpty else { return nil }
        let name = song.artist
        if name != lookupName {
            artistLookup?.cancel()
            lookupName = name
            lookupID = nil
            artistLookup = Task { @MainActor [weak self] in
                // Avoid a search per tap while skipping rapidly.
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, self?.player?.isPlaying == true,
                      self?.player?.current?.artist == name else { return }
                let id = await DiscordArtistLookup.channel(name)
                guard !Task.isCancelled, self?.lookupName == name else { return }
                self?.lookupID = id
            }
        }
        return lookupID
    }

    private var awaitingUnlock = false
    private var lastCheck = Date.distantPast
    private var nextPublish = Date.distantPast
    private var deadline = Date.distantFuture
    private var phase = BCIdle
    private(set) var linked = false
    private(set) var message = "Not connected"
    var busy: Bool { phase == BCSigningIn || phase == BCConnecting || phase == BCRevoking }
    var canRetry: Bool { phase == BCIdle }
    var revoking: Bool { phase == BCRevoking }

    func start(_ controller: PlaybackController) {
        player = controller
        guard pump == nil, phase == BCIdle else { return }
        linked = defaults.bool(forKey: enabled)
        awaitingUnlock = linked
        resume()
    }

    func connect() {
        guard phase == BCIdle else { return }
        awaitingUnlock = false
        if linked {
            let saved = Keychain.read(key)
            guard saved.available else {
                awaitingUnlock = true
                message = "Unlock this device and try again."
                return
            }
            if let value = saved.value, !value.isEmpty {
                BCRestore(value)
                begin(BCConnecting, "Connecting…", timeout: 45)
                return
            }
            defaults.removeObject(forKey: enabled)
            linked = false
            message = "Please connect to Discord again."
            return
        }
        BCAuthorize()
        begin(BCSigningIn, "Waiting for Discord…", timeout: 180)
    }

    func disconnect() {
        artistLookup?.cancel()
        let saved = Keychain.get(key)
        defaults.removeObject(forKey: enabled)
        linked = false
        let deleted = Keychain.clear(key)
        if let saved, !saved.isEmpty {
            BCUnlink(saved)
            begin(BCRevoking, "Disconnecting…", timeout: 15)
        } else {
            stop("Disconnected. Review Authorized Apps in Discord.")
        }
        if !deleted { defaults.set(true, forKey: "discord.oauth.deletePending") }
    }

    func resume() {
        if defaults.bool(forKey: "discord.oauth.deletePending"),
           !linked, !defaults.bool(forKey: enabled), Keychain.clear(key) {
            defaults.removeObject(forKey: "discord.oauth.deletePending")
        }
        if awaitingUnlock, phase == BCIdle, linked, pump == nil { connect() }
    }

    func cancel() { if !linked && !revoking { stop("Connection cancelled.") } }

    private func stop(_ text: String) {
        artistLookup?.cancel()
        lookupName = nil
        lookupID = nil
        pump?.cancel()
        pump = nil
        BCStop()
        previous = nil
        phase = BCIdle
        message = text
    }

    private func begin(_ state: Int, _ text: String, timeout: Double) {
        phase = state
        message = text
        deadline = Date().addingTimeInterval(timeout)
        previous = nil
        guard pump == nil else { return }
        pump = Task { @MainActor in
            while !Task.isCancelled {
                tick()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    func tick(now: Date = Date()) {
        let state = Int(BCPump())
        if let raw = BCPendingRefresh() {
            guard Keychain.put(key, String(cString: raw)) else {
                stop("Could not save the connection. Review Authorized Apps in Discord.")
                return
            }
            BCAcknowledgeRefresh()
            defaults.removeObject(forKey: "discord.oauth.deletePending")
            defaults.set(true, forKey: enabled)
            linked = true
        }
        if state == BCRevoked { stop("Disconnected"); return }
        if state == BCRevokeFailed || (revoking && now > deadline) {
            stop("Disconnected locally. Remove BitChord in Discord → Authorized Apps.")
            return
        }
        if state == BCFailed || (state != BCReady && now > deadline) {
            stop("Could not connect. Retry or disconnect and link again.")
            return
        }
        if state != phase {
            phase = state
            if state == BCConnecting {
                message = "Connecting…"
                deadline = now.addingTimeInterval(45)
            }
            if state == BCReady {
                deadline = .distantFuture
                previous = nil
                nextPublish = .distantPast
                message = "Connected"
            }
        }
        guard state == BCReady, linked, now.timeIntervalSince(lastCheck) >= 1 else { return }
        lastCheck = now
        guard let player, player.isPlaying, let song = player.current,
              let current = ListeningActivity(
                id: song.id, title: song.title, artist: song.artist, thumbnail: song.thumbnailUrl,
                local: song.isLocal, videoID: song.source.hasPrefix("yt:") ? song.videoId : nil,
                artistID: channel(for: song), position: player.position, duration: player.duration,
                speed: Double(PlatformSettings.shared.getFloat(key: "playback_speed", default: 1)),
                now: now.timeIntervalSince1970
              ) else {
            if previous != nil { BCClear(); previous = nil }
            message = "Connected · Not sharing"
            return
        }
        let failed = BCShareFailed() != 0
        let status = failed ? "Connected · Update failed" : "Connected"
        if message != status { message = status }
        guard now >= nextPublish, current.changed(from: previous) || (failed && now >= retryAfter) else { return }
        if previous?.id != current.id || previous?.art != current.art {
            coverAttempt = 0
        } else if failed {
            coverAttempt = min(coverAttempt + 1, 2)
        }
        let image = coverAttempt == 0 ? current.art : (coverAttempt == 1 ? current.fallbackArt : "")
        BCShare(current.title, current.artist, image, current.songURL, current.artistURL,
                current.start, current.end)
        previous = current
        retryAfter = now.addingTimeInterval(coverAttempt == 2 ? 30 : 5)
        nextPublish = now.addingTimeInterval(5)
    }
}
