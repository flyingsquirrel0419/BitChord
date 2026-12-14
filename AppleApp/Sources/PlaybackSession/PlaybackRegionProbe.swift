import Foundation

/// One probe per preparation. Check completion on every tick, independently
/// of the more expensive decoder that reads up to 30 seconds of a growing file.
actor PlaybackRegionProbe {
    enum Action: Sendable { case wait, partial, final, stop }

    private var lastSize: UInt64?
    private var nextScan = 0
    private var interval = 1

    func poll(path: String, tick: Int, trimEdges: Bool) -> Action {
        guard !Task.isCancelled else { return .stop }
        guard trimEdges, !path.hasPrefix("http") else { return .final }
        let files = FileManager.default
        if files.fileExists(atPath: path + ".failed") ||
            files.fileExists(atPath: path + ".playback-cancelled") { return .stop }
        if !files.fileExists(atPath: path + ".grow") ||
            files.fileExists(atPath: path + ".complete") { return .final }

        guard tick >= nextScan else { return .wait }
        let bytes = (try? files.attributesOfItem(atPath: path)[.size] as? NSNumber)?.uint64Value
        if let bytes, bytes == 0 || bytes == lastSize { return .wait }
        lastSize = bytes
        nextScan = tick + interval
        interval = min(32, interval * 2)
        return .partial
    }
}
