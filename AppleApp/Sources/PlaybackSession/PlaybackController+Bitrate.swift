import Foundation

extension PlaybackController {
    /// Complete local files can be measured as a whole; growing files cannot.
    var displayedBitrateKbps: Int? {
        guard let nerd else { return nil }
        // The full file average applies to Opus/AAC too. `nerd.kbps` may be a
        // provider claim or a short packet probe for a growing stream.
        if let cachedAverageBitrateKbps { return cachedAverageBitrateKbps }
        return nerd.kbps > 0 ? Int(nerd.kbps) : nil
    }

    func refreshCachedAverageBitrate() {
        cachedBitrateTask?.cancel()
        cachedAverageBitrateKbps = nil
        guard let path = loadedSourcePath, !path.contains("://") else { return }
        cachedBitrateTask = Task { [weak self] in
            for _ in 0..<900 {
                guard !Task.isCancelled, let self, self.loadedSourcePath == path else { return }
                let seconds = self.duration
                let result = await Task.detached(priority: .utility) { () -> (Bool, Int?) in
                    let fm = FileManager.default
                    guard !fm.fileExists(atPath: path + ".failed"),
                          !fm.fileExists(atPath: path + ".playback-cancelled") else { return (true, nil) }
                    if !AverageBitrate.isComplete(growing: fm.fileExists(atPath: path + ".grow"),
                                                  completed: fm.fileExists(atPath: path + ".complete"), failed: false) {
                        return (false, nil)
                    }
                    guard seconds.isFinite, seconds > 0,
                          let bytes = (try? fm.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value,
                          bytes > 0 else { return (false, nil) }
                    return (true, AverageBitrate.kbps(bytes: bytes, duration: seconds))
                }.value
                guard !Task.isCancelled, self.loadedSourcePath == path else { return }
                if result.0 { self.cachedAverageBitrateKbps = result.1; return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
