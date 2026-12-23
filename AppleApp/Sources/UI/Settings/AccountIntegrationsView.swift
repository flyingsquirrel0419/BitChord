import SwiftUI
import BitChordShared
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct AccountIntegrationsView: View {
    @Environment(AuthController.self) private var auth
    @Environment(PlaybackController.self) private var controller
    @Binding var loginPresented: Bool
    @State private var showingSignOutConfirmation = false

    @State private var lastFmUser = PlatformSettings.shared.getString(key: "lastfm_username", default: "")
    @State private var lastFmSession = PlatformSettings.shared.getSecret(key: "lastfm_session") ?? ""
    @State private var lastFmEnabled = PlatformSettings.shared.getBoolean(key: "lastfm_enabled", default: false)
    @State private var lastFmScrobble = PlatformSettings.shared.getBoolean(key: "lastfm_scrobble", default: true)
    @State private var lastFmNowPlaying = PlatformSettings.shared.getBoolean(key: "lastfm_nowplaying", default: true)
    @State private var lastFmKey = PlatformSettings.shared.getSecret(key: "lastfm_api_key") ?? ""
    @State private var lastFmSecret = PlatformSettings.shared.getSecret(key: "lastfm_secret") ?? ""
    @State private var lastFmPendingToken: String?
    @State private var lastFmMessage: String?
    @State private var listenToken = PlatformSettings.shared.getSecret(key: "listenbrainz_token") ?? ""
    @State private var listenEnabled = PlatformSettings.shared.getBoolean(key: "listenbrainz_enabled", default: false)
    @State private var scrobbleMin = Double(PlatformSettings.shared.getInt(key: "scrobble_min_duration", default: 30))
    @State private var scrobblePercent = Double(PlatformSettings.shared.getFloat(key: "scrobble_delay_percent", default: 0.5))
    @State private var scrobbleMax = Double(PlatformSettings.shared.getInt(key: "scrobble_delay_seconds", default: 180))
    @State private var scrobblePrimary = PlatformSettings.shared.getString(key: "scrobble_primary_artist", default: "track")

    var body: some View {
        Form {
            // A session that is saved but could not be put back, said out loud.
            //
            // This is the only place it can be seen, and it matters: the failure
            // is invisible everywhere else. The account row says "Not signed in",
            // the library says signed out, and every request goes out anonymous —
            // with nothing on screen to say that a session is *there* and merely
            // unrestored, which is a different thing from never having signed in
            // and the one thing the listener cannot work out for themselves.
            if let reason = auth.sessionUnavailableReason {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(reason)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }
            }
            Section {
                if auth.signedIn {
                    HStack(spacing: 14) {
                        accountAvatar
                        VStack(alignment: .leading, spacing: 3) {
                            Text(auth.accountName ?? "Signed in")
                                .font(.headline)
                            if let email = auth.accountEmail, !email.isEmpty {
                                Text(email)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)

                    // Upstream's `listen_as`, and the reason the account avatar
                    // is not just a picture: a Google account can own several
                    // YouTube channels and they have separate libraries,
                    // histories and scrobbles. Worth a row of its own even with
                    // one channel, because it says which one is in effect —
                    // and with one channel there is nothing to choose, so the
                    // row is hidden rather than shown as a dead end.
                    if (auth.listeningAs?.profiles.count ?? 0) > 1 {
                        PushLink {
                            AccountProfileSheet(scopedAccountId: auth.listeningAs?.id)
                        } label: {
                            SettingsLine(
                                glyph: .listenAs,
                                title: "Listen As",
                                subtitle: auth.listeningAs?.activeProfile?.subtitle
                                    ?? auth.listeningAs?.displayName
                                    ?? "Signed in"
                            ) {
                                EmptyView()
                            }
                        }
                    }
                } else {
                    Button {
                        loginPresented = true
                    } label: {
                        SettingsLine(
                            glyph: .person,
                            title: "Sign In",
                            subtitle: "Get personalized recommendations"
                        ) {
                            EmptyView()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            if auth.signedIn {
                Section {
                    Button("Sign Out", role: .destructive) {
                        showingSignOutConfirmation = true
                    }
                }
            }

            #if DISCORD_SOCIAL_SDK
            DiscordSection()
            #else
            Section("Discord Rich Presence") {
                Text("Music sharing is paused. BitChord no longer uses Discord account tokens. To end a previous session, open Devices in Discord settings.")
            }
            #endif

            Section {
                Toggle(isOn: $listenEnabled) {
                    SettingsLine(
                        glyph: .listenBrainz,
                        title: "ListenBrainz",
                        subtitle: listenEnabled && !listenToken.isEmpty
                            ? "Connected"
                            : "Enter a token to enable"
                    ) {
                        EmptyView()
                    }
                }
                SecureField("User token", text: $listenToken)
                    .textContentType(.password)
                Link("Get a ListenBrainz token", destination: URL(string: "https://listenbrainz.org/settings/")!)
                    .font(.footnote)
                SettingsSliderRow(
                    glyph: .lastFm,
                    title: "Minimum duration",
                    subtitle: "Songs shorter than this won't scrobble",
                    valueText: "\(Int(scrobbleMin))s",
                    value: $scrobbleMin,
                    range: 10...120,
                    step: 5
                )
                SettingsSliderRow(
                    glyph: .lastFm,
                    title: "Scrobble after",
                    subtitle: "Fraction of the track before a scrobble is sent",
                    valueText: "\(Int(scrobblePercent * 100))%",
                    value: $scrobblePercent,
                    range: 0.25...0.9,
                    step: 0.05
                )
                SettingsSliderRow(
                    glyph: .lastFm,
                    title: "Scrobble delay cap",
                    subtitle: "Cap on scrobble delay in seconds",
                    valueText: "\(Int(scrobbleMax))s",
                    value: $scrobbleMax,
                    range: 30...480,
                    step: 10
                )
                Picker(selection: $scrobblePrimary) {
                    Text("Track artist").tag("track")
                    Text("Album artist").tag("album")
                } label: {
                    SettingsLine(
                        glyph: .lastFm,
                        title: "Primary Artist",
                        subtitle: scrobblePrimary == "album"
                            ? "Scrobbles the lead name alone (“A, B & C” as “A”)"
                            : "Scrobbles the full credit as the catalogue gave it"
                    ) {
                        EmptyView()
                    }
                }
            } header: {
                Text("Scrobbling")
            } footer: {
                Text("Scrobble your listens to Last.fm and ListenBrainz.")
            }

            ResonanceSection()

            Section {
                Toggle(isOn: $lastFmEnabled) {
                    SettingsLine(
                        glyph: .lastFm,
                        title: "Last.fm",
                        subtitle: lastFmSession.isEmpty
                            ? "Tap to sign in"
                            : "Signed in as \(lastFmUser)"
                    ) {
                        EmptyView()
                    }
                }
                if lastFmEnabled && !lastFmSession.isEmpty {
                    Toggle("Scrobble Tracks", isOn: $lastFmScrobble)
                    Toggle("Now Playing", isOn: $lastFmNowPlaying)
                    Button("Sign Out of Last.fm", role: .destructive) {
                        lastFmSession = ""
                        lastFmUser = ""
                        lastFmEnabled = false
                        AppSettings.shared.setLastFmSession(value: "")
                        AppSettings.shared.setLastFmUsername(value: "")
                    }
                } else {
                    Button("Authorise Last.fm") { beginLastFmAuthorisation() }
                    if lastFmPendingToken != nil {
                        Button("Complete Last.fm sign in") { completeLastFmAuthorisation() }
                    }
                }
                if let lastFmMessage { Text(lastFmMessage).font(.footnote) }
                TextField("API key", text: $lastFmKey)
                SecureField("Shared secret", text: $lastFmSecret)
            } footer: {
                Text("An API key and shared secret are required to authorise. Don’t share them.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Account & Integrations")
        .modifier(AccountScrobblePersist(
            lastFmEnabled: $lastFmEnabled,
            lastFmScrobble: $lastFmScrobble,
            lastFmNowPlaying: $lastFmNowPlaying,
            lastFmKey: $lastFmKey,
            lastFmSecret: $lastFmSecret,
            listenToken: $listenToken,
            listenEnabled: $listenEnabled,
            scrobblePrimary: $scrobblePrimary,
            controller: controller
        ))
        .modifier(AccountTimingPersist(
            scrobbleMin: $scrobbleMin,
            scrobblePercent: $scrobblePercent,
            scrobbleMax: $scrobbleMax
        ))
        .confirmationDialog(
            "Sign Out",
            isPresented: $showingSignOutConfirmation,
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive, action: auth.signOut)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the shared session from iCloud Keychain. Devices that already adopted it may remain signed in.")
        }
        .onAppear {
            lastFmUser = PlatformSettings.shared.getString(key: "lastfm_username", default: "")
            lastFmSession = PlatformSettings.shared.getSecret(key: "lastfm_session") ?? ""
        }
    }

    private func beginLastFmAuthorisation() {
        lastFmPendingToken = nil
        lastFmMessage = nil
        ScrobbleBridge.shared.lastFmAuthUrl(callback: AuthAdapter { ok, message in
            DispatchQueue.main.async {
                guard ok, let message else {
                    lastFmMessage = message ?? "Could not contact Last.fm."
                    return
                }
                let parts = message.split(separator: "\n", maxSplits: 1).map(String.init)
                guard parts.count == 2, let url = URL(string: parts[0]) else {
                    lastFmMessage = "Last.fm returned an invalid authorisation link."
                    return
                }
                lastFmPendingToken = parts[1]
                lastFmMessage = "Approve access in your browser, then complete sign in here."
                #if os(macOS)
                NSWorkspace.shared.open(url)
                #else
                UIApplication.shared.open(url)
                #endif
            }
        })
    }

    private func completeLastFmAuthorisation() {
        guard let token = lastFmPendingToken else { return }
        ScrobbleBridge.shared.lastFmComplete(token: token, callback: AuthAdapter { ok, message in
            DispatchQueue.main.async {
                guard ok else {
                    lastFmMessage = message ?? "Could not complete Last.fm sign in."
                    return
                }
                lastFmUser = message ?? ""
                lastFmSession = PlatformSettings.shared.getSecret(key: "lastfm_session") ?? ""
                lastFmEnabled = true
                AppSettings.shared.setLastFmEnabled(value: true)
                lastFmPendingToken = nil
                lastFmMessage = nil
            }
        })
    }

    @ViewBuilder
    private var accountAvatar: some View {
        if let url = auth.accountPhotoUrl.flatMap(URL.init(string:)) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                SettingsGlyph(kind: .person)
            }
            .frame(width: 52, height: 52)
            .clipShape(Circle())
        } else {
            SettingsGlyph(kind: .person)
                .scaleEffect(1.4)
        }
    }
}

// MARK: - Lyrics sources

private struct AccountScrobblePersist: ViewModifier {
    @Binding var lastFmEnabled: Bool
    @Binding var lastFmScrobble: Bool
    @Binding var lastFmNowPlaying: Bool
    @Binding var lastFmKey: String
    @Binding var lastFmSecret: String
    @Binding var listenToken: String
    @Binding var listenEnabled: Bool
    @Binding var scrobblePrimary: String
    var controller: PlaybackController

    func body(content: Content) -> some View {
        content
            .onChange(of: lastFmEnabled) { _, value in
                AppSettings.shared.setLastFmEnabled(value: value)
            }
            .onChange(of: lastFmScrobble) { _, value in AppSettings.shared.setLastFmScrobble(value: value) }
            .onChange(of: lastFmNowPlaying) { _, value in AppSettings.shared.setLastFmNowPlaying(value: value) }
            .onChange(of: lastFmKey) { _, value in AppSettings.shared.setLastFmApiKey(value: value) }
            .onChange(of: lastFmSecret) { _, value in AppSettings.shared.setLastFmSecret(value: value) }
            .onChange(of: listenToken) { _, value in AppSettings.shared.setListenBrainzToken(value: value) }
            .onChange(of: scrobblePrimary) { _, value in controller.updateScrobblePrimaryArtist(value) }
            .onChange(of: listenEnabled) { _, value in
                if value && listenToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    listenEnabled = false
                    return
                }
                AppSettings.shared.setListenBrainzEnabled(value: value)
            }
    }
}

private struct AccountTimingPersist: ViewModifier {
    @Binding var scrobbleMin: Double
    @Binding var scrobblePercent: Double
    @Binding var scrobbleMax: Double

    func body(content: Content) -> some View {
        content
            .onChange(of: scrobbleMin) { _, value in AppSettings.shared.setScrobbleMinDuration(value: Swift.Int32(value)) }
            .onChange(of: scrobblePercent) { _, value in AppSettings.shared.setScrobbleDelayPercent(value: Float(value)) }
            .onChange(of: scrobbleMax) { _, value in AppSettings.shared.setScrobbleDelaySeconds(value: Swift.Int32(value)) }
    }
}
