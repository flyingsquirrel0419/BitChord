import Foundation
import Darwin
import BitChordShared

extension Notification.Name {
    static let discordGatewayStatusChanged = Notification.Name("BitChordDiscordGatewayStatusChanged")
}

/// Discord user gateway — IDENTIFY + OP 3 presence, heartbeat from HELLO.
///
/// Discord drops gateway connections as a matter of course: it asks clients to
/// reconnect (op 7), invalidates sessions (op 9), and a Mac that sleeps or changes
/// network loses the socket without either. Recoverable failures reconnect; a
/// permanent protocol error stops instead of looping. The current track is
/// sent again after READY on a recovered session.
final class DiscordGateway: NSObject, URLSessionWebSocketDelegate {
    static let shared = DiscordGateway()
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var heartbeat: Timer?
    private var reconnectTimer: Timer?
    private var seq: Int64?
    private var token: String?
    private var blockedToken: String?
    /// Presence sent before IDENTIFY is answered gets the socket closed with 4003,
    /// so updates wait for READY.
    private var ready = false
    /// No ACK for the previous beat means the connection is a zombie.
    private var awaitingAck = false
    /// The latest presence, re-sent after every READY.
    private var lastPresence: String?
    private var lastThumbnail: String?
    private var artworkTask: URLSessionDataTask?
    private var artworkPaths: [String: String] = [:]
    private var retryArtworkAfter = Date.distantPast
    private var failures = 0
    private var retryExponent = 0
    /// Bumped on every connect, so callbacks from a socket already replaced are ignored.
    private var generation = 0
    private var receivedHello = false
    private(set) var connectionStatus = "Disconnected"
    private var oversizedReceiveFailures = 0
    private static let maxGatewayMessageBytes = 16 * 1024 * 1024

    /// Close codes after which reconnecting cannot help: a bad token or a
    /// rejected IDENTIFY will be rejected again.
    private static let fatalCloseCodes: Set<Int> = [4004, 4010, 4011, 4012, 4013, 4014]

