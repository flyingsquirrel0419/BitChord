import Foundation

/// A separate iOS format. Never send the general export's server addresses,
/// usernames, bookmarks, artwork URLs or arbitrary preference keys to Drive.
struct DriveSnapshot: Codable {
    static let limit = 32 * 1024 * 1024
    let app: String
    let version: Int
    let prefs: [String: String]
    let listening: ListeningStore.ExportEnvelope

    enum Failure: Error { case invalid, service, changed }

    private static let flags: Set<String> = [
        "smart_fade_enabled", "spatial_audio", "autoplay", "skip_silence", "wifi_only_downloads",
        "show_nerd_stats", "animated_canvas", "canvas_over_cellular", "prioritize_spotify_canvas",
        "reduce_dynamic_blur", "reduce_animation", "full_bleed_artwork", "synced_lyrics",
        "dolby_atmos", "lyrics_blur", "convert_video_to_audio", "swipe_to_play_next",
        "dont_repeat_suggestions", "hide_volume_bar", "jiosaavn_enabled", "stop_when_backgrounded",
        "prioritize_syllable_sync", "replay_genres", "prefer_usb_dac", "loudness_normalization",
        "high_performance_mode", "loudness_off_on_speaker", "hide_status_bar_in_player",
        "show_queue_history", "stop_music_on_close", "artist_signatures_enabled", "export_downloads",
        "hide_song_status", "prefer_music_only", "smart_version_alignment", "filter_non_music_audio",
        "legacy_mesh_gradient"
    ]

    private static func allowed(_ key: String, _ value: String) -> Bool {
        switch key {
        case "crossfade_seconds": return Int(value).map { (0...12).contains($0) } ?? false
        case "playback_speed": return Double(value).map { (0.5...2).contains($0) } ?? false
        case "theme_mode": return ["dark", "light", "system"].contains(value)
        case "audio_quality_wifi", "audio_quality_cellular", "download_quality":
            return ["LOW", "MEDIUM", "HIGH", "LOSSLESS"].contains(value)
        default: return flags.contains(key) && ["true", "false"].contains(value)
        }
    }

    static func encode(settings: String, history: Data, defaults: UserDefaults = .standard) throws -> Data {
        let raw = try JSONDecoder().decode([String: String].self, from: Data(settings.utf8))
        // Only carry explicit choices. The generic exporter uses zero for some unset defaults.
        var prefs = raw.filter { defaults.object(forKey: $0.key) != nil && allowed($0.key, $0.value) }
        prefs["replay_genres"] = defaults.object(forKey: "replay_genres") == nil || defaults.bool(forKey: "replay_genres") ? "true" : "false"
        var history = try JSONDecoder().decode(ListeningStore.ExportEnvelope.self, from: history)
        for i in history.months.indices {
            var month = history.months[i]
            for j in month.tracks.indices { month.tracks[j].art = nil }
            for j in month.artists.indices { month.artists[j].art = nil }
            for j in month.albums.indices { month.albums[j].art = nil }
            month.dayTracks = month.dayTracks?.mapValues { tracks in
                tracks.map { var track = $0; track.art = nil; return track }
            }
            history.months[i] = month
        }
        let snapshot = Self(app: "bitchord-ios", version: 1, prefs: prefs, listening: history)
        try snapshot.validate()
        let data = try JSONEncoder().encode(snapshot)
        guard data.count <= limit else { throw Failure.invalid }
        return data
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= limit else { throw Failure.invalid }
        let snapshot = try JSONDecoder().decode(Self.self, from: data)
        try snapshot.validate()
        return snapshot
    }

    private func validate() throws {
        guard app == "bitchord-ios", version == 1, prefs["replay_genres"] != nil,
              prefs.allSatisfy({ Self.allowed($0.key, $0.value) }),
              listening.version == 2, (1...60).contains(listening.months.count) else { throw Failure.invalid }
        func duration(_ value: Double) -> Bool { (0...1e11).contains(value) }
        func hours(_ values: [Double]) -> Bool { values.count == 24 && values.allSatisfy(duration) }
        func tracks(_ entries: [ListeningStore.Track]) -> Bool {
            var ids = Set<String>()
            return entries.allSatisfy {
                !$0.id.isEmpty && ids.insert($0.id).inserted && $0.art == nil &&
                duration($0.ms) && (0...100_000_000).contains($0.plays) && (0...1e14).contains($0.last ?? 0)
            }
        }
        var keys = Set<String>()
        for month in listening.months {
            func day(_ key: String) -> Bool {
                key.hasPrefix(month.month + "-") && key.utf8.count == 10 &&
                    Int(key.suffix(2)).map { (1...31).contains($0) } == true
            }
            guard month.version == 1, keys.insert(month.month).inserted,
                  month.month.utf8.count == 7,
                  month.month.range(of: #"^[0-9]{4}-(0[1-9]|1[0-2])$"#, options: .regularExpression) != nil,
                  tracks(month.tracks), hours(month.hours),
                  (month.artists + month.albums).allSatisfy({ $0.art == nil && duration($0.ms) && (0...100_000_000).contains($0.plays) }),
                  month.days.allSatisfy({ (1...31).contains($0.key) && duration($0.value) }),
                  month.dayTracks?.allSatisfy({ day($0.key) && tracks($0.value) }) != false,
                  month.dayHours?.allSatisfy({ day($0.key) && hours($0.value) }) != false
            else { throw Failure.invalid }
        }
    }
}
