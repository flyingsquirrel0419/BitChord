import Foundation

enum MusicHapticsPolicy {
    static func recordingCode(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              value.utf8.allSatisfy({ $0 < 128 }),
              value.range(of: "^[A-Za-z]{2}-?[A-Za-z0-9]{3}-?[0-9]{2}-?[0-9]{5}$",
                          options: .regularExpression) != nil else { return nil }
        return value.replacingOccurrences(of: "-", with: "").uppercased()
    }

    static func useBeats(systemActive: Bool, enabled: Bool, foreground: Bool, checking: Bool,
                         available: Bool?, applePlaying: Bool) -> Bool {
        systemActive && enabled && foreground && !checking && available != true && !applePlaying
    }
}

/// Keep the measured timestamps, including tempo changes. Never extrapolate through silence.
struct PlaybackBeatGrid {
    let times: [Double]
    let bpm: Int

    init?(_ times: [Double]) {
        guard times.count >= 4, times[0] >= 0, times.allSatisfy(\.isFinite) else { return nil }
        let intervals = zip(times.dropFirst(), times).map { $0 - $1 }.sorted()
        guard intervals[0] > 0 else { return nil }
        let tempo = 60 / intervals[intervals.count / 2]
        guard (40...220).contains(tempo) else { return nil }
        self.times = times
        bpm = Int(tempo.rounded())
    }

    func next(after position: Double, rate: Double) -> (index: Int, delay: Double)? {
        guard position.isFinite, rate > 0, rate.isFinite else { return nil }
        var low = 0, high = times.count
        while low < high {
            let mid = (low + high) / 2
            if times[mid] <= position { low = mid + 1 } else { high = mid }
        }
        guard low < times.count else { return nil }
        return (low, (times[low] - position) / rate)
    }
}
