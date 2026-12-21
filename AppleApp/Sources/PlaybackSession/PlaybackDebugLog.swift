import Foundation

/// Bounded, sanitized events. Persistence has its own serial queue; callers
/// never write files on an audio callback or wait for disk while recording.
final class PlaybackDebugLog: @unchecked Sendable {
    static let shared = PlaybackDebugLog()
    private let lock = NSLock()
    private var lines: [String] = []
    private let capacity: Int
    private let writer = DispatchQueue(label: "app.bitchord.BitChord.diagnostics", qos: .utility)
    private let directory: URL
    enum Channel { case general, developer }
    enum Health: Equatable {
        case playbackError, recoveryStarted, recovered, interruptionBegan, interruptionEnded
        case underruns(UInt64), environment(rate: UInt32, bitPerfect: Bool)
    }
    static let preference = "diagnostics.developerMode"
    private let defaults: UserDefaults
    private var enabled: Bool
    private var environment: Health?
    private var needsRecovery = false
    private let filename = String(format: "%.6f", Date().timeIntervalSince1970) + "-" + UUID().uuidString + ".log"
    private let limit = 2 * 1024 * 1024
    private var observers: [NSObjectProtocol] = []
    var developerEnabled: Bool { lock.withLock { enabled } }

    init(capacity: Int = 80, directory: URL? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.bool(forKey: Self.preference)
        self.capacity = capacity
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BitChord/Diagnostics", isDirectory: true)
        writer.async { [self] in
            var root = self.directory
            try? FileManager.default.createDirectory(at: folder(.general), withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? root.setResourceValues(values)
            start(.general)
            if developerEnabled { start(.developer) }
        }
        for name in ["NSApplicationWillTerminateNotification", "UIApplicationWillTerminateNotification"] {
            observers.append(NotificationCenter.default.addObserver(forName: .init(name), object: nil, queue: nil) { [weak self] _ in self?.markCleanExit() })
        }
    }
    deinit { for observer in observers { NotificationCenter.default.removeObserver(observer) } }
    // Emit a fixed classification for the known provider message. Never
    // relax the credential filter for arbitrary provider text or headers.
    static func upgradeEvent(_ explanation: String) -> String {
        if explanation == "A preferred source failed while searching or opening its stream. Check the source's connection and authorization." {
            return "quality upgrade: source_error stage=search_or_open"
        }
        return "quality upgrade: " + explanation
    }

    static func sanitize(_ text: String, limit: Int? = 32768) -> String {
        var value = limit.map { String(text.prefix($0)) } ?? text
        let patterns: [(String, String)] = [
            (#"(?im)^.*(?:authorization\s*[:=]|cookie\s*[:=]|set-cookie\s*[:=]).*$"#, "<credential redacted>"),
            (#"(?i)bearer\s+[A-Za-z0-9._~+/=-]+"#, "Bearer <redacted>"),
            (#"(?i)([\"']?(?:access_token|refresh_token|id_token|token|sapisid|sid|authUser|accountId|pageId|dataSyncId|client_secret|code)[\"']?\s*[:=]\s*[\"']?)[^\s,;\"'}]+"#, "$1<redacted>"),
            (#"https?://[^\s\"'<>]+"#, "<url redacted>"),
            (#"(?<![A-Z0-9._%+-])[A-Z0-9._%+-]{1,256}@[A-Z0-9.-]{1,253}\.[A-Z]{2,63}"#, "<email redacted>"),
            (#"/(?:Users|private|var|home|Volumes)/[^\n\"']+"#, "<path redacted>")
        ]
        let sensitive = #"(?im)^.*(?:authorization|cookie|bearer\s|token|password|secret|api[_-]?key|sp_dc|sapisid|sessionid|credential|[?&]sig=).*$"#
        value = value.replacingOccurrences(of: sensitive, with: "<credential redacted>", options: .regularExpression)
        for (pattern, replacement) in patterns {
            if pattern.contains("@["), !value.contains("@") { continue }
            if pattern.contains("authorization"), !value.localizedCaseInsensitiveContains("authorization"), !value.localizedCaseInsensitiveContains("cookie") { continue }
            if pattern.contains("bearer"), !value.localizedCaseInsensitiveContains("bearer") { continue }
            if pattern.contains("https?"), !value.localizedCaseInsensitiveContains("http") { continue }
            if pattern.contains("access_token"), !value.contains("="), !value.contains(":") { continue }
            if pattern.contains("Users|private"), !value.contains("/") { continue }
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                value = regex.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value), withTemplate: replacement)
            }
        }
        return value
    }
    static func compactClientReport(_ message: String) -> String {
        guard let marker = message.range(of: "\n[clients] "), !message[marker.upperBound...].contains("\n") else { return message }
        let items = message[marker.upperBound...].components(separatedBy: ", ")
        var seen = Set<String>()
        let unique = items.filter { seen.insert($0).inserted }
        guard unique.count < items.count else { return message }
        return String(message[..<marker.upperBound]) + unique.joined(separator: ", ") + " (\(items.count - unique.count) duplicates omitted)"
    }

    func setDeveloperEnabled(_ on: Bool) {
        lock.withLock {
            guard enabled != on else { return }
            defaults.set(on, forKey: Self.preference)
            enabled = on
            lines.removeAll()
            if on { writer.async { [self] in start(.developer) } }
        }
    }

    // Only touched on writer. Coalesce polling deltas until a quiet second,
    // preserving the first timestamp and bounding the delay on long drains.
    private var pendingUnderruns: UInt64 = 0
    private var burstStart = Date()
    private var flushWork: DispatchWorkItem?

    private func flushUnderruns() {
        flushWork?.cancel()
        flushWork = nil
        guard pendingUnderruns > 0 else { return }
        append("\(burstStart.ISO8601Format()) \(Health.underruns(pendingUnderruns))\n", to: .general)
        pendingUnderruns = 0
    }

    func health(_ event: Health) {
        writer.async { [self] in
            if case .underruns(let count) = event {
                if pendingUnderruns == 0 { burstStart = Date() }
                pendingUnderruns += count
                flushWork?.cancel()
                if Date().timeIntervalSince(burstStart) >= 10 {
                    flushUnderruns()
                } else {
                    let work = DispatchWorkItem { [weak self] in self?.flushUnderruns() }
                    flushWork = work
                    writer.asyncAfter(deadline: .now() + 1, execute: work)
                }
                return
            }
            flushUnderruns()
            switch event {
            case .playbackError, .recoveryStarted, .interruptionBegan: needsRecovery = true
            case .recovered:
                guard needsRecovery else { return }
                needsRecovery = false
            default: break
            }
            if case .environment = event {
                guard environment != event else { return }
                environment = event
            }
            append("\(Date().ISO8601Format()) \(event)\n", to: .general)
        }
    }

    func record(_ message: @autoclosure () -> String, about mediaId: String? = nil) {
        guard developerEnabled else { return }
        let compact = Self.compactClientReport(Self.sanitize("\(Date().ISO8601Format()) \(mediaId.map { "media=\($0) " } ?? "")\(message())"))
        lock.withLock {
            guard enabled else { return }
            lines.append(compact)
            if lines.count > capacity { lines.removeFirst(lines.count - capacity) }
            writer.async { [self] in append(compact + "\n", to: .developer) }
        }
    }

    func dump() -> String { lock.withLock { enabled ? lines.joined(separator: "\n") : "" } }

    // Pre-split files live directly in the root. Only developer exports read them.
    private func folder(_ channel: Channel) -> URL {
        channel == .general ? directory.appendingPathComponent("General") : directory
    }

    private func files(_ channel: Channel) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder(channel), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "log" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func start(_ channel: Channel) {
        let old = files(channel).filter { $0.lastPathComponent != filename }
        for file in old.dropLast(4) { try? FileManager.default.removeItem(at: file) }
        let info = Bundle.main.infoDictionary
        append("RUN START version=\(info?["CFBundleShortVersionString"] ?? "development") build=\(info?["CFBundleVersion"] ?? "unknown") os=\(ProcessInfo.processInfo.operatingSystemVersionString)\n", to: channel)
    }

    private func append(_ line: String, to channel: Channel) {
        let file = folder(channel).appendingPathComponent(filename)
        let maximum = channel == .general ? limit : 5 * 1024 * 1024
        let data = Data(line.utf8.prefix(maximum / 4))
        do {
            guard FileManager.default.fileExists(atPath: file.path) else {
                try data.write(to: file, options: .atomic)
                return
            }
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            if try handle.seekToEnd() + UInt64(data.count) > UInt64(maximum) {
                let old = try Data(contentsOf: file)
                var compact = Data(old.prefix { $0 != 10 }.prefix(512))
                compact += Data("\nEVENT HISTORY COMPACTED\n".utf8)
                compact += old.suffix(maximum / 2).drop(while: { $0 != 10 })
                compact += data
                try compact.write(to: file, options: .atomic)
            } else { try handle.write(contentsOf: data) }
        } catch { /* Disk failures must not interrupt playback. */ }
    }

    func markCleanExit() {
        writer.sync {
            flushUnderruns()
            append("RUN CLEAN EXIT\n", to: .general)
            if developerEnabled { append("RUN CLEAN EXIT\n", to: .developer) }
        }
    }

    func clear(_ channel: Channel) throws {
        if channel == .developer { lock.withLock { lines.removeAll() } }
        try writer.sync {
            if channel == .general { pendingUnderruns = 0; flushUnderruns() }
            for file in files(channel) { try FileManager.default.removeItem(at: file) }
            if channel == .general { environment = nil }
            if channel == .general || developerEnabled { start(channel) }
        }
    }

    func export(_ channel: Channel, summary: String = "", snapshot: String = "") throws -> URL {
        try writer.sync {
            flushUnderruns()
            var report = "BitChord \(channel) report\n"
            if channel == .developer {
                guard developerEnabled else { throw CocoaError(.fileReadNoPermission) }
                report += Self.sanitize(summary + "\nENGINE SNAPSHOT\n" + snapshot) + "\n"
            }
            for source in [Channel.general, .developer] where source == .general || channel == .developer {
                for file in files(source).suffix(5) {
                    let body = String(decoding: try Data(contentsOf: file), as: UTF8.self)
                    let state = file.lastPathComponent == filename ? "current" :
                        (body.contains("RUN CLEAN EXIT") ? "clean exit" : "interrupted; no clean-exit marker")
                    report += "\n\(source) RUN \(state)\n"
                    report += source == .general ? body : Self.sanitize(body, limit: nil)
                }
            }
            let target = FileManager.default.temporaryDirectory.appendingPathComponent("BitChord-\(channel)-\(UUID()).txt")
            try Data(report.utf8).write(to: target, options: .atomic)
            return target
        }
    }
}

extension PlaybackDebugLog {
    static func beginTiming() -> Double? {
        shared.developerEnabled ? ProcessInfo.processInfo.systemUptime : nil
    }

    static func finish(_ start: Double?, _ operation: @autoclosure () -> String) {
        guard let start else { return }
        shared.record("\(operation()) durationMs=\(Int((ProcessInfo.processInfo.systemUptime - start) * 1000))")
    }
}
