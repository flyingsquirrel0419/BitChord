import SwiftUI
import BitChordShared
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// Your data, miscellaneous and advanced options, About, and updates.
extension SettingsView {
    func buildYourDataRows(_ rows: inout SettingsRows) {
        #if os(iOS)
        rows.row("Share usage statistics", "analytics", "privacy", "statistics") {
            PushLink("Share usage statistics") { UsageChoiceView() }
        }
        #endif
        rows.row("Replay", "top songs", "top artists", "stats", "year", "listening") {
            Button {
                appModel.replayPresented = true
            } label: {
                SettingsLine(
                    glyph: .replay,
                    title: "Replay",
                    subtitle: "Your top songs, artists, albums and genres"
                ) {
                    EmptyView()
                }
            }
            .buttonStyle(.plain)
        }
        rows.row("Work Out Genres", "genres", "musicbrainz", "last.fm", "lastfm", "replay",
                 "chart", "artist", "privacy", "local", AppLanguage.text("Genre sources", bundle: rows.languageBundle)) {
            ReplayGenrePreferences(enabled: $replayGenres, loginPresented: $loginPresented)
        }
        rows.row("Export Data", "export", "backup", "json", "data", "history", "reset", "erase", "privacy") {
            Button {
                pendingBackup = nil
                backupPassword = ""
                backupPrompt = true
            } label: {
                SettingsLine(
                    glyph: .export,
                    title: "Export Data",
                    subtitle: backupNote ?? "Encrypted settings, addons and listening history"
                ) {
                    if backupBusy { ProgressView() }
                }
            }
            .buttonStyle(.plain)
            .disabled(backupBusy)
        }
        rows.row("Import Data", "import", "backup", "restore", "data", "reset", "erase") {
            Button {
                confirmImport = true
            } label: {
                SettingsLine(
                    glyph: .importData,
                    title: "Import Data",
                    subtitle: backupNote ?? "Encrypted settings, addons and listening history"
                ) {
                    if backupBusy { ProgressView() }
                }
            }
            .buttonStyle(.plain)
            .disabled(backupBusy)
        }
    }

    // MARK: - Miscellaneous

    func buildMiscellaneousRows(_ rows: inout SettingsRows) {
        rows.row("Play Next on Swipe", "swipe", "queue", "next", "gesture", "song") {
            SettingsToggleLine(
                glyph: .swipe,
                title: "Play Next on Swipe",
                subtitle: swipeNext
                    ? "Swiping a song plays it next"
                    : "Swiping a song adds it to the end of the queue when disabled",
                isOn: $swipeNext
            )
        }
        rows.row("Don’t Repeat Songs in Current Session", "repeat", "suggestions", "autoplay", "session", "duplicate") {
            SettingsToggleLine(
                glyph: .dontRepeat,
                title: "Don’t Repeat Songs in Current Session",
                subtitle: "AutoPlay won’t suggest a song already played or suggested this session",
                isOn: $dontRepeat
            )
        }
        rows.row("Hide Volume Bar", "volume", "bar", "slider", "player", "hide") {
            SettingsToggleLine(
                glyph: .hideVolume,
                title: "Hide Volume Bar",
                subtitle: "Removes the volume slider from the main player",
                isOn: $hideVolume
            )
        }
        rows.row("Hide Song Status", "song status", "playing from", "played by", "caption", "hide", "player") {
            SettingsToggleLine(
                glyph: .songStatus,
                title: "Hide Song Status",
                subtitle: "Hides the “Playing from” caption on the main player",
                isOn: $hideSongStatus
            )
        }
        #if os(iOS)
        rows.row("Hide Status Bar in Player", "status bar", "immersive", "fullscreen", "player") {
            SettingsToggleLine(
                glyph: .hideVolume,
                title: "Hide Status Bar in Player",
                subtitle: "Hides the iPhone status bar while Now Playing is open",
                isOn: $hidePlayerStatusBar
            )
        }
        #endif
        rows.row("Show Queue History", "queue", "history", "previously played", "player") {
            SettingsToggleLine(
                glyph: .dontRepeat,
                title: "Show Queue History",
                subtitle: "Shows tracks already played above Now Playing in the queue",
                isOn: $showQueueHistory
            )
        }
        #if os(macOS)
        rows.row("Stop When Backgrounded", "background", "stop", "pause", "close", "quit") {
            SettingsToggleLine(
                glyph: .video,
                title: "Stop When Backgrounded",
                subtitle: "Pauses playback when BitChord is hidden or deactivated on Mac; closing a window uses its own setting",
                isOn: $stopBackground
            )
        }
        rows.row("Stop Music on Close", "close", "window", "quit", "pause", "stop") {
            SettingsToggleLine(
                glyph: .video,
                title: "Stop Music on Close",
                subtitle: "Pauses playback when the main window closes",
                isOn: $stopMusicOnClose
            )
        }
        #endif
        rows.row("Listen together", "listen together", "party", "jam", "invite", "party code", "party server",
                 "in sync", "synchronise", "synchronize") {
            PushLink {
                ListenTogetherView()
            } label: {
                SettingsLine(
                    glyph: .listenTogether,
                    title: "Listen together",
                    subtitle: listenTogetherSubtitle,
                    badge: partyBadge
                ) {
                    EmptyView()
                }
            }
        }
        rows.row("Spotify Canvas", "spotify", "canvas", "sp_dc", "cookie", "motion art") {
            PushLink {
                SpotifyCanvasAuthView(cookie: $spotifyCookie)
            } label: {
                SettingsLine(
                    glyph: .canvas,
                    title: "Spotify Canvas",
                    subtitle: spotifyCookie.isEmpty ? "Optional sp_dc cookie for motion art" : "Cookie saved"
                ) {
                    EmptyView()
                }
            }
        }
        rows.row("App Language", "language", "locale", "translate", "english", "spanish", "french", "german", "portuguese", "hindi", "japanese", "korean", "chinese") {
            Picker(selection: Binding(
                get: { appModel.appLanguage },
                set: { appModel.appLanguage = $0 }
            )) {
                Text("System").tag("")
                ForEach(AppLanguage.choices, id: \.self) { code in
                    Text(verbatim: AppLanguage.name(code)).tag(code)
                }
            } label: {
                SettingsLine(glyph: .theme, title: "App Language", subtitle: "Follows system unless you pick one") {
                    EmptyView()
                }
            }
        }
    }

