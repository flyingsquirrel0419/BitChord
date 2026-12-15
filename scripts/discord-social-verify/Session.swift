import Foundation

enum DiscordArtistLookup {
    static func channel(_ artist: String) async -> String? { nil }
}
struct QueueEntry {
    var id = "track", title = "song", artist = "artist"
    var thumbnailUrl: String? = "https://lh3.ggpht.com/cover=w80-h80"
    var source = "yt:7CTJcHjkq0E"
    var videoId: String? = "7CTJcHjkq0E"
    var artistId: String? = "UCCF_6PwrZf1u70yghKms3Mw"
    var isLocal = false
}
@MainActor final class PlaybackController {
    var isPlaying = true
    var current: QueueEntry? = QueueEntry()
    var position = 0.0, duration = 100.0
}
@MainActor enum Keychain {
    static var saved: String?
    static var available = true
    static var writable = true
    static func get(_ key: String) -> String? { saved }
    static func read(_ key: String) -> (available: Bool, value: String?) { (available, available ? saved : nil) }
    static func clear(_ key: String) -> Bool { saved = nil; return true }
    static func put(_ key: String, _ value: String) -> Bool {
        precondition(key == "discord.oauth.refresh.v1")
        if writable { saved = value }
        return writable
    }
}
struct PlatformSettings {
    static let shared = PlatformSettings()
    func getFloat(key: String, default value: Float) -> Float { value }
}

@main struct SessionTest {
    @MainActor static func main() async {
        let name = "BitChord.test." + UUID().uuidString
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        let service = DiscordPresence(defaults: store)
        let player = PlaybackController()
        service.start(player)
        precondition(!service.linked && BCPump() == BCIdle)
        service.connect()
        service.cancel()
        precondition(BCPump() == BCIdle && Keychain.saved == nil)
        Keychain.writable = false
        service.connect()
        simulate(Int32(BCReady))
        service.tick()
        precondition(!service.linked && publications() == 0)
        precondition(BCPendingRefresh() != nil)
        Keychain.writable = true
        let now = Date().addingTimeInterval(2)
        service.tick(now: now)
        precondition(service.linked && publications() == 1)
        rejectCover()
        player.position = 6
        service.tick(now: now.addingTimeInterval(6))
        precondition(publications() == 2)
        player.position = 12
        service.tick(now: now.addingTimeInterval(12))
        precondition(publications() == 2)
        player.isPlaying = false
        service.tick(now: now.addingTimeInterval(14))
        precondition(publications() == 0)
        simulate(Int32(BCFailed))
        service.tick()
        precondition(service.canRetry && service.linked)
        try! await Task.sleep(for: .milliseconds(2300))
        precondition(BCPump() == BCConnecting)
        simulate(Int32(BCReady))
        Keychain.writable = false
        service.tick(now: now)
        precondition(service.linked && BCPendingRefresh() != nil)
        Keychain.writable = true
        service.tick(now: now.addingTimeInterval(2))
        precondition(service.message == "Connected" && BCPendingRefresh() == nil)
        simulate(Int32(BCFailed))
        service.tick()
        service.disconnect()
        precondition(!service.linked && Keychain.saved == nil && service.revoking)
        simulate(Int32(BCRevokeFailed))
        service.tick()
        precondition(service.message.contains("Authorized Apps"))
        try! await Task.sleep(for: .milliseconds(2300))
        precondition(BCPump() == BCIdle)
        service.start(player)
        precondition(BCPump() == BCIdle)
        service.connect()
        simulate(Int32(BCReady))
        service.tick()
        service.disconnect()
        simulate(Int32(BCRevoked))
        service.tick()
        precondition(service.message == "Disconnected" && !service.linked)
        // Relaunch with an existing opt-in before the device unlocks.
        store.set(true, forKey: "discord.oauth.linked.v1")
        Keychain.saved = "fixture"
        Keychain.available = false
        let restored = DiscordPresence(defaults: store)
        restored.start(player)
        precondition(restored.linked && BCPump() == BCIdle)
        Keychain.available = true
        restored.resume()
        precondition(BCPump() == BCConnecting)
        declineExchange()
        restored.tick()
        precondition(restored.message.contains("declined") && restored.linked)
        precondition(Keychain.saved != nil && BCPump() == BCIdle)
        restored.connect()
        precondition(BCPump() == BCConnecting)
        restored.disconnect()
        simulate(Int32(BCRevoked))
        restored.tick()
        print("Discord session checks passed")
    }
}
