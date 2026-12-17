#if os(iOS)
import SwiftUI
import ActivityKit

struct LiveLyricsSettings: View {
    @AppStorage("live_lyrics_enabled") private var enabled = false
    @AppStorage("live_lyrics_next") private var next = true
    @AppStorage("live_lyrics_translation") private var translation = false
    @AppStorage("live_lyrics_tint") private var tint = true
    @AppStorage("live_lyrics_hide_paused") private var hidePaused = true
    @State private var allowed = ActivityAuthorizationInfo().areActivitiesEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsToggleLine(glyph: .lyrics, title: "Live Lyrics (Experimental)",
                subtitle: "Show synced lyrics on the Lock Screen and Dynamic Island. Start playback with BitChord open.",
                isOn: $enabled)
            if enabled {
                Text("Live Lyrics requires a standalone installation with the BitChord widget extension. LiveContainer can’t register guest app widgets.")
                    .font(.footnote).foregroundStyle(.secondary)
                if !allowed {
                    Text("Allow Live Activities for BitChord in iOS Settings.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if let error = LiveLyricsController.shared.failure {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                }
                if #available(iOS 26.0, *), allowed {
                    let controller = LiveLyricsController.shared
                    let session = controller.syncSession
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            if session.requested { session.stop() }
                            else { controller.startSync() }
                        } label: {
                            Label(session.requested ? "Stop Sync Session" : "Start 15-Minute Sync",
                                  systemImage: session.requested ? "stop.circle.fill" : "waveform.circle.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        Text("For lyrics that freeze when locked. Start while lyrics are playing. iOS may show a separate progress card or end sync early.")
                            .font(.footnote).foregroundStyle(.secondary)
                        if let message = session.message {
                            Text(message).font(.footnote.weight(.medium))
                        }
                    }
                }
                SettingsSubToggle(title: "Show Next Line", isOn: $next)
                SettingsSubToggle(title: "Show Translation When Available", isOn: $translation)
                SettingsSubToggle(title: "Match Album Colors", isOn: $tint)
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
