import Foundation

struct BackupArchive: Codable {
    let settings: Data
    let sources: String
    let listening: Data

    // Never include account credentials, device paths, developer consent or installation IDs.
    static let additionalKeys: Set<String> = [
        "app_language", "home.sections.v1", "home_recents_view_type", "home_speed_dial",
        "automix_on_skip", "automix_phrase_bars", "automix_smart_sequence", "bit_perfect_output",
        "canvas_autohide", "canvas_backdrop_blur", "canvas_backdrop_enabled",
        "equalizer_balance", "equalizer_bands", "equalizer_enabled", "equalizer_focused",
        "equalizer_mode", "equalizer_preset", "equalizer_tone_x", "equalizer_tone_y",
        "hide_player_handle", "keep_player_awake", "live_lyrics_enabled", "live_lyrics_hide_paused",
        "live_lyrics_size", "live_lyrics_alignment", "live_lyrics_color",
        "live_lyrics_next", "live_lyrics_tint", "live_lyrics_translation", "live_lyrics_extended_sync",
        "lyrics_offset_ms", "lyrics_auto_translate", "lyrics_cache_enabled", "lyrics_translation_engine",
        "mac.closeToTray", "mac_single_click_play", "menu_bar_player", "match_source_sample_rate",
        "mix_with_other_audio", "music_haptics_apple", "music_haptics_beats", "haptic_feedback_enabled",
        "pitch_semitones", "player_lyric_line", "show_cached_songs_in_library", "show_music_videos",
        "video_over_cellular", "local_library_view_type", "local_library_sort",
        "listen_together_nickname", "listen_together_server", "lastfm_nowplaying", "lastfm_scrobble"
    ]

    static func snapshot(defaults: UserDefaults, keys: Set<String>) throws -> Data {
        var values = [String: Any]()
        for key in keys { values[key] = defaults.object(forKey: key) }
        return try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
    }

    func preferences(keys: Set<String>) throws -> [String: Any] {
        guard let values = try PropertyListSerialization.propertyList(from: settings, format: nil) as? [String: Any],
              Set(values.keys).isSubset(of: keys),
              values.values.allSatisfy({ $0 is String || $0 is NSNumber || $0 is Data || $0 is [String] }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return values
    }
}
