#if os(iOS)
import Foundation
import Observation
import WebKit
import UIKit
import BitChordShared

@MainActor @Observable
final class DirectListening: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = DirectListening()
    private(set) var hosting = false
    private(set) var active = false
    private(set) var ready = false
    private(set) var listeners = 0
    private(set) var isPublic = false
    private(set) var publicName = ""
    private(set) var listed = false
    private(set) var capacity = 0
    private(set) var window: RoomQueueWindow?
    private(set) var songs: [DirectSong] = []
    private(set) var coverData: Data?
    @ObservationIgnored private var coverTask: Task<Void, Never>?
    @ObservationIgnored private var coverURL: String?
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

    var following: Bool { active && ready && !broadcasting }
    private(set) var broadcasting = false
    private(set) var locked = false
    private(set) var offerID: String?
    private(set) var requested = false
    private(set) var playing = false
    private(set) var buffering = false
    private(set) var hasPrevious = false
    private(set) var hasNext = false
    private(set) var supportsSelection = false
    private(set) var supportsPlayNextBatch = false
    private(set) var position = 0.0
    private(set) var duration = 0.0
    private(set) var lyricClock = RoomLyricsClock()

    func lyricPosition(at now: Date) -> Double {
        lyricClock.position(at: now, seconds: position, duration: duration, running: playing && !buffering)
    }
    private(set) var notice = ""
    @ObservationIgnored private var hideNotice: Task<Void, Never>?

    private func announce(_ code: String) {
        let language = PlatformSettings.shared.getString(key: "app_language", default: "")
        let bundle = AppLanguage.bundle(language) ?? .main
        switch code {
        case "queued": notice = "Song added to the queue."
        case "queuedBatch": notice = String(localized: "Songs added to the queue.", bundle: bundle)
        case "batchUpdate": notice = String(localized: "Update the shared player to queue collections.", bundle: bundle)
        case "batchLimit": notice = String(localized: "This collection is too large to queue at once.", bundle: bundle)
        case "busy": notice = "Another add-on search is running. Try again shortly."
        case "missing": notice = "No matching song on the shared player’s add-ons."
        case "declined": notice = "Sharing request declined or another request is pending."
        case "locked": notice = "The host has locked playback."
        case "update": notice = "Update the shared player to select songs directly."
        case "local": notice = "Share your player first to add local music."
        default: return
        }
        if broadcasting { call("publish('notice',value)", ["value": code]) }
        hideNotice?.cancel()
        hideNotice = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            self?.notice = ""
        }
    }

    var canControl: Bool { hosting || broadcasting || !locked }
    private var invite: DirectInvite?
    @ObservationIgnored private weak var controller: PlaybackController?
    @ObservationIgnored private var web: WKWebView?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var pump: Task<Void, Never>?
    @ObservationIgnored private var activation: Task<Void, Never>?
    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored private var pendingPlayNow = false
    @ObservationIgnored private var receiver: DirectAudioPlayer?
    @ObservationIgnored private var lastPacket = Date.distantPast

    func attach(_ player: PlaybackController) { controller = player }

    func start(host: Bool, publicly: Bool = false, name: String = "", limit: Int = 99) {
        guard !active, PartyCoordinator.shared.membership == nil else { return }
        failure = nil
        hosting = host
        stage = "start"
        guard controller != nil else { failed(.startup); return }
        guard let room = host ? DirectInvite(isPublic: publicly) : DirectInvite(input) else {
            failed(.invite)
            return
        }
        guard let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "DirectListening") else {
            failed(.startup)
            return
        }
        if host { input = "" }
        if host && publicly && !PublicRoom.validName(name) { failed(.startup); return }
        isPublic = room.isPublic
        locked = isPublic
        publicName = isPublic ? name : ""
        capacity = host ? min(99, max(2, limit)) : 0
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
        let restoreLyrics = following
        stopAudio()
        broadcasting = false
        show(DirectFrame(songs: [], playing: false, position: 0), reset: true)
        locked = false
        offerID = nil
        requested = false
        failure = nil
        stage = "idle"
        timeout?.cancel()
        web?.configuration.userContentController.removeScriptMessageHandler(forName: "direct")
        web?.navigationDelegate = nil
        web?.evaluateJavaScript("stopListing?.(); if (peer) peer.destroy()")
        web = nil
        isPublic = false
        publicName = ""
        capacity = 0
        listed = false
        invite = nil
        hosting = false
        active = false
        ready = false
        listeners = 0
        message = ""
        if restoreLyrics { controller?.reloadPlayerLyrics() }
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
        case "audioDrops":
            if let count = body["count"] as? Int, count > 0 {
                PlaybackDebugLog.shared.record("Direct audio relay droppedDeliveries=\(count)")
            }
        case "connecting" where !hosting: progress("peer", "Connecting to host…")
        case "channel" where !hosting: progress("channel", "Waiting for playback…")
        case "loaded":
            progress("signaling", hosting ? "Opening room…" : "Finding room…")
            view.callAsyncJavaScript("await start(room,secret,hosting,limit,name,link)",
                arguments: ["room":invite.room, "secret":invite.secret, "hosting":hosting,
                            "limit":capacity, "name":publicName, "link":hosting && isPublic ? invite.link : ""],
                in: nil, in: .page) { [weak self, weak view] result in
                    if case .failure = result, let view, self?.web === view { self?.failed(.startup) }
                }
        case "listing" where hosting && isPublic:
            listed = body["value"] as? Bool ?? false
        case "count" where !hosting:
            guard let value = body["value"] as? [String: Any],
                  let limit = value["limit"] as? Int, (2...99).contains(limit),
                  let count = value["count"] as? Int, (1...limit).contains(count) else { return }
            listeners = count - 1
            capacity = limit
        case "ready" where hosting:
            timeout?.cancel()
            ready = true
            progress("ready", "Room open")
            setSource(local: true, initialHost: true)
        case "joined" where hosting:
            listeners += 1
        case "joined":
            ready = true
            input = ""
            progress("ready", "Connected")
            setSource(local: false)
        case "left" where hosting:
            listeners = max(0, listeners - 1)
            if offerID == (body["id"] as? String) { offerID = nil }
        case "withdraw" where hosting:
            if offerID == (body["id"] as? String) { offerID = nil }
        case "notice" where following:
            if let code = body["value"] as? String { announce(code) }
        case "declined":
            announce("declined")
            requested = false
        case "locked" where !hosting:
            locked = body["value"] as? Bool ?? true
        case "offer" where hosting && !locked:
            offerID = body["id"] as? String
        case "source":
            guard let local = body["local"] as? Bool else { return }
            if local && !hosting && !requested { return }
            offerID = nil
            requested = false
            setSource(local: local)
        case "state" where following:
            guard let frame: DirectFrame = decode(body["value"]), frame.valid else { failed(.invalid); return }
            armTimeout(18)
            show(frame)
            let text = frame.playing && Date().timeIntervalSince(lastPacket) > 4 ? "Waiting for audio…" : "Listening live"
            if message != text { message = text }
        case "audio" where following:
            guard let receiver, let value = body["value"] as? String, value.utf8.count <= 3200,
                  let data = Data(base64Encoded: value), !data.isEmpty else { return }
            lastPacket = Date()
            do { try receiver.append(controller.engine.decodeDirectPacket(packet: data)) }
            catch { failed(.audio) }
        case "control" where broadcasting:
            guard let command: RoomCommand = decode(body["value"]), command.valid else { return }
            perform(command)
        case "failed": failed(DirectFailure(code: body["reason"] as? String, connected: ready))
        default: break
        }
    }

    private func decode<T: Decodable>(_ value: Any?) -> T? {
        guard let object = value as? [String: Any],
              let bytes = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(T.self, from: bytes)
    }

    private func call(_ code: String, _ args: [String: Any] = [:]) {
        web?.callAsyncJavaScript(code, arguments: args, in: nil, in: .page, completionHandler: nil)
    }

    private func send<T: Encodable>(_ model: T, code: String) {
        guard let data = try? JSONEncoder().encode(model),
              let value = try? JSONSerialization.jsonObject(with: data) else { return }
        call(code, ["value":value])
    }

    private func stopAudio() {
        hideNotice?.cancel()
        notice = ""
        pump?.cancel()
        activation?.cancel()
        lookup?.cancel()
        lookup = nil
        pendingPlayNow = false
        receiver?.stop()
        receiver = nil
        controller?.engine.setDirectAudio(enabled: false)
        _ = controller?.engine.decodeDirectPacket(packet: Data())
    }

    private func setSource(local: Bool, initialHost: Bool = false) {
        guard let player = controller else { return }
        stopAudio()
        timeout?.cancel()
        PlaybackDebugLog.shared.record("Direct listening audio source local=\(local)")
        broadcasting = local
        show(DirectFrame(songs: [], playing: false, position: 0), reset: true)
        if !initialHost { player.reloadPlayerLyrics() }
        if !local {
            player.withLocalIntentSuppressed { player.pauseForBackground() }
            armTimeout(18)
            message = "Waiting for audio…"
            lastPacket = .distantPast
            activation = Task { [weak self] in
                do {
                    _ = try await AudioSessionManager.activate()
                    guard !Task.isCancelled else { return }
                    guard let self else { return }
                    self.receiver = DirectAudioPlayer()
                    self.receiver?.expectingAudio = self.playing && !self.buffering
                } catch {
                    if !Task.isCancelled { self?.failed(.audio) }
                }
            }
            return
        }
        message = "Sharing this device"
        let engine = player.engine
        pump = Task { [weak self] in
            var nextUpdate = Date.distantPast
            var enabled = false
            var timing = DirectPacketTiming()
            defer {
                if PlaybackDebugLog.shared.developerEnabled, let stats = timing.flush() { PlaybackDebugLog.shared.record("Direct audio tx \(stats)") }
            }
            while !Task.isCancelled {
                guard let self, self.broadcasting, let player = self.controller else { return }
                let shouldSend = (!self.hosting || self.listeners > 0) && player.isPlaying
                if enabled != shouldSend {
                    engine.setDirectAudio(enabled: shouldSend)
                    enabled = shouldSend
                    timing.resetGap()
                }
                if Date() >= nextUpdate {
                    let frame = self.snapshot(player)
                    self.show(frame)
                    self.send(frame, code: "publish('state',value)")
                    nextUpdate = Date().addingTimeInterval(0.55)
                }
                if enabled {
                    // Catch up after a busy main run loop without flooding WebKit.
                    let packets = await Task.detached(priority: .userInitiated) { () -> [Data] in
                        var batch: [Data] = []
                        for _ in 0..<3 {
                            let packet = engine.directPacket()
                            if packet.isEmpty { break }
                            batch.append(packet)
                        }
                        return batch
                    }.value
                    guard !Task.isCancelled else { return }
                    for data in packets {
                        if PlaybackDebugLog.shared.developerEnabled,
                           let stats = timing.observe(ProcessInfo.processInfo.systemUptime) {
                            PlaybackDebugLog.shared.record("Direct audio tx \(stats)")
                        }
                        self.call("publish('audio',value)", ["value":data.base64EncodedString()])
                    }
                }
                try? await Task.sleep(for: .milliseconds(enabled ? 24 : 120))
            }
        }
    }

    private func show(_ frame: DirectFrame, reset: Bool = false) {
        let songChanged = songs.first != frame.songs.first
        let durationArrived = duration <= 0 && frame.duration > 0
        let current = frame.songs.first
        let artwork = current?.kind == .youtube ? frame.cover?.url : nil
        if reset || songChanged || coverURL != artwork {
            coverTask?.cancel()
            coverTask = nil
            coverURL = artwork
            coverData = nil
            if !reset, following, let current, current.kind == .youtube {
                coverTask = Task { [weak self] in
                    let data = await Self.loadCover(artwork, videoID: current.id)
                    guard !Task.isCancelled else { return }
                    self?.coverData = data
                }
            }
        }
        if window != frame.window { window = frame.window }
        if songs != frame.songs { songs = frame.songs }
        playing = frame.playing
        buffering = frame.buffering ?? false
        receiver?.expectingAudio = playing && !buffering
        hasPrevious = frame.hasPrevious ?? !frame.songs.isEmpty
        hasNext = frame.hasNext ?? (frame.songs.count > 1)
        supportsSelection = frame.supportsSelection == true
        supportsPlayNextBatch = frame.supportsPlayNextBatch == true
        position = frame.position
        duration = frame.duration
        lyricClock = RoomLyricsClock(anchor: Date(), rate: frame.rate ?? 1)
        if !reset && following && (songChanged || durationArrived) { controller?.reloadPlayerLyrics() }
    }

    private nonisolated static func loadCover(_ artwork: String?, videoID: String) async -> Data? {
        if let artwork, let data = await ArtworkRequests.shared.data(url: artwork, headers: [:]) {
            return data
        }
        // Older senders only provide a video ID. Crop once so the sleeve and
        // the continuation below it sample the same pixels.
        let still = "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg"
        guard !Task.isCancelled,
              let data = await ArtworkRequests.shared.cover(original: still, headers: [:]),
              !Task.isCancelled, let image = UIImage(data: data)?.cgImage else { return nil }
        let side = RoomCover.squareSide(width: image.width, height: image.height)
        let bounds = CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2,
                            width: side, height: side)
        guard let square = image.cropping(to: bounds) else { return nil }
        return UIImage(cgImage: square).jpegData(compressionQuality: 0.94)
    }

    private func song(_ entry: QueueEntry) -> DirectSong {
        func short(_ text: String) -> String { String(decoding: text.utf8.prefix(176), as: UTF8.self) }
        let title = short(entry.title.isEmpty || entry.title.contains("://") || entry.title.hasPrefix("/") ? "Audio" : entry.title)
        let artist = short(entry.artist.contains("://") || entry.artist.hasPrefix("/") ? "" : entry.artist)
        if !entry.isLocal, entry.source.hasPrefix("yt:"), let id = entry.videoId {
            let item = DirectSong(id: id, title: title, artist: artist)
            if item.valid { return item }
        }
        // No path, provider key, URL, headers or artwork leaves this device.
        let addon = entry.source.hasPrefix("src:") || entry.source.hasPrefix("saavn:")
        return DirectSong(id: "", title: title, artist: artist, kind: addon ? .addon : .library)
    }

    private func queueWindow(_ player: PlaybackController) -> RoomQueueWindow? {
        let index = player.playingIndex
        guard player.queue.indices.contains(index), player.current != nil else { return nil }
        let visible = player.queue[index...].prefix(8)
        let boundary = visible.dropFirst().firstIndex(where: { $0.fromAutoplay }) ?? visible.endIndex
        return RoomQueueWindow(revision: player.roomQueueRevision, count: visible.count,
                               autoplayStart: boundary - index)
    }

    private func snapshot(_ player: PlaybackController) -> DirectFrame {
        guard let current = player.current else { return DirectFrame(songs: [], playing: false, position: 0, supportsSelection: true, supportsPlayNextBatch: true) }
        let next = player.queue.dropFirst(max(0, player.playingIndex+1)).prefix(7).map { song($0) }
        let first = song(current)
        return DirectFrame(songs: [first] + next, playing: player.isPlaying,
                           position: min(604800, max(0, player.position)), duration: min(604800, max(0, player.duration)),
                           buffering: player.isBuffering, hasPrevious: player.canPlayPrevious,
                           hasNext: player.canPlayNext, supportsSelection: true, supportsPlayNextBatch: true, rate: player.effectivePlaybackRate,
                           cover: first.kind == .youtube ? RoomCover(current.thumbnailUrl) : nil, window: queueWindow(player))
    }

    func setLock(_ value: Bool) {
        guard hosting else { return }
        locked = value
        if value { offerID = nil }
        call("setLocked(value)", ["value":value])
    }

    func offerPlayer() {
        guard following, !hosting, !locked else { return }
        requested = true
        call("offer()")
    }

    func respond(accept: Bool) {
        guard hosting, let id = offerID else { return }
        offerID = nil
        call(accept ? "switchSource(id)" : "decline(id)", ["id":id])
    }

    func returnPlayer() {
        requested = false
        call("returnSource()")
    }

    func command(_ action: RoomCommand.Action, seconds: Double? = nil) {
        route(RoomCommand(action: action, seconds: seconds))
    }

    func editQueue(_ expected: RoomQueueWindow, from: Int, to: Int?) {
        guard following, window == expected, expected.allows(from: from, to: to) else { return }
        route(RoomCommand(action: to == nil ? .remove : .move, offset: from,
                          destination: to, revision: expected.revision))
    }

    func jump(to offset: Int, song: DirectSong) {
        guard supportsSelection else { return }
        route(RoomCommand(action: .jump, song: song, offset: offset))
    }

    func playSelection(_ entry: QueueEntry) {
        guard following else { return }
        guard canControl else { announce("locked"); return }
        let item = song(entry)
        guard item.kind != .library else { announce("local"); return }
        guard supportsSelection else { announce("update"); return }
        route(RoomCommand(action: .playNow, song: item))
    }

    func enqueue(_ entry: QueueEntry, next: Bool = false) {
        guard canControl else { announce("locked"); return }
        if broadcasting {
            if next { controller?.playNext(entry) } else { controller?.addToQueue(entry) }
        } else {
            let item = song(entry)
            guard item.kind != .library else { announce("local"); return }
            route(RoomCommand(action: next ? .playNext : .add, song: item))
        }
    }

    func enqueueNext(_ entries: [QueueEntry]) {
        guard !entries.isEmpty else { return }
        guard entries.count > 1 else { enqueue(entries[0], next: true); return }
        guard canControl else { announce("locked"); return }
        guard supportsPlayNextBatch else { announce("batchUpdate"); return }
        guard entries.count <= RoomCommand.maxPlayNextBatchCount else { announce("batchLimit"); return }
        let batch = entries.map(song)
        guard batch.allSatisfy({ $0.kind != .library }) else { announce("local"); return }
        let command = RoomCommand(action: .playNextBatch, batch: batch)
        guard command.valid else { announce("batchLimit"); return }
        route(command)
    }

    private func route(_ command: RoomCommand) {
        guard ready, canControl, command.valid else { return }
        if broadcasting { perform(command) }
        else { send(command, code: "control(value)") }
    }

    private func insert(_ entry: QueueEntry, next: Bool, immediate: Bool) {
        guard let player = controller else { return }
        let wasEmpty = player.queue.isEmpty
        enqueue(entry, next: next)
        if immediate && !wasEmpty {
            player.playQueueItem(at: player.playingIndex + 1)
        } else if !immediate {
            announce("queued")
        }
    }

    private func perform(_ command: RoomCommand) {
        guard broadcasting, let player = controller else { return }
        // A newer transport choice supersedes a pending play-now search.
        if pendingPlayNow && ![.add, .playNext, .playNextBatch, .move, .remove].contains(command.action) {
            pendingPlayNow = false
            lookup?.cancel()
            lookup = nil
        }
        switch command.action {
        case .move, .remove:
            guard let window = queueWindow(player), let offset = command.editOffset(in: window) else { return }
            let index = player.playingIndex + offset
            if let destination = command.destination {
                player.moveQueueItem(from: index, to: player.playingIndex + destination)
            } else {
                player.removeFromQueue(at: index)
            }
            let frame = snapshot(player)
            show(frame)
            send(frame, code: "publish('state',value)")
        case .play:
            if !player.isPlaying && !player.isBuffering { player.togglePlayPause() }
        case .pause: player.pauseForBackground()
        case .next: player.next()
        case .previous: player.previous()
        case .seek:
            if let target = command.seconds, player.duration > 0 { player.seek(to: min(player.duration, target)) }
        case .jump:
            guard let offset = command.selectedOffset(in: snapshot(player).songs) else { return }
            player.playQueueItem(at: player.playingIndex + offset)
        case .playNextBatch:
            guard let batch = command.batch else { return }
            if batch.allSatisfy({ $0.kind == .youtube }) {
                player.playNext(batch.map { $0.displayEntry })
                announce("queuedBatch")
                return
            }
            guard lookup == nil else { announce("busy"); return }
            lookup = Task { [weak self] in
                let entries = await command.resolvePlayNextBatch { item in
                    if item.kind == .youtube { return item.displayEntry }
                    return await Self.resolveAddon(item)
                }
                guard !Task.isCancelled, let self, self.broadcasting else { return }
                self.lookup = nil
                guard let entries else { self.announce("missing"); return }
                // Do not auto-start a single reversed item on an idle player.
                player.playNext(entries)
                self.announce("queuedBatch")
            }
        case .add, .playNext, .playNow:
            guard let item = command.song else { return }
            let next = command.action != .add
            let immediate = command.action == .playNow
            if item.kind == .youtube {
                insert(item.displayEntry, next: next, immediate: immediate)
            } else if item.kind == .addon {
                guard lookup == nil else { announce("busy"); return }
                // Resolve against the playing device's own enabled addons.
                pendingPlayNow = immediate
                let generation = player.playGeneration
                lookup = Task { [weak self] in
                    let entry = await Self.resolveAddon(item)
                    guard !Task.isCancelled, let self, self.broadcasting else { return }
                    self.lookup = nil
                    self.pendingPlayNow = false
                    guard !immediate || self.controller?.playGeneration == generation else { return }
                    guard let entry else {
                        self.announce("missing")
                        return
                    }
                    self.insert(entry, next: next, immediate: immediate)
                }
            }
        }
    }

    private static func resolveAddon(_ item: DirectSong) async -> QueueEntry? {
        let rows = try? await SourceSearch.shared.addons(item.title + " " + item.artist)
        return rows?.first {
            $0.isTrack && $0.title.localizedCaseInsensitiveCompare(item.title) == .orderedSame &&
            $0.resolvedArtist.localizedCaseInsensitiveCompare(item.artist) == .orderedSame
        }?.asEntry()
    }
}
#endif
