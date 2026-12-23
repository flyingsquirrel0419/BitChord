#if os(iOS)
import CryptoKit
@preconcurrency import Network
import Security
import SwiftUI

// One trusted desktop. Only replace its key after code confirmation and sealed Ready.
private enum ConnectTrust {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.bitchord.connect.v1",
         kSecAttrAccount as String: "desktop"]
    }

    static func read() throws -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw ConnectFailure.storage }
        return data
    }

    static func save(_ data: Data) throws {
        let fields: [String: Any] = [kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(fields) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ConnectFailure.storage }
    }

    static func forget() -> Bool {
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

@MainActor @Observable
final class ConnectSession {
    private enum Phase { case hello, offer, confirm, proof, connected }
    private var phase = Phase.hello
    private var listener: NWListener?
    private var socket: NWConnection?
    private var deadline: Task<Void, Never>?
    private var channel: ConnectChannel?
    private var peerID = ""
    private var nonces = Data()
    private var newTrust: Data?
    private var timing: Double?
    private var pendingID: String?
    private var requestedPlay = false
    private weak var player: PlaybackController?
    private let deviceID: String
    private var name: String { UIDevice.current.model }
    private(set) var peer = ""
    private(set) var code = ""
    private(set) var failed = false
    private(set) var trusted = false
    private(set) var title = ""
    private(set) var playing = false
    private(set) var duration = 0.0
    private(set) var position = 0.0
    var connected: Bool { phase == .connected }
    var pending: Bool { pendingID != nil }

    init() {
        let key = "connect.deviceID"
        deviceID = UserDefaults.standard.string(forKey: key) ??
            SHA256.hash(data: Data(UUID().uuidString.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(deviceID, forKey: key)
    }

    func start() {
        stop()
        failed = false
        do {
            trusted = try ConnectTrust.read() != nil
            let options = NWProtocolWebSocket.Options()
            options.autoReplyPing = true
            options.maximumMessageSize = 512 * 1024
            let parameters = NWParameters.tcp
            parameters.requiredInterfaceType = .wifi
            parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
            let server = try NWListener(using: parameters, on: 47231)
            listener = server
            let txt = NetService.data(fromTXTRecord: [
                "id": Data(deviceID.utf8), "v": Data("1".utf8), "platform": Data("ios".utf8)
            ])
            server.service = NWListener.Service(name: name, type: "_bitchord._tcp", txtRecord: txt)
            // Both listener handlers are delivered on the main queue passed to start below.
            server.stateUpdateHandler = { [weak self, weak server] state in
                MainActor.assumeIsolated {
                    guard let self, let server, self.listener === server else { return }
                    switch state {
                    case .failed, .waiting: self.fail()
                    case .ready: PlaybackDebugLog.shared.record("Connect listening")
                    default: break
                    }
                }
            }
            server.newConnectionHandler = { [weak self, weak server] connection in
                MainActor.assumeIsolated {
                    guard let self, let server, self.listener === server, self.socket == nil else {
                        connection.cancel()
                        return
                    }
                    self.socket = connection
                    self.timing = PlaybackDebugLog.beginTiming()
                    self.timeout(12)
                    connection.start(queue: .main)
                    self.receive(connection)
                }
            }
            server.start(queue: .main)
        } catch { fail() }
    }

    func stop() {
        deadline?.cancel()
        listener?.cancel()
        listener = nil
        socket?.cancel()
        socket = nil
        phase = .hello
        channel = nil
        newTrust = nil
        code = ""
        peer = ""
        title = ""
        duration = 0
        position = 0
        playing = false
        pendingID = nil
        player = nil
    }

    func forget() {
        stop()
        if ConnectTrust.forget() { start() } else { fail() }
    }

    private func fail() {
        PlaybackDebugLog.shared.record("Connect closed phase=\(phase) pending=\(pending)")
        stop()
        failed = true
    }

    private func timeout(_ seconds: Int) {
        deadline?.cancel()
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.fail()
        }
    }

    private func receive(_ connection: NWConnection) {
        connection.receiveMessage { [weak self, weak connection] data, context, complete, error in
            guard let self, let connection, self.socket === connection else { return }
            guard error == nil, complete,
                  let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                    as? NWProtocolWebSocket.Metadata else { self.fail(); return }
            do {
                switch metadata.opcode {
                case .text, .binary:
                    try self.handle(data ?? Data(), binary: metadata.opcode == .binary)
                case .ping, .pong: break
                default: throw ConnectFailure.invalid
                }
                self.receive(connection)
            } catch { self.fail() }
        }
    }

    private func send(_ data: Data, clear: Bool = false) throws {
        guard let socket else { throw ConnectFailure.invalid }
        let payload: Data
        if clear { payload = data }
        else {
            guard let sealed = try channel?.seal(data) else { throw ConnectFailure.invalid }
            payload = sealed
        }
        let metadata = NWProtocolWebSocket.Metadata(opcode: clear ? .text : .binary)
        let context = NWConnection.ContentContext(identifier: "connect", metadata: [metadata])
        socket.send(content: payload, contentContext: context, isComplete: true,
                    completion: .contentProcessed { [weak self, weak socket] error in
            guard error != nil, let self, let socket, self.socket === socket else { return }
            self.fail()
        })
    }

    private func message(_ fields: [String: Any], clear: Bool = false) throws {
        try send(JSONSerialization.data(withJSONObject: fields), clear: clear)
    }

    private func handle(_ frame: Data, binary: Bool) throws {
        let data: Data
        if binary {
            guard phase == .offer || phase == .proof || connected,
                  let opened = try channel?.open(frame) else { throw ConnectFailure.invalid }
            data = opened
        } else {
            guard phase == .hello || phase == .offer, frame.count <= 4096 else { throw ConnectFailure.invalid }
            data = frame
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["t"] as? String else { throw ConnectFailure.invalid }
        switch (phase, type) {
        case (.hello, "hello"):
            guard json["v"] as? Int == 1, let id = json["id"] as? String, !id.isEmpty,
                  id.utf8.count <= 128, !id.contains("\0"),
                  let nonce = json["nonce"] as? String, let client = Data(base64Encoded: nonce),
                  client.count == 16 else { throw ConnectFailure.invalid }
            peerID = id
            peer = String((json["name"] as? String ?? "PC").prefix(64))
            let server = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
            nonces = client + server
            if let saved = try ConnectTrust.read(), saved.dropLast(32).elementsEqual(id.utf8) {
                channel = ConnectChannel(key: Data(saved.suffix(32)), nonces: nonces)
            }
            try message(["t": "hello", "v": 1, "id": deviceID, "name": name, "platform": "ios",
                         "form": UIDevice.current.userInterfaceIdiom == .pad ? "tablet" : "phone",
                         "app": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
                         "nonce": server.base64EncodedString(), "known": channel != nil], clear: true)
            phase = .offer
        case (.offer, "pair") where !binary:
            guard let pub = json["pub"] as? String, let peerKey = Data(base64Encoded: pub),
                  peerKey.count == 65 else { throw ConnectFailure.invalid }
            let own = P256.KeyAgreement.PrivateKey()
            let pair = try ConnectChannel.pair(client: peerID, server: deviceID, nonces: nonces,
                                               peer: peerKey, own: own)
            newTrust = Data(peerID.utf8) + pair.key
            channel = ConnectChannel(key: pair.key, nonces: nonces)
            phase = .confirm
            code = pair.code
            timeout(60)
            try message(["t": "pair", "pub": own.publicKey.x963Representation.base64EncodedString()], clear: true)
        case (.offer, "ready"), (.proof, "ready"):
            guard binary else { throw ConnectFailure.invalid }
            if let newTrust {
                try ConnectTrust.save(newTrust)
                self.newTrust = nil
                trusted = true
            } else { try message(["t": "ready", "name": name]) }
            phase = .connected
            deadline?.cancel()
            PlaybackDebugLog.finish(timing, "Connect ready")
            try message(["t": "state", "active": false, "playing": false])
        case (.connected, "ping"):
            if let at = json["at"] as? Int { try message(["t": "pong", "at": at]) }
        case (.connected, "state"):
            let active = json["active"] as? Bool == true
            let track = json["track"] as? [String: Any]
            title = active ? track?["title"] as? String ?? "" : ""
            playing = active && json["playing"] as? Bool == true
            duration = active ? max(0, json["durationMs"] as? Double ?? 0) : 0
            position = min(duration, max(0, json["positionMs"] as? Double ?? 0))
            if let pendingID, active, playing == requestedPlay, track?["id"] as? String == pendingID,
               json["buffering"] as? Bool != true, let player,
               let current = player.current, ConnectLoad.portableID(current) == pendingID {
                if playing && (player.isPlaying || player.isBuffering) { player.pausePlayback() }
                self.pendingID = nil
                deadline?.cancel()
                PlaybackDebugLog.finish(timing, "Connect transferred")
            }
        case (.connected, "error"): throw ConnectFailure.invalid
        case (.connected, "load"): try message(["t": "error", "code": "unplayable"])
        case (.connected, _): break
        default: throw ConnectFailure.invalid
        }
    }

    func accept() {
        guard phase == .confirm else { return }
        code = ""
        phase = .proof
        timeout(12)
        do { try message(["t": "ready", "name": name]) } catch { fail() }
    }

    func transfer(_ controller: PlaybackController) {
        guard connected, !pending, !DirectListening.shared.following,
              let current = controller.current,
              let load = ConnectLoad(queue: controller.queue, current: controller.playingIndex,
                                     seconds: controller.playbackPosition, playing: controller.isPlaying || controller.isBuffering,
                                     mode: String(describing: controller.repeatMode), shuffle: controller.shuffleEnabled),
              ConnectLoad.portableID(current) == load.tracks[load.index].id else { return }
        timing = PlaybackDebugLog.beginTiming()
        player = controller
        pendingID = load.tracks[load.index].id
        requestedPlay = load.playing
        timeout(25)
        do { try send(JSONEncoder().encode(load)) } catch { fail() }
    }

    func control(_ action: String, seek: Double? = nil) {
        guard connected, !pending else { return }
        var fields: [String: Any] = ["t": "control", "action": action]
        if let seek { fields["positionMs"] = Int(min(1e12, max(0, seek))) }
        do { try message(fields) } catch { fail() }
    }
}
#endif
