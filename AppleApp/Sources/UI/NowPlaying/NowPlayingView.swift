import SwiftUI
import BitChordShared
import UniformTypeIdentifiers
import AVKit
import CoreImage
import CoreImage.CIFilterBuiltins
#if os(iOS)
import UIKit
import AVFAudio
#else
import AppKit
#endif

/// Full Now Playing (UI spec §3.3). On macOS this *is* the window: traffic
/// lights stay, back / volume / AirPlay live in the real toolbar, and the
/// wash shows through a hidden title. On iOS the full-screen player zooms from the mini
/// player. Swipe down on the iPhone artwork or the iPad grabber to dismiss.
struct NowPlayingView: View {
    @Environment(PlaybackController.self) var controller
    @Environment(AppModel.self) var appModel
    @Environment(PartyStore.self) var party
    @Environment(\.dismiss) var dismiss
    #if os(iOS)
    @AppStorage("hide_player_handle") var hidePlayerHandle = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @Environment(AuthController.self) var auth
    @Environment(ToastCenter.self) private var toast
    // Upstream restores the last expanded-player surface and starts on MAIN
    // for a fresh install. Persisting this here also keeps rotation/reopening
    // from unexpectedly dropping a listener into lyrics.
    @State var pane: PlayerPane = PlayerPane.restored
    #if os(macOS)
    /// The trailing spacer that puts AirPlay as far from the right edge as
    /// Back is from the left.
    @State var trailingInset: CGFloat = 0
    #endif
    @State var lyricsControlsOpen = true
    @State var lyricsControlActivity = 0
    @State var lyricsScrubbing = false
    @State var volumeDragging = false
    @State var showMixView = false
    @State var showSpeedPitch = false
    @State var showOutputDevice = false
    @State var confirmAudioMixing = false
    /// The same switch as Settings ▸ Playback ▸ Show Music Videos, flipped
    /// from the pill while the track plays.
    @AppStorage("show_music_videos") var showMusicVideos = false
    /// The one sung line under the title. Off leaves the player to the
    /// artwork, credits and controls; the lyrics pane is untouched.
    @AppStorage("player_lyric_line") var showsLyricLine = true
    @AppStorage("hide_status_bar_in_player") private var hideStatusBarInPlayer = false
    @State var showRoomSettings = false
    /// Blur radius for the fullscreen Canvas backdrop behind the lyrics pane.
    @AppStorage("canvas_backdrop_blur") var canvasBackdropBlur: Double = 30
    /// Whether the animated Canvas backdrop is shown behind the lyrics pane.
    @AppStorage("canvas_backdrop_enabled") var canvasBackdropEnabled = true
    @State var showPipeline = false
    @State var showLyricsOffset = false
    @State var showLyricsSources = false
    enum LyricsToolDestination { case source, timing }
    @State var showKaraoke = false
    @State var showLyricsTools = false
    @State var lyricsToolDestination: LyricsToolDestination?
    /// Lyric share-picking, driven from the lyrics header: upstream's header
    /// three-dot becomes the way in (and the way out) of picking lines for a
    /// share card while the lyrics pane is up.
    @State var sharePicking = false
    /// Whether the title is crawling, so the artist line waits a beat behind it.
    @State var titleCrawls = false
    /// The offset, held here so a change re-renders the lyrics without the sheet
    /// being open. The notification is the signal; this is the value it carries.
    @State var lyricsOffsetMs: Int32 = LyricsOffsetBridge.offsetMs()

