import Foundation
#if canImport(WebKit)
import WebKit
#endif

/// Retire the old account integration without reading or migrating its credential.
@MainActor
enum LegacyDiscordCleanup {
    static func purge(defaults: UserDefaults, delete: (String) -> Bool) -> Bool {
        for key in [
            "discord_token", "discord_username", "discord_name", "discord_avatar",
            "discord_rpc_enabled", "discord_status", "discord_activity_type",
            "discord_activity_name", "discord_swap_title", "discord_use_details",
            "discord_advanced_mode", "discord_button_1_text", "discord_button_1_visible",
            "discord_button_2_text", "discord_button_2_visible", "discord_info_dismissed"
        ] {
            defaults.removeObject(forKey: key)
        }
        return delete("discord_token")
    }

    static func isLoginDomain(_ name: String) -> Bool {
        let domain = name.lowercased()
        return domain == "discord.com" || domain.hasSuffix(".discord.com")
    }

    #if canImport(WebKit)
    private static var needsDelete = true
    private static var clearingWebData = false

    static func run() {
        // Keychain items can outlive a reinstall. Retry on activation if locked.
        needsDelete = !purge(defaults: .standard, delete: Keychain.clear)
    }

    static func retryIfNeeded() {
        if needsDelete { run() }
        clearLoginData()
    }

    // The retired WKWebView used the app's default store, shared with other logins.
    static func clearLoginData() {
        let key = "legacyDiscordWebDataClearedV1"
        guard !clearingWebData, !UserDefaults.standard.bool(forKey: key) else { return }
        clearingWebData = true
        Task { @MainActor in
            defer { clearingWebData = false }
            let store = WKWebsiteDataStore.default()
            let types = WKWebsiteDataStore.allWebsiteDataTypes()
            let records = await store.dataRecords(ofTypes: types)
            let matches = records.filter { isLoginDomain($0.displayName) }
            if !matches.isEmpty {
                await store.removeData(ofTypes: types, for: matches)
                let remaining = await store.dataRecords(ofTypes: types)
                guard !remaining.contains(where: { isLoginDomain($0.displayName) }) else { return }
            }
            UserDefaults.standard.set(true, forKey: key)
        }
    }
    #endif
}
