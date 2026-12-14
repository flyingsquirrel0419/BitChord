import Foundation

@main struct VerifyStreamRecovery {
    static func main() {
        precondition(PlaybackRecoveryPolicy.canRecover(entrySource: "https://library.test/song", loadedSource: "https://library.test/song", origin: "local"))
        precondition(!PlaybackRecoveryPolicy.canRecover(entrySource: "/local/song.flac", loadedSource: "/local/song.flac", origin: "local"))
        precondition(!PlaybackRecoveryPolicy.canRecover(entrySource: "yt:track", loadedSource: "/downloads/saved.flac", origin: "local"))
        precondition(PlaybackRecoveryPolicy.canRecover(entrySource: "yt:track", loadedSource: "/cache/growing", origin: "cache"))
        precondition(PlaybackRecoveryPolicy.offersMusic("Unavailable\n[clients] authenticatedPage recovery=openMusic result=UNAVAILABLE"))
        precondition(!PlaybackRecoveryPolicy.offersMusic("recovery=openMusic\n[clients] authenticatedPage result=UNKNOWN"))
        precondition(PlaybackRecoveryPolicy.musicURL(source: "yt:a-b_1234567")?.absoluteString == "https://music.youtube.com/watch?v=a-b_1234567")
        precondition(PlaybackRecoveryPolicy.musicURL(source: "yt:a&b_1234567") == nil)
        precondition(PlaybackRecoveryPolicy.musicURL(source: "src:a-b_1234567") == nil)
        let fresh = "Unavailable\n[clients] result=UNAVAILABLE elapsedMs=263 resolutionPath=fresh VISIONOS_CLEAN=playability:LOGIN_REQUIRED"
        let cached = "Unavailable\n[clients] authenticatedPage recovery=openMusic result=UNAVAILABLE resolutionPath=cachedFailure cacheAgeMs=25980 retryAfterMs="
        let source = "yt:a-b_1234567"
        precondition(PlaybackRecoveryPolicy.canOfferMusic(manual: true, source: source, repeating: false))
        precondition(!PlaybackRecoveryPolicy.canOfferMusic(manual: false, source: source, repeating: false))
        precondition(!PlaybackRecoveryPolicy.canOfferMusic(manual: true, source: source, repeating: true))
        precondition(!PlaybackRecoveryPolicy.canOfferMusic(manual: true, source: "src:test", repeating: false))
        precondition(PlaybackRecoveryPolicy.isPending(5, current: 5, loading: 5, buffering: true))
        precondition(!PlaybackRecoveryPolicy.isPending(5, current: 6, loading: 6, buffering: true))
        precondition(!PlaybackRecoveryPolicy.isPending(5, current: 5, loading: nil, buffering: true))
        precondition(!PlaybackRecoveryPolicy.isPending(5, current: 5, loading: 5, buffering: false))
        precondition(PlaybackRecoveryPolicy.shortWait(cached + "4020") == 4020)
        precondition(PlaybackRecoveryPolicy.shortWait(cached + "5000") == 5000)
        precondition(PlaybackRecoveryPolicy.shortWait(cached + "5001") == nil)
        precondition(PlaybackRecoveryPolicy.remainingMilliseconds(cached + "21500") == 21500)
        precondition(PlaybackRecoveryPolicy.shortWait(cached + "-1") == nil)
        precondition(PlaybackRecoveryPolicy.shortWait(fresh + " retryAfterMs=1000") == nil)
        precondition(PlaybackRecoveryPolicy.shortWait("retryAfterMs=123 " + cached) == nil)
        var policy = PlaybackRecoveryPolicy()
        policy.select("one", resetAttempts: true)
        precondition(!policy.observe(position: 10, now: 0, playing: true, bufferedFrames: 0))
        precondition(!policy.observe(position: 10, now: 11.9, playing: true, bufferedFrames: 0))
        precondition(policy.observe(position: 10, now: 12, playing: true, bufferedFrames: 0))
        precondition(!policy.observe(position: 10, now: 13, playing: false, bufferedFrames: 0))
        precondition(!policy.observe(position: 10, now: 100, playing: true, bufferedFrames: 0))
        precondition(!policy.observe(position: 10, now: 120, playing: true, bufferedFrames: 2048))
        precondition(!policy.observe(position: 2, now: 121, playing: true, bufferedFrames: 0)) // Seek.
        precondition(!policy.observe(position: 2.5, now: 122, playing: true, bufferedFrames: 0)) // Progress.
        precondition(policy.claimRetry(position: 2.5, duration: 200))
        policy.select("one", resetAttempts: false)
        precondition(policy.claimRetry(position: 2.5, duration: 200))
        policy.select("one", resetAttempts: false)
        precondition(!policy.claimRetry(position: 2.5, duration: 200))
        policy.select("two", resetAttempts: false)
        precondition(!policy.claimRetry(position: 198, duration: 200)) // Natural end.
        precondition(policy.claimRetry(position: 2.5, duration: 200))
        policy.select("two", resetAttempts: true) // Explicit replay owns a new budget.
        precondition(policy.claimRetry(position: 2.5, duration: 200))
        print("PASS stream stall, pause, buffered output, seek, progress, retry budget, new track and natural end")
    }
}
