import Foundation
#if os(iOS)
import UIKit
#endif

struct PerformanceSession {
    let start = ProcessInfo.processInfo.systemUptime
    var cpuSeconds = 0.0, elapsed = 0.0, peak = 0.0
    var memory = 0, maxMemory = 0, thermal = 0
    var warnings = 0, stalls = 0, underruns: UInt64 = 0
    var latency = 0.0, starts = 0, matches = 0, checks = 0

    var cachedLatency = 0.0, cachedStarts = 0
    var coldResolution = 0.0, coldResolutions = 0
    var lastThermal: Int?
    private var played = 0.0
    private var playingSince: Double?

    mutating func playback(_ playing: Bool, at time: Double) {
        if playing {
            if playingSince == nil { playingSince = time }
        } else if let since = playingSince {
            played += max(0, time - since)
            playingSince = nil
        }
    }

    func playingSeconds(at time: Double) -> Int {
        Int(played + (playingSince.map { max(0, time - $0) } ?? 0))
    }

    mutating func recordLatency(_ ms: Double, cached: Bool, resolution: Double? = nil) {
        latency += ms
        starts += 1
        if cached {
            cachedLatency += ms
            cachedStarts += 1
        } else if let resolution, resolution >= 0, resolution <= ms {
            coldResolution += resolution
            coldResolutions += 1
        }
    }

    mutating func sample(cpu: Double, seconds: Double, mb: Int) {
        guard seconds > 0 else { return }
        elapsed += seconds
        cpuSeconds += cpu
        peak = max(peak, 100 * cpu / seconds)
        memory = mb
        maxMemory = max(maxMemory, memory)
    }

    var summary: String {
        let duration = Int(ProcessInfo.processInfo.systemUptime - start)
        let playback = playingSeconds(at: ProcessInfo.processInfo.systemUptime)
        func breakdown(_ total: Double, _ count: Int) -> String {
            count > 0 ? "\(Int(total / Double(count))) ms (n=\(count))" : "—"
        }
        let average = elapsed > 0 ? String(format: "%.1f%%", 100 * cpuSeconds / elapsed) : "—"
        let latencyText = starts > 0 ? "\(Int(latency / Double(starts))) ms" : "—"
        let sync = checks > 0 ? "\(100 * matches / checks)% (\(matches)/\(checks))" : "—"
        return """
        PERFORMANCE SUMMARY
        Session duration       \(duration / 60)m \(duration % 60)s
        Playback duration      \(playback / 60)m \(playback % 60)s
        CPU average            \(average)
        CPU peak               \(String(format: "%.1f%%", peak))
        Memory current         \(memory) MB
        Memory peak            \(maxMemory) MB
        Thermal peak           \(["Nominal", "Fair", "Serious", "Critical"][min(3, thermal)])
        Memory warnings        \(warnings)
        Audio underruns        \(underruns)
        Main thread stalls     \(stalls)
        Playback latency avg   \(latencyText)
        Cached latency avg     \(breakdown(cachedLatency, cachedStarts))
        Cold latency avg       \(breakdown(latency - cachedLatency, starts - cachedStarts))
        Cold tap→resolved avg  \(breakdown(coldResolution, coldResolutions))
        Background lyric sync  \(sync)
        """
    }
}

#if canImport(Darwin)
@MainActor
final class LoadingMonitor {
    static let shared = LoadingMonitor()
    private weak var player: PlaybackController?
    private var timer: Timer?
    private var probe: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var active = true
    private var previousCPU = 0.0, previousTime = 0.0
    private var launch: Double?
    private var previousBatteryMonitoring = false
    private(set) var metrics = PerformanceSession()
    private let log = PlaybackDebugLog.shared
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    // Process user + system time across all threads, one core = 100%.
    private var cpu: Double { Double(clock()) / Double(CLOCKS_PER_SEC) }

    func attach(_ controller: PlaybackController) {
        player = controller
        if log.developerEnabled { launch = now; configure(true) }
    }

    func appeared() {
        if let launch { log.record("app launch to root \(Int((now - launch) * 1000)) ms") }
        launch = nil
    }

