import Foundation

/// Leave time to arm the transition even when quality lookups are still running.
enum PlaybackPreparationPolicy {
    enum Analysis: Sendable { case run, wait, stop }

    static func analysis(current: Bool, enabled: Bool, playing: Bool, paused: Bool) -> Analysis {
        guard current, enabled else { return .stop }
        if paused { return .wait }
        return playing ? .run : .stop
    }

    static func lookupBudget(remainingSeconds: TimeInterval, transitionSeconds: TimeInterval) -> TimeInterval {
        min(12.5, max(0.8, remainingSeconds - max(0, transitionSeconds) - 2))
    }
}
