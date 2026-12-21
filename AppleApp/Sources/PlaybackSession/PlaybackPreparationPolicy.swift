import Foundation

/// Leave time to arm the transition even when quality lookups are still running.
enum PlaybackPreparationPolicy {
    // A direct song selection needs the upload as its identity reference.
    // Search once with the real playing format after loading that reference.
    static func startCatalogueEarly(queued: Bool, video: Bool, canSubstitute: Bool) -> Bool {
        canSubstitute && (queued || video)
    }

    enum Analysis: Sendable { case run, wait, stop }

    static func analysis(current: Bool, enabled: Bool, playing: Bool, paused: Bool) -> Analysis {
        guard current, enabled else { return .stop }
        if paused { return .wait }
        return playing ? .run : .stop
    }

    static func canReplanUpgrade(enabled: Bool, playing: Bool, background: Bool,
                                 duration: Double, end: Double, position: Double, fade: Double) -> Bool {
        guard enabled, playing, !background else { return false }
        let limit = end > 0 && end.isFinite ? (duration > 0 ? min(duration, end) : end) : duration
        return limit <= 0 || limit - position > max(8, fade) + 6
    }

    static func lookupBudget(remainingSeconds: TimeInterval, transitionSeconds: TimeInterval) -> TimeInterval {
        min(12.5, max(0.8, remainingSeconds - max(0, transitionSeconds) - 2))
    }
}
