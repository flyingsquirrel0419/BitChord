#if os(iOS)
import SwiftUI
import GoogleCastDynamic

@MainActor
final class CastAudio: ObservableObject {
    static let shared = CastAudio()
    @Published private(set) var active = false
    @Published private(set) var failed = false
    private var server: CastFileServer?
    private var mediaURL: URL?

    static func configure() {
        let criteria = GCKDiscoveryCriteria(applicationID: kGCKDefaultMediaReceiverApplicationID)
        let options = GCKCastOptions(discoveryCriteria: criteria)
        options.startDiscoveryAfterFirstTapOnCastButton = true
        GCKCastContext.setSharedInstanceWith(options)
        GCKCastContext.sharedInstance().useDefaultExpandedMediaControls = true
    }

    var session: GCKCastSession? {
        let manager = GCKCastContext.sharedInstance().sessionManager
        return manager.connectionState == .connected ? manager.currentCastSession : nil
    }

    func cast(_ player: PlaybackController) {
        guard server == nil, let target = session, let peer = target.device.networkAddress.ipAddress,
              let client = target.remoteMediaClient, let entry = player.current,
              entry.id == player.engineLoadedId, !entry.isVideo, !player.followsRoom,
              let path = player.loadedSourcePath, path.hasPrefix("/"),
              player.loadedSourceHeaders.isEmpty else {
            failed = true
            return
        }
        let stream = CastFileServer()
        server = stream
        active = true
        failed = false
        let generation = player.playGeneration
        let started = Date()
        Task {
            var allowed = (entry.source == path && LocalLibrary.shared.tracks.contains { $0.path == path })
                || DownloadStore.shared.items.contains { $0.path == path }
            if !allowed, let id = entry.videoId {
                allowed = await StreamFileCache.shared.path(for: id, allowGrowing: false) == path
            }
            guard server === stream else { return }
            guard allowed else { return finish("unavailable", failed: true) }
            stream.start(path: path, peer: peer) { [stream] url, type in
                Task { @MainActor in
                    guard self.server === stream else { return }
                    guard let url, self.session === target, generation == player.playGeneration,
                          player.loadedSourcePath == path, !player.followsRoom else {
                        return self.finish("setup", failed: true)
                    }
                    guard self.mediaURL == nil else { return }
                    self.mediaURL = url
                    let metadata = GCKMediaMetadata(metadataType: .musicTrack)
                    metadata.setString(entry.title, forKey: kGCKMetadataKeyTitle)
                    metadata.setString(entry.artist, forKey: kGCKMetadataKeyArtist)
                    let media = GCKMediaInformationBuilder(contentURL: url)
                    media.contentType = type
                    media.metadata = metadata
                    let load = GCKMediaLoadRequestDataBuilder()
                    load.mediaInformation = media.build()
                    load.startTime = max(0, player.position)
                    load.autoplay = true
                    _ = client.loadMedia(with: load.build())
                }
            }
            var transferred = false
            while server === stream {
                try? await Task.sleep(for: .milliseconds(500))
                guard server === stream else { return }
                guard session === target else { return finish("disconnected") }
                let status = client.mediaStatus
                let media = status?.mediaInformation
                let ours = mediaURL.map { media?.contentURL == $0 || media?.contentID == $0.absoluteString } ?? false
                if generation != player.playGeneration || player.current?.id != entry.id || player.followsRoom
                    || (transferred && (player.isPlaying || player.isBuffering)) {
                    if ours { _ = client.stop() }
                    return finish("local playback")
                }
                if ours, status?.playerState == .idle {
                    return finish("idle", failed: status?.idleReason == .error)
                }
                if !transferred {
                    if ours, status?.playerState == .playing || status?.playerState == .paused {
                        transferred = true
                        if player.isPlaying { player.pausePlayback() }
                        PlaybackDebugLog.shared.record("Cast started ms=\(Int(Date().timeIntervalSince(started) * 1000))")
                    } else if Date().timeIntervalSince(started) > 25 {
                        if ours { _ = client.stop() }
                        return finish("timeout", failed: true)
                    }
                } else if !ours {
                    return finish("replaced")
                }
            }
        }
    }

    private func finish(_ reason: String, failed: Bool = false) {
        server?.stop()
        server = nil
        mediaURL = nil
        active = false
        self.failed = failed
        PlaybackDebugLog.shared.record("Cast ended reason=\(reason) failed=\(failed)")
    }
}

private struct CastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> GCKUICastButton {
        GCKUICastButton(frame: .zero)
    }
    func updateUIView(_ view: GCKUICastButton, context: Context) {}
}

struct CastOutputSection: View {
    @Environment(PlaybackController.self) private var player
    @ObservedObject private var cast = CastAudio.shared

    var body: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                HStack {
                    Text(verbatim: cast.session?.device.friendlyName ?? "Google Cast")
                    Spacer()
                    CastPicker().frame(width: 44, height: 44)
                }
            }
            if cast.active {
                Button("Cast playback controls") {
                    GCKCastContext.sharedInstance().presentDefaultExpandedMediaControls()
                }
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Button("Cast current track") { cast.cast(player) }
                        .disabled(cast.session == nil || player.followsRoom || player.isBuffering)
                }
            }
            if cast.failed {
                Text("Couldn’t cast this track. Check Wi-Fi and try a local audio file.")
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("The selected device receives the audio file and its tags over Wi-Fi. Keep BitChord open.")
        }
    }
}
#endif
