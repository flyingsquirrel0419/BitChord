import Foundation

@main
struct Check {
    @MainActor static func main() {
        let suite = "BitChord.cleanup." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("fixture", forKey: "discord_token")
        defaults.set("fixture", forKey: "discord_username")
        defaults.set(true, forKey: "discord_rpc_enabled")
        defaults.set("keep", forKey: "lastfm_username")
        var attempts = 0
        func delete(_ key: String) -> Bool {
            precondition(key == "discord_token")
            attempts += 1
            return attempts > 1
        }
        for expected in [false, true, true] {
            let result = LegacyDiscordCleanup.purge(defaults: defaults, delete: delete)
            precondition(result == expected)
            precondition(defaults.object(forKey: "discord_token") == nil)
            precondition(defaults.object(forKey: "discord_username") == nil)
            precondition(defaults.object(forKey: "discord_rpc_enabled") == nil)
            precondition(defaults.string(forKey: "lastfm_username") == "keep")
        }
        for name in ["discord.com", "Login.Discord.com"] {
            precondition(LegacyDiscordCleanup.isLoginDomain(name))
        }
        for name in ["notdiscord.com", "discord.com.example.org", "youtube.com", ""] {
            precondition(!LegacyDiscordCleanup.isLoginDomain(name))
        }
        print("Cleanup checks passed")
    }
}
