#if os(iOS)
import SwiftUI
import ActivityKit

struct LiveLyricsSettings: View {
    @Environment(PlaybackController.self) private var player
    @AppStorage("live_lyrics_enabled") private var enabled = false
    @AppStorage("live_lyrics_next") private var next = true
    @AppStorage("live_lyrics_translation") private var translation = false
    @AppStorage("live_lyrics_tint") private var tint = true
    @AppStorage("live_lyrics_hide_paused") private var hidePaused = true
    @AppStorage(LiveLyricsController.extendedKey) private var extended = false
    @AppStorage("live_lyrics_size") private var size = 0
    @AppStorage("live_lyrics_alignment") private var alignment = 0
    @AppStorage("live_lyrics_color") private var color = 0
    @State private var allowed = ActivityAuthorizationInfo().areActivitiesEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsToggleLine(glyph: .lyrics, title: "Live Lyrics (Experimental)",
                subtitle: "Show synced lyrics on the Lock Screen and Dynamic Island. Start playback with BitChord open.",
                isOn: Binding(get: { enabled }, set: { value in
                    enabled = value
                    LiveLyricsController.shared.configure(player, enabled: value)
                    if value { LiveLyricsController.shared.playbackRequested(player) }
                }))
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
                    SettingsSubToggle(title: "Extended Background Sync", isOn: Binding(
                        get: { extended },
                        set: { value in
                            extended = value
                            if value { controller.playbackRequested(player) }
                            else { controller.disableExtendedSync() }
                        }))
                    Text("Sync starts when you play music in BitChord and extends automatically during playback. iOS can end it early. iOS shows a separate progress card. With this off, lyrics may stop updating while locked.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if extended {
                        VStack(alignment: .leading, spacing: 8) {
                            Button {
                                if session.requested { session.stop() }
                                else { controller.startSync() }
                            } label: {
                                Label(session.requested ? "Stop Sync Session" : "Start Sync Now",
                                      systemImage: session.requested ? "stop.circle.fill" : "waveform.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            if let end = session.endDate {
                                Text("Time remaining: \(end, style: .timer)").monospacedDigit().font(.caption)
                            }
                            if let message = session.message {
                                Text(message).font(.footnote.weight(.medium))
                            }
                        }
                    }
                }
                VStack(spacing: 4) {
                    LabeledContent("Text size") {
                        Picker("Text size", selection: $size) {
                            Text("Small").tag(-1)
                            Text("Medium").tag(0)
                            Text("Large").tag(1)
                        }
                    }
                    LabeledContent("Alignment") {
                        Picker("Alignment", selection: $alignment) {
                            Label("Leading", systemImage: "text.alignleft").tag(0)
                            Label("Center", systemImage: "text.aligncenter").tag(1)
                            Label("Trailing", systemImage: "text.alignright").tag(2)
                        }
                    }
                    LabeledContent("Text color") {
                        Picker("Text color", selection: $color) {
                            Text("White").tag(0)
                            Text("Mint").tag(1)
                            Text("Gold").tag(2)
                        }
                    }
                }
                .font(.subheadline)
                .pickerStyle(.menu)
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
