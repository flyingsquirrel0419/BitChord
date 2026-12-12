import Foundation

/// One lookup's explanation; concurrent provider callbacks never share a global error.
final class PlaybackLookupReport: @unchecked Sendable {
    private let lock = NSLock()
    private var note: String?
    func record(_ value: String) {
        let parts = value.components(separatedBy: "\n@timing ")
        if parts.count > 1 {
            PlaybackDebugLog.shared.record("source lookup stages: \(parts.dropFirst().joined(separator: " "))")
        }
        if let explanation = parts.first, !explanation.isEmpty {
            lock.withLock { note = explanation }
        }
    }
    var explanation: String? { lock.withLock { note } }
}