    func configure(_ enabled: Bool) {
        timer?.invalidate()
        timer = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        #if os(iOS)
        if !enabled && log.developerEnabled { UIDevice.current.isBatteryMonitoringEnabled = previousBatteryMonitoring }
        #endif
        NetworkTiming.install(nil)
        log.setDeveloperEnabled(enabled)
        probe?.cancel()
        probe = nil
        guard enabled else { launch = nil; return }
        NetworkTiming.install { message in PlaybackDebugLog.shared.record(message) }
        metrics = PerformanceSession()
        #if os(iOS)
        previousBatteryMonitoring = UIDevice.current.isBatteryMonitoringEnabled
        UIDevice.current.isBatteryMonitoringEnabled = true
        observe(UIApplication.didReceiveMemoryWarningNotification) { monitor in
            monitor.metrics.warnings += 1
            monitor.log.record("memory warning")
        }
        #endif
        observe(ProcessInfo.thermalStateDidChangeNotification) { $0.thermalChanged() }
        thermalChanged()
        reschedule()
    }

    func clear() {
        metrics = PerformanceSession()
        if log.developerEnabled { thermalChanged(); reschedule() }
    }

    private func observe(_ name: Notification.Name, action: @escaping @MainActor (LoadingMonitor) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                if let self, self.log.developerEnabled { action(self) }
            }
        })
    }

    private func thermalChanged() {
        let state = ProcessInfo.processInfo.thermalState
        guard metrics.lastThermal != state.rawValue else { return }
        metrics.lastThermal = state.rawValue
        metrics.thermal = max(metrics.thermal, state.rawValue)
        log.record("thermal state=\(state.rawValue)")
    }

    func setActive(_ value: Bool) {
        guard active != value else { return }
        active = value
        reschedule()
    }

    func playbackChanged() {
        guard log.developerEnabled else { return }
        metrics.playback(player?.isPlaying == true, at: now)
        if !active { reschedule() }
    }

    private func reschedule() {
        timer?.invalidate()
        timer = nil
        probe?.cancel()
        probe = nil
        guard log.developerEnabled else { return }
        metrics.playback(player?.isPlaying == true, at: now)
        guard active || player?.isPlaying == true else { return }
        if active {
            probe = Task.detached(priority: .utility) {
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    let sent = ProcessInfo.processInfo.systemUptime
                    await MainActor.run {
                        guard !Task.isCancelled else { return }
                        LoadingMonitor.shared.delay((ProcessInfo.processInfo.systemUptime - sent) * 1000)
                    }
                }
            }
        }
        previousCPU = cpu
        previousTime = now
        sample()
        let interval: Double = active ? 10 : 30
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            Task { @MainActor in LoadingMonitor.shared.sample() }
        }
        timer.fireDate = Date().addingTimeInterval(interval)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func sample() {
        guard log.developerEnabled else { return }
        metrics.playback(player?.isPlaying == true, at: now)
        guard active || player?.isPlaying == true else { return }
        let time = now, used = cpu, delta = time - previousTime
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            metrics.memory = Int(info.resident_size / 1048576)
            metrics.maxMemory = max(metrics.memory, metrics.maxMemory)
        }
        if delta >= 1 {
            metrics.sample(cpu: used - previousCPU, seconds: delta, mb: metrics.memory)
            log.record("CPU \(String(format: "%.1f", (used - previousCPU) * 100 / delta))% memory \(metrics.memory) MB")
            previousTime = time
            previousCPU = used
        }
        #if os(iOS)
        let device = UIDevice.current
        log.record("battery fraction=\(device.batteryLevel) state=\(device.batteryState.rawValue) lowPower=\(ProcessInfo.processInfo.isLowPowerModeEnabled)")
        #endif
        if let health = player?.outputHealth {
            log.record("audio bufferedFrames=\(health.bufferedFrames) rebuilds=\(health.outputRebuilds)")
        }
    }

    func delay(_ ms: Double) {
        guard active, log.developerEnabled, ms > 100 else { return }
        metrics.stalls += 1
        log.record("main thread queue delay: \(Int(ms)) ms")
    }

    func underrun(_ count: UInt64) {
        if log.developerEnabled { metrics.underruns += count }
    }

    func playbackLatency(_ ms: Double, cached: Bool, resolution: Double) {
        guard log.developerEnabled else { return }
        metrics.recordLatency(ms, cached: cached, resolution: resolution)
    }

    func readback(_ matched: Bool) {
        guard log.developerEnabled else { return }
        metrics.checks += 1
        if matched { metrics.matches += 1 }
    }
}
#endif
