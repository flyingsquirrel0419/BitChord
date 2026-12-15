#if os(iOS)
import Foundation
import Observation
import WebKit
import BitChordShared

@MainActor @Observable
final class DirectListening: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = DirectListening()
    private(set) var hosting = false
    private(set) var active = false
    private(set) var ready = false
    private(set) var listeners = 0
    private(set) var songs: [DirectSong] = []
    private(set) var message = ""
    private(set) var failure: DirectFailure?
    private(set) var retryHost = false
    private(set) var stage = "idle"
    var input = "" {
        didSet { if oldValue != input && !active { failure = nil } }
    }
    func dismissFailure() { failure = nil }

    private func progress(_ name: String, _ text: String) {
        stage = name
        message = text
        PlaybackDebugLog.shared.record("Direct listening role=\(hosting ? "host" : "guest") stage=\(name)")
    }
    var inviteLink: String? { hosting && ready ? invite?.link : nil }

    var following: Bool { active && !hosting && followed != nil }
    private var invite: DirectInvite?
    @ObservationIgnored private weak var controller: PlaybackController?
    @ObservationIgnored private var web: WKWebView?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var drift = DirectDrift()
    @ObservationIgnored private var followed: String?
    @ObservationIgnored private var hostPaused = false
    @ObservationIgnored private var lastLoad = -Double.infinity

    func attach(_ player: PlaybackController) { controller = player }

    func start(host: Bool) {
        guard !active, PartyCoordinator.shared.membership == nil else { return }
        failure = nil
        hosting = host
        stage = "start"
        guard controller != nil else { failed(.startup); return }
        guard let room = host ? DirectInvite() : DirectInvite(input) else {
            failed(.invite)
            return
        }
        guard let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "DirectListening") else {
            failed(.startup)
            return
        }
        if host { input = "" }
        invite = room
        active = true
        progress("loading", "Starting…")
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.inactiveSchedulingPolicy = .none
        config.userContentController.add(self, name: "direct")
        let view = WKWebView(frame: .zero, configuration: config)
        web = view
        view.navigationDelegate = self
        view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        armTimeout(25)
    }

    private func armTimeout(_ seconds: Int) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, self.active else { return }
            self.failed(self.stage == "loading" ? .startup : .timeout)
        }
    }

    func leave() {
        failure = nil
        stage = "idle"
        timeout?.cancel()
        web?.configuration.userContentController.removeScriptMessageHandler(forName: "direct")
        web?.navigationDelegate = nil
        web?.evaluateJavaScript("if (peer) peer.destroy()")
        web = nil
        invite = nil
        hosting = false
        active = false
        ready = false
        listeners = 0
        songs = []
        message = ""
        followed = nil
        hostPaused = false
        lastLoad = -.infinity
        drift = DirectDrift()
    }

    private func failed(_ reason: DirectFailure) {
        let host = hosting
        let link = invite?.link
        PlaybackDebugLog.shared.record("Direct listening role=\(host ? "host" : "guest") stage=\(stage) error=\(reason.rawValue)")
        leave()
        if !host, let link, input.isEmpty { input = link }
        retryHost = host
        failure = reason
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === web { failed(.interrupted) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === web { failed(.startup) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView === web { failed(.startup) }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive event: WKScriptMessage) {
        guard let view = web, event.webView === view, event.frameInfo.isMainFrame,
              let body = event.body as? [String: Any], let kind = body["event"] as? String,
              let controller, let invite else { return }
        guard PartyCoordinator.shared.membership == nil else { leave(); return }
        switch kind {
        case "connecting" where !hosting: progress("peer", "Connecting to host…")
        case "channel" where !hosting: progress("channel", "Waiting for playback…")
        case "loaded":
            progress("signaling", hosting ? "Opening room…" : "Finding room…")
            view.callAsyncJavaScript("await start(room,secret,hosting)",
                arguments: ["room":invite.room, "secret":invite.secret, "hosting":hosting],
                in: nil, in: .page) { [weak self, weak view] result in
                    if case .failure = result, let view, self?.web === view { self?.failed(.startup) }
                }
        case "ready" where hosting:
            timeout?.cancel()
            ready = true
            progress("ready", "Room open")
        case "joined" where hosting: listeners += 1
        case "left" where hosting: listeners = max(0, listeners - 1)
        case "request" where hosting:
            guard let id = body["id"] as? String, let nonce = body["nonce"] as? String,
                  let bytes = try? JSONEncoder().encode(snapshot(controller)),
                  let frame = try? JSONSerialization.jsonObject(with: bytes) else { return }
            view.callAsyncJavaScript("await reply(id,nonce,frame)", arguments: ["id":id,"nonce":nonce,"frame":frame],
                                     in: nil, in: .page, completionHandler: nil)
        case "state" where !hosting:
            guard let object = body["snapshot"] as? [String:Any], let rtt = body["rtt"] as? Double,
                  let data = try? JSONSerialization.data(withJSONObject: object),
                  let frame = try? JSONDecoder().decode(DirectFrame.self, from: data),
                  let target = frame.target(rtt: rtt) else { failed(.invalid); return }
            if !ready {
                progress("ready", "Connected")
                if input == invite.link || DirectInvite(input) == invite { input = "" }
            }
            armTimeout(15)
            ready = true
            if songs != frame.songs { songs = frame.songs }
            controller.withLocalIntentSuppressed { follow(frame, target: target, player: controller) }
        case "failed": failed(DirectFailure(code: body["reason"] as? String, connected: ready))
        default: break
        }
    }

    private func snapshot(_ player: PlaybackController) -> DirectFrame {
        func song(_ entry: QueueEntry) -> DirectSong? {
            guard !entry.isLocal, entry.source.hasPrefix("yt:"), let id = entry.videoId else { return nil }
            let item = DirectSong(id: id, title: String(decoding: entry.title.utf8.prefix(252), as: UTF8.self),
                                  artist: String(decoding: entry.artist.utf8.prefix(252), as: UTF8.self))
            return item.valid ? item : nil
        }
        guard let current = player.current, let track = song(current) else {
            return DirectFrame(songs: [], playing: false, position: 0)
        }
        let next = player.queue.dropFirst(max(0, player.playingIndex+1)).prefix(5).compactMap(song)
        return DirectFrame(songs: [track] + next, playing: player.isPlaying, position: max(0, player.position))
    }

    private func follow(_ frame: DirectFrame, target: Double, player: PlaybackController) {
        guard !player.wasInterrupted else { failed(.interrupted); return }
        let now = ProcessInfo.processInfo.systemUptime
        guard let track = frame.songs.first, frame.playing else {
            hostPaused = true
            if followed != nil, player.isPlaying || player.isBuffering { player.togglePlayPause() }
            message = frame.songs.isEmpty ? "Waiting for a YouTube track" : "Host paused"
            return
        }
        if followed != track.id || player.current?.source != "yt:" + track.id {
            guard followed != track.id || now - lastLoad > 10 else { return }
            hostPaused = false
            followed = track.id
            lastLoad = now
            drift = DirectDrift()
            message = "Loading…"
            let entry = QueueEntry.youtube(videoId: track.id, title: track.title, artist: track.artist,
                                          thumbnailUrl: "https://i.ytimg.com/vi/\(track.id)/hqdefault.jpg")
            player.play([entry], at: 0)
            return
        }
        guard !player.isBuffering else { return }
        if !player.isPlaying {
            guard hostPaused else {
                if now - lastLoad > 5 { message = "Playback stopped. Leave and rejoin to retry." }
                return
            }
            player.togglePlayPause()
        } else if drift.needsSeek(target: target, actual: player.position, now: now) {
            player.seek(to: target)
        }
        hostPaused = false
        if message != "Following host" { message = "Following host" }
    }
}
#endif
