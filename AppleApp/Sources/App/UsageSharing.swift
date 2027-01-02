#if os(iOS)
import Foundation
import UIKit
import BitChordShared
import Observation

private struct UsageReport: Encodable {
    let date, day, week, month, version: String
    let build: UInt32?
    let os: Int
    let device, channel: String
    let first, returning, automix, lyrics: Bool
    let addon: Bool?
    let wifi, mobile, minutes: String
}

private final class UsageRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor @Observable
final class UsageSharing {
    static let shared = UsageSharing()
    private(set) var choice: UsagePeriods?
    @ObservationIgnored private var session: URLSession?
    @ObservationIgnored private var preparing: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var started: TimeInterval?
    @ObservationIgnored private var retryAfter = Date.distantPast
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var playing = false
    private let folder = URL.applicationSupportDirectory.appendingPathComponent("UsageChoice", isDirectory: true)
    private var file: URL { folder.appendingPathComponent("local.json") }
    private init() {
        if let data = try? Data(contentsOf: file) {
            choice = try? JSONDecoder().decode(UsagePeriods.self, from: data)
        }
    }

    @discardableResult private func persist() -> Bool {
        do {
            var directory = folder
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            try JSONEncoder().encode(choice).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            PlaybackDebugLog.shared.record("Usage choice write failed")
            return false
        }
    }

    func setEnabled(_ value: Bool) {
        preparing?.cancel()
        preparing = nil
        session?.invalidateAndCancel()
        session = nil
        timer?.cancel()
        timer = nil
        started = nil
        failures = 0
        retryAfter = .distantPast
        if !value { try? FileManager.default.removeItem(at: file) }
        choice = UsagePeriods(enabled: value)
        guard persist(), value else {
            choice = UsagePeriods()
            return
        }
        playback(playing)
        active()
    }

    func playback(_ running: Bool) {
        playing = running
        guard choice?.enabled == true else { return }
        checkpoint()
        timer?.cancel()
        timer = nil
        started = running ? ProcessInfo.processInfo.systemUptime : nil
        if running {
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                    self?.checkpoint()
                    if UIApplication.shared.applicationState == .active { self?.active() }
                }
            }
        }
    }

    func checkpoint() {
        guard var state = choice, state.enabled else { return }
        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        let delta = started.map { min(90, max(0, uptime - $0)) } ?? 0
        if started != nil { started = uptime }
        let midnight = floor(now.timeIntervalSince1970 / 86400) * 86400
        let today = min(delta, now.timeIntervalSince1970 - midnight)
        state.seconds += delta - today
        state.advance(now)
        state.seconds += today
        choice = state
        persist()
    }

    func active() {
        guard preparing == nil, canSend else { return }
        preparing = Task { @MainActor in
            guard !Task.isCancelled else { return }
            let addon = await Task.detached(priority: .utility) {
                try? SourceRegistry.shared.hasEnabledAddon()
            }.value
            guard !Task.isCancelled else { return }
            preparing = nil
            guard canSend else { return }
            send(addon: addon)
        }
    }

    private var canSend: Bool {
        choice?.enabled == true && session == nil && Date() >= retryAfter &&
            choice?.sent != UsagePeriods.utc(Date())
    }

    private func send(addon: Bool?) {
        checkpoint()
        guard var state = choice else { return }
        state.lastWeek = state.weekStart
        choice = state
        guard persist() else { return }
        let settings = PlatformSettings.shared
        func quality(_ key: String) -> String {
            let value = settings.getString(key: key, default: "LOSSLESS")
            return ["LOW", "MEDIUM", "HIGH", "LOSSLESS"].contains(value) ? value : "unknown"
        }
        let info = Bundle.main.infoDictionary
        let report = UsageReport(date: state.date, day: state.day, week: state.week, month: state.month,
            version: info?["CFBundleShortVersionString"] as? String ?? "0.0.0",
            build: UsagePeriods.buildNumber(info?["CFBundleVersion"] as? String),
            os: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
            device: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone",
            channel: info?["BitChordChannel"] as? String == "preview" ? "preview" : "stable",
            first: state.first, returning: state.returning,
            automix: settings.getBoolean(key: "smart_fade_enabled", default: true),
            lyrics: UserDefaults.standard.bool(forKey: "live_lyrics_enabled"),
            addon: addon,
            wifi: quality("audio_quality_wifi"), mobile: quality("audio_quality_cellular"), minutes: state.minutes)
        var request = URLRequest(url: URL(string: "https://156.228.4.234/v1/usage")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("BitChord", forHTTPHeaderField: "User-Agent")
        request.setValue("*", forHTTPHeaderField: "Accept-Language")
        guard let data = try? JSONEncoder().encode(report) else { return }
        request.httpBody = data
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 12
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let client = URLSession(configuration: config, delegate: UsageRedirectPolicy(), delegateQueue: nil)
        session = client
        let date = state.date
        let start = Date()
        client.dataTask(with: request) { [weak self] _, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 204
            Task { @MainActor in
                guard let self, self.session === client else { return }
                client.finishTasksAndInvalidate()
                self.session = nil
                PlaybackDebugLog.shared.record("Usage accepted=\(ok) retries=\(self.failures) elapsed_ms=\(Int(Date().timeIntervalSince(start)*1000))")
                if ok {
                    self.choice?.sent = date
                    self.choice?.first = false
                    self.failures = 0
                    self.persist()
                } else {
                    self.failures += 1
                    self.retryAfter = Date().addingTimeInterval(self.failures < 3 ? 1800 : 86400)
                }
            }
        }.resume()
    }
}
#endif
