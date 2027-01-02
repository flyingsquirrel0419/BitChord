#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/../AppleApp/Sources/UI/Settings"
{
cat BackupArchive.swift
if [[ $(uname) == Darwin ]]; then cat BackupEncryption.swift; fi
cat <<'SWIFT'
let name = UUID().uuidString
let defaults = UserDefaults(suiteName: name)!
defer { defaults.removePersistentDomain(forName: name) }
defaults.set(true, forKey: "mix_with_other_audio")
defaults.set(2, forKey: "live_lyrics_color")
defaults.set(1.25, forKey: "playback_speed")
defaults.set("ko", forKey: "app_language")
defaults.set(Data([1,2]), forKey: "home.sections.v1")
defaults.set("private", forKey: "discord_token")
defaults.set(true, forKey: "diagnostics.developerMode")
let keys = BackupArchive.additionalKeys.union(["playback_speed"])
let archive = BackupArchive(settings: try BackupArchive.snapshot(defaults: defaults, keys: keys),
                            sources: "private-addon-address", listening: Data([0]))
let restored = try PropertyListDecoder().decode(BackupArchive.self, from: PropertyListEncoder().encode(archive))
precondition(restored.sources == archive.sources && restored.listening == archive.listening)
let values = try restored.preferences(keys: keys)
precondition(values.count == 5 && values["live_lyrics_color"] as? Int == 2 && values["app_language"] as? String == "ko")
precondition(values["home.sections.v1"] as? Data == Data([1,2]))
precondition(values["mix_with_other_audio"] as? Bool == true && values["playback_speed"] as? Double == 1.25)
precondition((try? restored.preferences(keys: [])) == nil)
#if os(macOS)
let file = try BackupEncryption.encrypt(archive, password: "test-password")
precondition(!file.contains(archive.sources))
let input = try JSONDecoder().decode(BackupEncryption.self, from: Data(file.utf8))
let decoded = try input.decrypt(password: "test-password")
precondition(decoded.sources == archive.sources && decoded.settings == archive.settings)
precondition((try? input.decrypt(password: "wrong-password")) == nil)
#endif
SWIFT
} | swift -
