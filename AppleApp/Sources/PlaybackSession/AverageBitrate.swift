import Foundation

enum AverageBitrate {
    static func isComplete(growing: Bool, completed: Bool, failed: Bool) -> Bool {
        !failed && (!growing || completed)
    }

    static func kbps(bytes: Int64, duration: Double) -> Int? {
        guard bytes > 0, duration.isFinite, duration > 0 else { return nil }
        let value = Double(bytes) * 8 / duration / 1_000
        guard value.isFinite, value > 0, value < Double(Int.max) else { return nil }
        return Int(value.rounded())
    }
}
