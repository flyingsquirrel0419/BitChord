#if os(iOS)
import SwiftUI
import ActivityKit

struct LiveLyricsSettings: View {
    @AppStorage("live_lyrics_enabled") private var enabled = false
    @AppStorage("live_lyrics_system_player") private var inPlayer = false
    @AppStorage("live_lyrics_fallback") private var fallback = false
    @AppStorage("live_lyrics_next") private var next = true
    @AppStorage("live_lyrics_translation") private var translation = false
    @AppStorage("live_lyrics_tint") private var tint = true
    @AppStorage("live_lyrics_hide_paused") private var hidePaused = true
    @State private var allowed = ActivityAuthorizationInfo().areActivitiesEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsToggleLine(glyph: .lyrics, title: "Live Lyrics (Experimental)",
                subtitle: "Show synced lyrics on your Lock Screen.",
                isOn: $enabled)
            if enabled {
                Picker("Display", selection: $inPlayer) {
                    Text("Live Activity").tag(false)
                    Text("Now Playing").tag(true)
                }
                .pickerStyle(.segmented)
                if inPlayer {
                    Text("Replaces the artist with the current lyric on the Lock Screen, in Control Center and on connected displays. Only for music playing on this device. No widget required.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Start playback with BitChord open. Requires a standalone installation with the widget extension. If lyrics freeze in the background or you use LiveContainer, try Now Playing.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !allowed {
                        Text("Allow Live Activities for BitChord in iOS Settings.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if let error = LiveLyricsController.shared.failure {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                    }
                    SettingsSubToggle(title: "Use Now Playing If Lyrics Freeze", isOn: $fallback)
                    Text("During local playback, stalled lyrics can replace the artist on the Lock Screen, in Control Center and on connected displays until you reopen BitChord.")
                        .font(.footnote).foregroundStyle(.secondary)
                    SettingsSubToggle(title: "Show Next Line", isOn: $next)
                    SettingsSubToggle(title: "Show Translation When Available", isOn: $translation)
                    SettingsSubToggle(title: "Match Album Colors", isOn: $tint)
                }
                SettingsSubToggle(title: "Hide Lyrics When Paused", isOn: $hidePaused)
            }
        }
        .task {
            let info = ActivityAuthorizationInfo()
            allowed = info.areActivitiesEnabled
            for await value in info.activityEnablementUpdates { allowed = value }
        }
    }
}
#endif
