import Foundation
import Observation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor @Observable
final class Resonance {
    static let shared = Resonance()
    private static let credential = "resonance.account"
    private static let backlog = "resonance.pending"
    private(set) var account: ResonanceAccount?
    private(set) var enabled = false
    private(set) var failed = false
    @ObservationIgnored private var play = ResonancePlay()
    @ObservationIgnored private var announcement: Task<Void, Never>?
    @ObservationIgnored private var delivery: Task<Void, Never>?

    // A new verified account always gets a fresh ID, even after a key rotation.
    private struct Pending: Codable {
        let accountID: UUID
        let body: Data
        var retries = 0
    }
    @ObservationIgnored private var pending: [Pending] = []

    private init() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "resonance_configured") else { return }
        guard let stored = Keychain.get(Self.credential),
              let saved = try? JSONDecoder().decode(ResonanceAccount.self, from: Data(stored.utf8)) else {
            failed = true
            return
        }
        account = saved
        enabled = defaults.bool(forKey: "resonance_enabled")
        if let data = defaults.data(forKey: Self.backlog),
           let items = try? JSONDecoder().decode([Pending].self, from: data) {
            pending = items.filter { $0.accountID == saved.id }
        }
        flush()
    }

    func connect(_ candidate: ResonanceAccount) async -> Bool {
        let status = await send(candidate, .profile)
        guard !Task.isCancelled, account == nil, (200...299).contains(status),
              let data = try? JSONEncoder().encode(candidate),
              Keychain.put(Self.credential, String(decoding: data, as: UTF8.self)) else { return false }
        account = candidate
        UserDefaults.standard.set(true, forKey: "resonance_configured")
        setEnabled(true)
        return true
    }

    func setEnabled(_ value: Bool) {
        enabled = value && account != nil
        UserDefaults.standard.set(enabled, forKey: "resonance_enabled")
        failed = false
        if enabled {
            flush()
        } else {
            pause()
            delivery?.cancel()
            delivery = nil
        }
    }

    func disconnect() {
        setEnabled(false)
        pending.removeAll()
        persist()
        play = ResonancePlay()
        guard Keychain.clear(Self.credential) else { failed = true; return }
        account = nil
        UserDefaults.standard.removeObject(forKey: "resonance_configured")
    }

    func pause() {
        announcement?.cancel()
        play.pause()
    }

    func resetPlay() {
        announcement?.cancel()
        play = ResonancePlay()
    }

    func update(entry: QueueEntry, position: Double, duration: Double, ended: Bool = false) {
        guard enabled, let account else { return }
        let announce = !ended && play.shouldAnnounce(at: Date())
        let defaults = UserDefaults.standard
        var percent: Int {
            let value = defaults.integer(forKey: "resonance_threshold_percent")
            return value == 0 ? 45 : value
        }
        let listen = play.shouldSubmit(position: position, duration: duration,
                                       percent: percent, ended: ended)
        guard announce || listen else { return }
        let artist = defaults.bool(forKey: "resonance_primary_artist_only")
            ? PlaybackController.leadArtist(entry.artist) : entry.artist
        func payload(_ start: Date?) -> Data? {
            try? JSONEncoder().encode(ResonancePayload(
                artist: artist, track: entry.title, album: entry.albumName,
                duration: duration, position: position, listenStart: start
            ))
        }
        if announce, let body = payload(nil) {
            announcement = Task {
                let status = await send(account, .nowplaying, body)
                if !Task.isCancelled && [401, 403].contains(status) { reject() }
            }
        }
        if listen, let body = payload(play.started) {
            guard pending.count < 200 else {
                PlaybackDebugLog.shared.record("Resonance queue full, dropping new listen")
                failed = true
                return
            }
            pending.append(Pending(accountID: account.id, body: body))
            persist()
            flush()
        }
    }

    private func persist() {
        let data = pending.isEmpty ? nil : try? JSONEncoder().encode(pending)
        UserDefaults.standard.set(data, forKey: Self.backlog)
    }

    private func reject() {
        setEnabled(false)
        failed = true
    }

    private func flush() {
        guard enabled, let account, delivery == nil, !pending.isEmpty else { return }
        delivery = Task {
            while let item = pending.first, !Task.isCancelled {
                let status = await send(account, .listens, item.body, retry: item.retries)
                guard !Task.isCancelled else { return }
                if [401, 403].contains(status) { reject(); return }
                let transient = [0, 408, 429].contains(status) || status >= 500
                if transient && item.retries < 6 {
                    pending[0].retries += 1
                    persist()
                    try? await Task.sleep(for: .seconds(10 << item.retries))
                } else {
                    failed = !(200...299).contains(status)
                    pending.removeFirst()
                    persist()
                }
            }
            if !Task.isCancelled { delivery = nil }
        }
    }

    private func send(_ account: ResonanceAccount, _ endpoint: ResonanceAccount.Endpoint,
                      _ body: Data? = nil, retry: Int = 0) async -> Int {
        guard !Task.isCancelled, let request = account.request(endpoint, body: body) else { return 0 }
        let log = PlaybackDebugLog.shared
        let start = log.developerEnabled ? Date() : nil
        let response = try? await ResonanceHTTP.session.data(for: request)
        let status = (response?.1 as? HTTPURLResponse)?.statusCode ?? 0
        if let start {
            log.record("Resonance \(endpoint.rawValue) status=\(status) retry=\(retry) cancelled=\(Task.isCancelled) ms=\(Int(-start.timeIntervalSinceNow * 1000))")
        }
        return status
    }
}
