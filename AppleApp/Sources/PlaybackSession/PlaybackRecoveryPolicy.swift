import Foundation

/// One bounded retry budget per selected track; pauses and seeks reset observation.
struct PlaybackRecoveryPolicy {
    static func offersMusic(_ raw: String) -> Bool {
        raw.components(separatedBy: "\n[clients]").last?.hasPrefix(" authenticatedPage recovery=openMusic ") == true
            && raw.contains("\n[clients]")
    }

    /// Only the resolver trailer can authorize a delayed foreground retry.
    /// Preserve the shared cooldown, including for rapid repeated taps.
    static func remainingMilliseconds(_ raw: String) -> Int? {
        guard offersMusic(raw), let trailer = raw.components(separatedBy: "\n[clients]").last else { return nil }
        let fields = trailer.split(separator: " ")
        guard fields.contains("resolutionPath=cachedFailure"),
              let field = fields.first(where: { $0.hasPrefix("retryAfterMs=") }),
              let ms = Int(field.dropFirst("retryAfterMs=".count)), (1...60_000).contains(ms)
        else { return nil }
        return ms
    }

    static func shortWait(_ raw: String) -> Int? {
        guard let ms = remainingMilliseconds(raw), ms <= 5_000 else { return nil }
        return ms
    }

    static func pendingMusicOption(_ raw: String) -> Bool {
        guard let marker = raw.range(of: "\n[clients] ", options: .backwards) else { return false }
        let fields = raw[marker.upperBound...].split { $0 == " " || $0 == "," }
        return fields.contains("result=UNAVAILABLE") && fields.contains("VISIONOS_CLEAN=playability:LOGIN_REQUIRED")
            && !fields.contains("resolutionPath=cachedFailure") && !offersMusic(raw)
    }

    static func musicURL(source: String) -> URL? {
        guard source.hasPrefix("yt:") else { return nil }
        let id = String(source.dropFirst(3))
        guard id.utf8.count == 11, id.allSatisfy({
            $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")
        }) else { return nil }
        return URL(string: "https://music.youtube.com/watch?v=\(id)")
    }

    private var trackID: String?
    private var attempts = 0
    private var lastPosition: Double?
    private var lastProgressAt: TimeInterval?

    static func canRecover(entrySource: String, loadedSource: String, origin: String?) -> Bool {
        if loadedSource.hasPrefix("https://") || loadedSource.hasPrefix("http://") { return true }
        guard origin != "local" else { return false }
        return entrySource.hasPrefix("yt:") || entrySource.hasPrefix("src:") || entrySource.hasPrefix("saavn:")
    }

    mutating func select(_ id: String, resetAttempts: Bool) {
        if trackID != id || resetAttempts { attempts = 0 }
        trackID = id
        lastPosition = nil
        lastProgressAt = nil
    }

    mutating func observe(position: Double, now: TimeInterval, playing: Bool, bufferedFrames: UInt64) -> Bool {
        guard playing else { lastPosition = nil; lastProgressAt = nil; return false }
        if lastPosition == nil || abs(position - (lastPosition ?? position)) > 0.02 {
            lastPosition = position
            lastProgressAt = now
            return false
        }
        // A full output ring points at the output route rather than an empty stream.
        return bufferedFrames == 0 && now - (lastProgressAt ?? now) >= 12
    }

    mutating func claimRetry(position: Double, duration: Double) -> Bool {
        guard attempts < 2, duration <= 0 || position < duration - 3 else { return false }
        attempts += 1
        lastPosition = nil
        lastProgressAt = nil
        return true
    }
}