    var body: some View {
        // The platform split has to close *inside* a `Group`: a `#if` in a view
        // builder is two statements, and the `.sheet` after it has nothing to
        // attach to. Both branches present the same readout.
        Group {
            #if os(macOS)
            macOSBody
            #else
            iOSBody
            #endif
        }
        #if os(iOS)
        .modifier(PlayerIdleTimer(playing: controller.playerPlaying))
        .statusBarHidden(hideStatusBarInPlayer)
        .overlay(alignment: .top) {
            let notice = DirectListening.shared.notice
            if !notice.isEmpty {
                Text(notice).font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 10).padding(.horizontal, 16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal, 24).padding(.top, 48)
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .sheet(isPresented: $showRoomSettings) {
            NavigationStack {
                ListenTogetherView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showRoomSettings = false }
                        }
                    }
            }
        }
        #endif
        .sheet(isPresented: $showPipeline) {
            AudioPipelineSheet()
        }
        #if os(iOS)
        .confirmationDialog("Play alongside other apps?", isPresented: $confirmAudioMixing) {
            Button("Enable audio mixing") { controller.setMixWithOtherAudio(true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("iOS may show another app in Lock Screen and Control Center while audio mixing is enabled. Turn mixing off to give BitChord audio priority.")
        }
        #endif
        .sheet(isPresented: $showOutputDevice) {
            OutputDeviceSheet()
                .environment(controller)
        }
        .sheet(isPresented: $showKaraoke) { KaraokePanel() }
        .sheet(isPresented: $showLyricsTools, onDismiss: {
            let destination = lyricsToolDestination
            lyricsToolDestination = nil
            switch destination {
            case .source: showLyricsSources = true
            case .timing: showLyricsOffset = true
            case nil: break
            }
        }) {
            lyricsToolsSheet
        }
        .sheet(isPresented: $showLyricsOffset) {
            LyricsOffsetSheet()
                .environment(controller)
        }
        .sheet(isPresented: $showLyricsSources) {
            // Upstream's status row opens the per-track provider picker
            // (NowPlayingScreen.kt:1970): the picker is about THIS track's
            // lyric, and the sources settings stay in Settings.
            LyricsProviderSheet()
        }
        .sheet(isPresented: $showMixView) { MixView().environment(controller) }
        .sheet(isPresented: $showSpeedPitch) {
            SpeedPitchSheet()
                .environment(controller)
        }
        // The offset is adjusted *against the track playing*, so the effect has to
        // be visible while the sheet is still open — a control that only took
        // hold on the next track could not be aimed at anything.
        .onReceive(NotificationCenter.default.publisher(for: .lyricsOffsetChanged)) { _ in
            lyricsOffsetMs = LyricsOffsetBridge.offsetMs()
        }
        .onChange(of: appModel.queueRevealRequested) { _, requested in
            if requested {
                withAnimation(.easeInOut(duration: 0.2)) { pane = .queue }
                appModel.queueRevealRequested = false
            }
        }
        .onChange(of: appModel.lyricsRevealRequested) { _, requested in
            if requested {
                withAnimation(.easeInOut(duration: 0.2)) { pane = .lyrics }
                appModel.lyricsRevealRequested = false
            }
        }
        .onChange(of: pane) { _, value in
            PlatformSettings.shared.putString(key: "last_player_screen", value: value.persistedValue)
            if value == .lyrics {
                lyricsControlsOpen = true
                lyricsControlActivity += 1
            }
        }
        .task(id: lyricsControlActivity) {
            while pane == .lyrics, lyricsControlsOpen {
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    return
                }
                guard !Task.isCancelled, pane == .lyrics, lyricsControlsOpen else { return }
                if lyricsScrubbing { continue }
                withAnimation(.easeInOut(duration: 0.22)) { lyricsControlsOpen = false }
                return
            }
        }
    }

    /// Upstream uses a cropped, pre-blurred cover behind lyrics and queue, and
    /// throughout landscape / tablet playback. The phone's main player keeps
    /// its seam-aware artwork mesh behind the edge-to-edge sleeve.
    func usesBlurredArtworkBackdrop(width: CGFloat, height: CGFloat) -> Bool {
        pane != .main || PlayerLayout.takesLandscapeShape(width: width, height: height) ||
            width >= PlayerLayout.tabletMinWidth || videoShowing
    }

    /// A music video is on screen. The phone's backdrop is then the blurred
    /// sleeve, as on Mac and iPad: the cover continued under the hero fought
    /// the video for contrast.
    var videoShowing: Bool {
        !controller.followsRoom && showMusicVideos && VideoPlayback.shared.showsVideo
    }

    /// A regular-width window: an iPad, or a Max phone on its side. The player
    /// lays out for the room it has, not for the device's name.
    var isIPad: Bool {
        #if os(iOS)
        sizeClass == .regular
        #else
        false
        #endif
    }

    var keepsLyricsPlaybackDeckVisible: Bool {
        #if os(iOS)
        isIPad
        #else
        true
        #endif
    }

    var showsPlaybackStatusLine: Bool { true }

    // iOS only — macOS has its own window-toolbar back button, in
    // `macPlayerToolbar`.
    #if os(iOS)
    @ToolbarContentBuilder
    private var playerToolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if #available(iOS 26.0, *) {
                Button(role: .close) { dismiss() }
            } else {
                Button("Close", systemImage: "xmark") { dismiss() }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            AirPlayRouteButton()
                .frame(width: 22, height: 22)
                .help("AirPlay")
        }
    }
    #endif

    /// Upstream `AppSettings.fullBleedArtwork`: the portrait sleeve runs as a
    /// full-bleed banner rather than a card.
    var fullBleedOn: Bool {
        PlatformSettings.shared.getBoolean(key: "full_bleed_artwork", default: true)
    }

    /// Upstream `AppSettings.hideSongStatus`: hides the playback-origin
    /// caption / nerd line under the credits.
    private var hideSongStatus: Bool {
        PlatformSettings.shared.getBoolean(key: "hide_song_status", default: false)
    }

    /// Upstream `AppSettings.legacyMeshGradient`: the backdrop renders a single
    /// static wash instead of animated blobs.
    private var legacyMesh: Bool {
        PlatformSettings.shared.getBoolean(key: "legacy_mesh_gradient", default: false)
    }

    /// The playback-origin caption under the credits: upstream's
    /// `playbackOriginText` ("Playing from …"), falling back to the nerd line
    /// while a lossless lookup is still racing. Nil when hidden or unknown.
    var songStatusLine: String? {
        guard !hideSongStatus else { return nil }
        #if os(iOS)
        if controller.followsRoom {
            let room = DirectListening.shared
            return room.canControl ? "Party · Live" : "Party · Locked"
        }
        #endif
        var parts: [String] = []
        // Put the verified format first so long provider names cannot truncate it.
        let dolby = controller.dolbyRenderer?.info.flatMap { DolbySourceFormat(rawValue: $0.codec) }
        if let dolby {
            parts.append(dolby.caption)
        }
        if let source = controller.playbackSourceName { parts.append(source) }
        if dolby == nil, let nerd = controller.nerd {
            parts.append(QualityUpgrade.Format.isLosslessCodec(nerd.codec) ? "Lossless" : nerd.codec)
        }
        if controller.racingLossless { parts.append("Checking for better audio…") }
        #if os(iOS)
        if controller.mixWithOtherAudio { parts.append("Mixing on · Lock Screen controls limited") }
        #endif
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The compact source caption that sits over upstream's full-bleed cover.
    /// Nerd statistics stay in the deck; they are not the origin of playback.
    var playbackOriginCaption: String? {
        #if os(iOS)
        if !hideSongStatus && DirectListening.shared.ready {
            return DirectListening.shared.broadcasting ? "Sharing your player" : "Listening together"
        }
        #endif
        guard !hideSongStatus, let current = controller.current else { return nil }
        if controller.resolvedOrigin[current.id] == .substitute,
           let source = controller.playbackSourceName {
            return "Playing from \(source)"
        }
        if let context = controller.playbackContext, !context.isEmpty {
            return "Playing from \(context)"
        }
        if current.isLocal { return "Playing from Local files" }
        if current.source.hasPrefix("yt:") { return "Playing from YouTube" }
        guard !current.source.isEmpty else { return nil }
        return "Playing from \(current.source)"
    }

    // ---- Shared pieces ------------------------------------------------------

}

/// Which of the three the portrait player is showing.
///
/// Three states, not two, and the third is the important one. Upstream's player
/// has a *main* pane that the artwork fills, and lyrics and queue that replace
/// it; a two-state enum can only ever hold one of the last two at a time and has
/// nowhere to go back to, which is why the artwork has to be a control to close
/// them.
enum PlayerPane {
    case main, lyrics, queue

    static var restored: PlayerPane {
        switch PlatformSettings.shared.getString(key: "last_player_screen", default: "MAIN") {
        case "LYRICS": .lyrics
        case "QUEUE": .queue
        default: .main
        }
    }

    var persistedValue: String {
        switch self {
        case .main: "MAIN"
        case .lyrics: "LYRICS"
        case .queue: "QUEUE"
        }
    }
}

extension View {
    /// Soft shadow so white glyphs stay readable on a bright artwork wash.
    func playerGlyph() -> some View {
        shadow(color: .black.opacity(0.55), radius: 5, y: 1)
    }
}
