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

// The iPhone and iPad layouts: portrait, two-column and compact landscape.
extension NowPlayingView {
    // ---- The player's arrangements -----------------------------------------
    //
    // Upstream's portrait player is two things, and the port had them the wrong
    // way up. A *pinned bottom deck* — credits, scrubber, transport, toggles —
    // measured at its natural height and fixed to the foot of the screen, and the
    // space above it, which is whatever the artwork or an open panel needs.
    //
    // What this had instead was one `VStack`: the artwork at full size, then
    // everything else crammed beneath it, then lyrics and queue in a fixed
    // 220-point strip. That put the artwork's size in charge of the layout, left
    // the lyrics with a strip too short to read, and moved the transport
    // depending on what was on screen. Pinned to the foot instead, the deck is
    // in the same place on every screen, and all that is left above it is the
    // stage.
    //
    // There are three arrangements, and they are one set of slots arranged
    // differently: the portrait player, the compact two-column player (a short
    // landscape window), and the wide two-column player (the sleeve and the deck
    // beside an open pane — a landscape window, or a regular-width tablet held
    // upright, which is N1).
    //
    // Everything below this comment is shared by both platforms. Only the two
    // bodies and the two toolbars are platform-specific, and they are the
    // arrangement — which is the only thing that should differ.
    #if os(iOS)
    var iOSBody: some View {
        // The cover owns the NavigationStack in PlayerNavigationStack. A second
        // stack here swallowed pushes to artist and album detail pages.
        Group {
            // The arrangement is the only thing that differs between the
            // shapes, so the arrangement is the only thing decided here. Every
            // slot below — the sleeve, the panes, the deck — is built once and
            // used by all of them, which is upstream's arrangement and the
            // reason rotating mid-song carries the open pane, the scrub and the
            // translation mode across instead of resetting them.
            GeometryReader { geo in
                let edgeToEdge = PlayerLayout.extendsArtworkToTop(
                    size: geo.size, tablet: isIPad || NowPlayingTakeover.usesTabletControls,
                    onMain: pane == .main, fullBleed: fullBleedOn, video: videoShowing
                )
                let topExtension = edgeToEdge ? geo.safeAreaInsets.top : 0
                ZStack {
                    MeshBackdrop(seed: controller.playerTrack?.id.hashValue ?? 0, artwork: controller.playerTrack?.artworkData)
                        .ignoresSafeArea()
                    if edgeToEdge {
                        ArtworkContinuation(entry: controller.playerTrack, seam: geo.size.width)
                            .ignoresSafeArea(edges: .bottom)
                    }
                    if usesBlurredArtworkBackdrop(width: geo.size.width, height: geo.size.height) {
                        // The lyrics pane gets the fullscreen Canvas backdrop
                        // when a clip is available; every other surface keeps
                        // the static blurred cover. CanvasBackdrop falls back
                        // to FullArtworkBlurBackdrop internally when the canvas
                        // is missing or disabled.
                        if pane == .lyrics && !controller.followsRoom {
                            CanvasBackdrop(
                                entry: controller.current,
                                canvasURL: controller.canvasBackdropURL,
                                fallbackURL: controller.canvasFallbackURL,
                                isPlaying: controller.isPlaying,
                                blurRadius: canvasBackdropBlur,
                                enabled: canvasBackdropEnabled
                            )
                            .ignoresSafeArea()
                            .transition(.opacity)
                        } else {
                            FullArtworkBlurBackdrop(entry: controller.playerTrack)
                                .ignoresSafeArea()
                                .transition(.opacity)
                        }
                    }

                    // One decision, then one of two arrangements. The
                    // cross-fade is bound to `pane` rather than to the shape,
                    // so rotating still hard-cuts the way it always has.
                    ZStack {
                        if showsTwoColumns(size: geo.size) {
                            twoColumnPlayer(size: geo.size)
                                .transition(.opacity)
                        } else {
                            portraitPlayer
                                .transition(.opacity)
                        }
                    }
                    .animation(isIPad ? .easeInOut(duration: 0.22) : nil, value: pane)
                }
                // Expand the artwork and its continuation together. The overlays
                // remain in the safe area even when the status bar is hidden.
                .frame(width: geo.size.width, height: geo.size.height + topExtension)
                .offset(y: -topExtension)
                .frame(height: geo.size.height, alignment: .top)
                .overlay(alignment: .top) {
                    if edgeToEdge {
                        LinearGradient(
                            colors: [.black.opacity(0.52), .black.opacity(0.40), .clear],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: geo.safeAreaInsets.top + PlayerLayout.closeButtonSide + 40)
                        .offset(y: -geo.safeAreaInsets.top)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .top) {
                    if pane == .main, !isIPad, !showsTwoColumns(size: geo.size),
                       PlayerLayout.usesFullBleedArtwork(width: geo.size.width, preferenceEnabled: fullBleedOn),
                       let caption = playbackOriginCaption {
                        Text(caption)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                            .lineLimit(1)
                            .padding(.horizontal, PlayerLayout.closeButtonSide + 12)
                            .frame(height: PlayerLayout.closeButtonSide)
                            .allowsHitTesting(false)
                    }
                }
            }
            // On iPhone the artwork swipe and close button dismiss the player.
            .overlay(alignment: .top) {
                if NowPlayingTakeover.usesTabletControls {
                    // Keep the VoiceOver target and top-edge gesture when the handle is hidden.
                    Capsule()
                        .fill(Color.white.opacity(hidePlayerHandle ? 0 : 0.35))
                        .frame(width: 42, height: 5)
                        .padding(.top, 10)
                        .accessibilityElement()
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Close player")
                        .accessibilityAction { dismiss() }
                }
            }
            .overlay(alignment: .topLeading) {
                if !NowPlayingTakeover.usesTabletControls {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(.black.opacity(0.48), in: Circle())
                            .frame(width: PlayerLayout.closeButtonSide, height: PlayerLayout.closeButtonSide)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close player")
                    .padding(.leading, 8)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 24)
                    .onEnded { value in
                        guard NowPlayingTakeover.usesTabletControls,
                              value.translation.height > 140,
                              abs(value.translation.width) < 80,
                              value.startLocation.y < 120
                        else { return }
                        dismiss()
                    }
            )
            .toolbar(.hidden, for: .navigationBar)
            .toolbarTitleDisplayMode(.inline)
        }
    }
    #endif

    /// The shape test lives in [PlayerLayout] with the rest of the window rules,
    /// so the thresholds have one definition and can be checked without a window.

    /// Whether the player is arranged as two columns: always in a landscape
    /// window, and in a regular-width window while the lyrics or the queue are
    /// open, where the pane sits beside the sleeve rather than over its stage
    /// (`PlayerLayout.putsPaneBesideStage`, N1).
    ///
    /// The main pane is deliberately not two columns on a tablet held upright:
    /// with neither pane open there is nothing to put in the second column, and
    /// an empty one is dead space beside a sleeve that could have used it. That
    /// leaves the portrait player's main pane — the large sleeve and the pinned
    /// deck — exactly as it is.
    private func showsTwoColumns(size: CGSize) -> Bool {
        if PlayerLayout.takesLandscapeShape(width: size.width, height: size.height) {
            return true
        }
        return pane != .main && PlayerLayout.putsPaneBesideStage(
            width: size.width,
            regularWidth: isIPad
        )
    }

    /// The portrait player: stage above, pinned deck below.
    var portraitPlayer: some View {
        VStack(spacing: 0) {
            stage
                #if os(iOS)
                .padding(.top, PlayerLayout.portraitHeaderInset(
                    showsCloseButton: !NowPlayingTakeover.usesTabletControls, onMain: pane == .main
                ))
                #endif
            #if os(iOS)
            if pane == .main && controller.mixWithOtherAudio {
                Button {
                    controller.setMixWithOtherAudio(false)
                } label: {
                    Label("Audio mixing is on · Turn off for Lock Screen controls", systemImage: "waveform")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
                .padding(.bottom, 8)
                .accessibilityIdentifier("player.disableAudioMixing")
            }
            #endif
            if pane != .lyrics || lyricsControlsOpen || keepsLyricsPlaybackDeckVisible {
                deck
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: lyricsControlsOpen)
    }

    /// The two-column player: the sleeve and the deck on the left, the open pane
    /// on the right.
    ///
    /// A short landscape window takes the compact variant, where the pane's
    /// contents share the right column with the credits and the transport.
    /// Everything else — a landscape iPad or Mac window, and a regular-width iPad
    /// held upright with the lyrics or Up Next open — takes the wide variant:
    /// Apple Music's two-column player, transport always on the left and the pane
    /// on the right.
    func twoColumnPlayer(size: CGSize) -> some View {
        let compact = PlayerLayout.isCompactLandscape(width: size.width, height: size.height)
        let gutter = PlayerLayout.gutter(compact: compact)
        return Group {
            if compact {
                compactLandscapePlayer(size: size, gutter: gutter)
            } else {
                wideTwoColumnPlayer(size: size, gutter: gutter)
            }
        }
    }

    private func compactLandscapePlayer(size: CGSize, gutter: CGFloat) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 12) {
                GeometryReader { geo in
                    artworkStage(
                        side: max(80, min(geo.size.width, geo.size.height)),
                        collapsed: false
                    )
                }
                #if os(iOS)
                .gesture(artworkSwipe)
                #endif
                playerActionRow
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, gutter)

            Group {
                switch pane {
                case .main:
                    VStack(spacing: 14) {
                        creditsRow
                        currentLyricStrip
                        positionControls
                        playerTransport
                    }
                    .transition(.opacity)
                case .lyrics, .queue:
                    panel(showsQueueCurrentTrackHeader: true)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity)
            .animation(.easeInOut(duration: 0.2), value: pane)
        }
        .frame(maxWidth: PlayerLayout.landscapeMaxWidth)
        .frame(maxWidth: .infinity)
    }

    private func wideTwoColumnPlayer(size: CGSize, gutter: CGFloat) -> some View {
#if os(macOS)
        let maximumWidth = PlayerLayout.macLandscapeMaxWidth
        let artworkMaximum: CGFloat = 460
        let artworkHeightFraction: CGFloat = 0.46
        let leftColumnMaximum: CGFloat = 480
#else
        let maximumWidth = PlayerLayout.ipadLandscapeMaxWidth
        let artworkMaximum: CGFloat = 560
        let artworkHeightFraction: CGFloat = 0.58
        let leftColumnMaximum: CGFloat = 600
#endif
        return HStack(spacing: 36) {
            // Left column: Large Album Artwork + Full Transport Deck
            VStack(spacing: 16) {
                Spacer(minLength: 0)

                GeometryReader { geo in
                    let side = min(geo.size.width, geo.size.height)
                    artworkStage(side: max(180, side), collapsed: false)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
                .frame(maxHeight: min(size.height * artworkHeightFraction, artworkMaximum))
                #if os(iOS)
                .gesture(artworkSwipe)
                #endif

                VStack(spacing: 12) {
                    creditsRow

                    // The line being sung, as the phone shows it, while the
                    // lyrics column is closed. With the column open it would
                    // print the same line twice, side by side.
                    if pane != .lyrics {
                        currentLyricStrip
                            .padding(.horizontal, 12)
                    }

                    positionControls
                        .padding(.horizontal, 12)

                    playerTransport

                    #if os(iOS)
                    if !controller.hideVolumeBar {
                        deckVolumeRow
                            .padding(.horizontal, 12)
                    }
                    #endif
                    // The pane-reactive pill lives on every platform: queue
                    // modes in the queue pane, output/party elsewhere. It used
                    // to sit inside the iOS gate below, so macOS never showed
                    // it at all.
                    actionRowPill
                    #if os(iOS)
                    Text(outputCaption)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                        .accessibilityLabel(outputCaption)
                    #endif
                }
                .frame(maxWidth: leftColumnMaximum - 40)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: leftColumnMaximum)
            // No leading inset when the player stands alone: it centers in
            // the full width rather than sitting gutter-shifted.
            .padding(.leading, pane == .main ? 0 : gutter)

            // Right column: Lyrics or Queue — and nothing in the main pane.
            // With neither panel selected the player takes the full width,
            // centered; an empty panel column would just leave dead space.
            if pane != .main {
                Group {
                    if pane == .queue {
                        UpNextPane(
                            showsCurrentTrackHeader: false,
                            onOpenLyrics: { pane = .lyrics }
                        )
                            .transition(.opacity)
                    } else {
                        desktopLyricsPane
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 72)
                .padding(.trailing, gutter)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: maximumWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if pane == .lyrics {
                HStack(spacing: 8) {
                    karaokeButton
                    lyricsToolsButton
                }
                .padding(.trailing, gutter)
                .padding(.top, 18)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            landscapePaneSwitcher
                .padding(.trailing, gutter)
                .padding(.bottom, 12)
        }
        .animation(.easeInOut(duration: 0.2), value: pane)
    }

    private var landscapePaneSwitcher: some View {
        // Two separate buttons with air between them, like Music: lyrics and
        // queue are mutually exclusive in function but not one joined
        // toggle — no shared capsule, no cramped spacing. Each one toggles:
        // tapping the highlighted pane returns to the main player, so the
        // switcher can always reach the neither-selected state.
        HStack(spacing: 18) {
            actionGlyph(.bchLyrics, selected: pane == .lyrics, label: "Lyrics") {
                Haptics.play(.expand)
                pane = pane == .lyrics ? .main : .lyrics
            }
            actionGlyph(.bchQueue, selected: pane == .queue, label: "Up Next") {
                Haptics.play(.expand)
                pane = pane == .queue ? .main : .queue
            }
        }
    }

    @ViewBuilder var karaokeButton: some View {
        if !controller.followsRoom {
            Button {
                Haptics.play(.tap)
                showKaraoke = true
            } label: {
                Image(systemName: controller.karaokeIndicator.symbol)
                    .scaledFont(size: 17, weight: .semibold)
                    .foregroundStyle(controller.karaokeIndicator.warning ? Color.orange : (controller.karaokeEnabled ? Color.mint : Color.white))
                    .frame(width: 42, height: 42)
                    .chromeGlass(in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Karaoke"))
            .accessibilityValue(Text(controller.karaokeIndicator.title))
            .help("Karaoke")
        }
    }

    var lyricsToolsButton: some View {
        Button {
            showLyricsTools = true
        } label: {
            Image(systemName: "wand.and.stars")
                .scaledFont(size: 16, weight: .semibold)
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 42, height: 42)
                .chromeGlass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Lyrics options")
    }

    var lyricsToolsSheet: some View {
        NavigationStack {
            Form {
                #if os(iOS)
                if #available(iOS 26.0, *), UserDefaults.standard.bool(forKey: "live_lyrics_enabled"),
                   UserDefaults.standard.bool(forKey: LiveLyricsController.extendedKey) {
                    let live = LiveLyricsController.shared
                    Button(live.syncSession.requested ? "Stop Lock Screen Sync" : "Start Lock Screen Sync",
                           systemImage: live.syncSession.requested ? "stop.circle" : "waveform.circle") {
                        if live.syncSession.requested { live.syncSession.stop() }
                        else { live.startSync() }
                    }
                }
                #endif
                Section {
                    Button("Change Lyrics Source", systemImage: "text.magnifyingglass") {
                        lyricsToolDestination = .source
                        showLyricsTools = false
                    }
                    Button("Adjust Lyrics Timing", systemImage: "slider.horizontal.2.square") {
                        lyricsToolDestination = .timing
                        showLyricsTools = false
                    }
                }
            }
            .navigationTitle("Lyrics Options")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showLyricsTools = false }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 350, minHeight: 280)
        #endif
    }
}