    private func setConnectionStatus(_ status: String) {
        connectionStatus = status
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .discordGatewayStatusChanged, object: nil)
        }
    }

    func connect(token: String) {
        guard token != blockedToken else { return }
        // Startup and the account screen can both request the same connection.
        // Replacing it here would discard a presence queued while it connects.
        if self.token == token, task != nil || reconnectTimer != nil { return }
        disconnect()
        self.token = token
        failures = 0
        retryExponent = 0
        oversizedReceiveFailures = 0
        setConnectionStatus("Connecting")
        PlaybackDebugLog.shared.record("Discord gateway connecting")
        open()
    }

    func disconnect() {
        blockedToken = nil
        token = nil
        lastPresence = nil
        lastThumbnail = nil
        artworkPaths.removeAll()
        tearDown()
        setConnectionStatus("Disconnected")
    }

    func updatePresence(title: String, artist: String, album: String?, positionMs: Int64, durationMs: Int64, speed: Float, videoId: String?, thumbnailUrl: String?) {
        guard token != nil else { return }
        let payload = DiscordBridge.shared.presencePayload(
            title: title, artist: artist, album: album,
            positionMs: positionMs, durationMs: durationMs, speed: speed, videoId: videoId,
            thumbnailUrl: thumbnailUrl
        )
        lastThumbnail = thumbnailUrl
        lastPresence = payload
        if ready { sendPresence(payload) }
    }

    private func open() {
        tearDown()
        guard token != nil else { return }
        setConnectionStatus("Connecting")
        generation += 1
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        let url = URL(string: "wss://gateway.discord.gg/?v=9&encoding=json")!
        let t = session.webSocketTask(with: url)
        // READY can include a large initial guild list. Foundation's default
        // receive limit is smaller than that payload and reports EMSGSIZE.
        // Keep a finite cap rather than allowing unbounded gateway messages.
        t.maximumMessageSize = Self.maxGatewayMessageBytes
        self.session = session
        task = t
        t.resume()
        listen(generation)
    }

    private func tearDown() {
        heartbeat?.invalidate()
        heartbeat = nil
        reconnectTimer?.invalidate()
        reconnectTimer = nil
        artworkTask?.cancel()
        artworkTask = nil
        ready = false
        receivedHello = false
        awaitingAck = false
        seq = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        session?.finishTasksAndInvalidate()
        session = nil
    }

    /// Reconnects after a growing pause — 2s, 4s, 8s… up to a minute — so an outage
    /// is not met with a connection attempt every heartbeat.
    private func scheduleReconnect(closeCode: Int? = nil) {
        if let closeCode, Self.fatalCloseCodes.contains(closeCode) {
            DebugLog.shared.w(message: "Discord closed the gateway with \(closeCode); not reconnecting")
            PlaybackDebugLog.shared.record("Discord gateway rejected connection closeCode=\(closeCode)")
            stopForPermanentFailure()
            return
        }
        guard token != nil, reconnectTimer == nil else { return }
        if failures >= 8 {
            PlaybackDebugLog.shared.record("Discord gateway failed repeatedly before READY; automatic reconnect stopped")
            stopForPermanentFailure()
            return
        }
        tearDown()
        failures += 1
        setConnectionStatus("Retrying")
        retryExponent = min(6, retryExponent + 1)
        let delay = min(60, pow(2, Double(retryExponent)))
        PlaybackDebugLog.shared.record("Discord gateway reconnect scheduled closeStatus=\(closeCode.map(String.init) ?? "unknown") delay=\(Int(delay))s")
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.reconnectTimer = nil
            self?.open()
        }
    }

    private func listen(_ generation: Int) {
        task?.receive { [weak self] result in
            guard let self, generation == self.generation else { return }
            switch result {
            case .failure(let error):
                let nsError = error as NSError
                PlaybackDebugLog.shared.record("Discord gateway receive failed domain=\(nsError.domain) errno=\(nsError.code) closeStatus=\(self.task?.closeCode.rawValue ?? -1) hello=\(self.receivedHello) ready=\(self.ready)")
                if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(EMSGSIZE) {
                    self.oversizedReceiveFailures += 1
                    if self.oversizedReceiveFailures >= 2 {
                        PlaybackDebugLog.shared.record("Discord gateway message exceeds bounded receive limit; automatic reconnect stopped")
                        self.stopForPermanentFailure()
                        return
                    }
                }
                self.scheduleReconnect(closeCode: self.task?.closeCode.rawValue)
            case .success(let message):
                switch message {
                case .string(let text):
                    self.handle(text)
                case .data(let data):
                    // This endpoint requests JSON without zlib-stream. A
                    // binary UTF-8 frame can still be read; an unexpected
                    // compressed frame cannot be parsed as JSON, so stop
                    // instead of silently waiting forever for READY.
                    guard let text = String(data: data, encoding: .utf8) else {
                        PlaybackDebugLog.shared.record("Discord gateway received unsupported binary frame size=\(data.count); automatic reconnect stopped")
                        self.stopForPermanentFailure()
                        return
                    }
                    self.handle(text)
                @unknown default:
                    PlaybackDebugLog.shared.record("Discord gateway received unknown frame; automatic reconnect stopped")
                    self.stopForPermanentFailure()
                    return
                }
                if generation == self.generation { self.listen(generation) }
            }
        }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        guard webSocketTask === task else { return }
        PlaybackDebugLog.shared.record("Discord gateway closed status=\(closeCode.rawValue) hello=\(receivedHello) ready=\(ready)")
        scheduleReconnect(closeCode: closeCode.rawValue)
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let s = obj["s"] as? Int { seq = Swift.Int64(s) }
        switch obj["op"] as? Int {
        case 10:
            guard let d = obj["d"] as? [String: Any], let interval = d["heartbeat_interval"] as? Double,
                  let token else { return }
            PlaybackDebugLog.shared.record("Discord gateway hello received")
            receivedHello = true
            startHeartbeat(interval / 1000)
            send(DiscordBridge.shared.identifyPayload(token: token))
        case 0 where obj["t"] as? String == "READY":
            ready = true
            failures = 0
            oversizedReceiveFailures = 0
            setConnectionStatus("Ready")
            PlaybackDebugLog.shared.record("Discord gateway ready queuedPresence=\(lastPresence != nil)")
            if let lastPresence { sendPresence(lastPresence) }
        case 1:
            beat()
        case 11:
            // READY alone is common on short-lived connections. Wait for a live heartbeat.
            if ready && awaitingAck { retryExponent = 0 }
            awaitingAck = false
        case 7, 9:
            // Reconnect (7) or invalid session (9). This client never resumes, so
            // both mean a fresh IDENTIFY on a new socket.
            scheduleReconnect()
        default:
            break
        }
    }

    private func startHeartbeat(_ seconds: Double) {
        heartbeat?.invalidate()
        awaitingAck = false
        heartbeat = Timer.scheduledTimer(withTimeInterval: max(5, seconds), repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.awaitingAck {
                self.scheduleReconnect()
                return
            }
            self.beat()
        }
    }

    private func stopForPermanentFailure() {
        blockedToken = token
        token = nil
        lastPresence = nil
        lastThumbnail = nil
        artworkPaths.removeAll()
        tearDown()
        setConnectionStatus("Stopped · reconnect manually")
    }

    private func beat() {
        awaitingAck = true
        send(seq.map { DiscordBridge.shared.heartbeatPayload(seq: $0) } ?? "{\"op\":1,\"d\":null}")
    }

    private func send(_ text: String) {
        task?.send(.string(text)) { error in
            guard let error else { return }
            let nsError = error as NSError
            PlaybackDebugLog.shared.record("Discord gateway send failed domain=\(nsError.domain) code=\(nsError.code)")
        }
    }

    private func sendPresence(_ payload: String) {
        artworkTask?.cancel()
        artworkTask = nil
        guard let cover = DiscordArtwork(payload, thumbnail: lastThumbnail), let token, let session,
              let endpoint = URL(string: "https://discord.com/api/v10/applications/\(cover.application)/external-assets") else {
            send(payload)
            PlaybackDebugLog.shared.record("Discord presence sent without proxy-eligible artwork")
            return
        }
        if let path = artworkPaths[cover.url], let cached = cover.replacingImage(path: path) {
            send(cached)
            PlaybackDebugLog.shared.record("Discord artwork proxy cache hit")
            return
        }
        guard Date() >= retryArtworkAfter else { send(payload); return }
        var request = URLRequest(url: endpoint, timeoutInterval: 4)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue(token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["urls": cover.urls])
        let connection = generation
        artworkTask = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self, self.ready, self.generation == connection,
                  self.lastPresence == payload, (error as? URLError)?.code != .cancelled else { return }
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if status == 429 {
                let delay = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
                self.retryArtworkAfter = Date().addingTimeInterval(max(1, delay))
            }
            if (200..<300).contains(status), let data, let path = cover.path(from: data),
               let resolved = cover.replacingImage(path: path) {
                if self.artworkPaths.count >= 64 { self.artworkPaths.removeAll() }
                self.artworkPaths[cover.url] = path
                self.send(resolved)
                PlaybackDebugLog.shared.record("Discord artwork proxy resolved HTTP \(status)")
            } else {
                self.send(payload)
                PlaybackDebugLog.shared.record("Discord artwork proxy unavailable HTTP \(status), using public URL")
            }
        }
        artworkTask?.resume()
    }
}