    // MARK: - Advanced options

    func buildAdvancedRows(_ rows: inout SettingsRows) {
        rows.row("Smart Version Alignment", "version", "alignment", "waveform", "sync", "switch", "audio",
                 "video", "intro", "skit", "codec", "bitrate") {
            SettingsToggleLine(
                glyph: .align,
                title: "Smart Version Alignment",
                subtitle: "Keeps your place when switching between versions of a track",
                isOn: $smartAlign
            )
        }
    }

    // MARK: - About

    func buildAboutRows(_ rows: inout SettingsRows) {
        rows.row("Engine", "native core", "version", "engine") {
            LabeledContent("Engine", value: "native-core v\(coreVersion())")
        }
        rows.row("Logic Core", "logic core", "kotlin", "version") {
            LabeledContent("Logic Core", value: GreetingKt.sharedGreeting())
        }
        rows.row("Version", "version", "build", "release", "credits", "licence", "license",
                 "acknowledgements", "privacy policy") {
            LabeledContent("Version", value: update.currentVersion)
        }
        rows.row("Diagnostics", "debug", "log", "report", "diagnostics") {
            PushLink("Diagnostics") { DiagnosticReportsView() }
        }
        buildUpdateRows(&rows)
        rows.row("GitHub", "github", "source", "code", "repository") {
            Link("GitHub", destination: URL(string: "https://github.com/flyingsquirrel0419/BitChord")!)
        }
        rows.row("Developer", "developer", "author", "github") {
            Link("Developer", destination: URL(string: "https://github.com/flyingsquirrel0419")!)
        }
        rows.row("Open-source licenses", "open source", "licenses", "license", "acknowledgements", "third party") {
            PushLink {
                LicenseAcknowledgementsView()
            } label: {
                SettingsLine(
                    glyph: .sources,
                    title: "Open-source licenses",
                    subtitle: "Third-party software, models and asset notices"
                ) {
                    EmptyView()
                }
            }
        }
        rows.row("Discord", "discord", "community", "chat") {
            Link("Discord", destination: URL(string: "https://discord.gg/pDdKfrdHY6")!)
        }
    }

    private func buildUpdateRows(_ rows: inout SettingsRows) {
        rows.row("Version & Updates", "update", "newer", "release", "version", "build", "install", "ipa", "dmg", "sparkle") {
            PushLink { UpdatesSettingsPage() } label: {
                SettingsLine(glyph: .update, title: "Version & Updates", subtitle: update.currentVersion) { EmptyView() }
            }
        }
    }

    var loginSheet: some View {
        NavigationStack {
            YtMusicLoginView(
                onCaptured: { session, done in
                    auth.accept(session) { accepted in
                        if accepted { loginPresented = false }
                        done(accepted)
                    }
                },
                onDismiss: { loginPresented = false }
            )
        }
        #if os(macOS)
        .frame(minWidth: 720, minHeight: 640)
        #endif
    }
}

private struct ReplayGenrePreferences: View {
    @Binding var enabled: Bool
    @Binding var loginPresented: Bool
    @AppStorage(ReplayGenres.Provider.musicBrainz.consentKey) private var musicBrainz = false
    @AppStorage(ReplayGenres.Provider.lastFM.consentKey) private var lastFM = false
    @State private var hasKey = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsToggleLine(glyph: .genres, title: "Work Out Genres", isOn: $enabled)
            if enabled {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Genre sources", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityAddTraits(.isHeader)
                    Text("Replay reads local tags first. For missing genres, it sends artist names to the services you enable, in order.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Divider()
                    source("MusicBrainz", symbol: "music.note.list", color: .indigo,
                           detail: "No API key needed", selection: $musicBrainz)
                    Divider()
                    source("Last.fm", symbol: "waveform", color: .red,
                           detail: hasKey ? nil : "Requires a Last.fm API key", selection: $lastFM)
                        .disabled(!hasKey && !lastFM)
                    if !hasKey {
                        PushLink {
                            AccountIntegrationsView(loginPresented: $loginPresented)
                        } label: {
                            Label("Account & Integrations", systemImage: "key.fill")
                                .font(.subheadline.weight(.medium))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(14)
                .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                .padding(.bottom, 6)
                .onAppear { hasKey = ArtistFacts.hasLastFMKey }
            }
        }
        .onChange(of: enabled) { _, on in
            if !on {
                musicBrainz = false
                lastFM = false
                ListeningStore.shared.knownGenres = [:]
            }
        }
        .onChange(of: musicBrainz) { _, _ in ListeningStore.shared.knownGenres = [:] }
        .onChange(of: lastFM) { _, _ in ListeningStore.shared.knownGenres = [:] }
    }

    private func source(_ name: String, symbol: String, color: Color,
                        detail: LocalizedStringKey?, selection: Binding<Bool>) -> some View {
        Toggle(isOn: selection) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(color)
                    .frame(width: 34, height: 34)
                    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: name).font(.body.weight(.medium))
                    if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .frame(minHeight: 44)
    }
}
