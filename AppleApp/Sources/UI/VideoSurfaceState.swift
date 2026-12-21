import Foundation

/// The gating state for O9's picture, kept pure so its two easy-to-get-wrong
/// rules have a check: a surface leaving must not change the scene's active
/// state, and a surface appearing on a track without a video must clear the
/// previous track's id rather than keep playing it over the new song.
struct VideoSurfaceState: Equatable {
    private(set) var enabled = false
    private(set) var surfaces = 0
    private(set) var active = true
    private(set) var pictureInPictureActive = false
    private(set) var trackId: String?

    /// Whether a video-side request is allowed at all.
    var canRequest: Bool {
        enabled && (surfaces > 0 || pictureInPictureActive) &&
            (active || pictureInPictureActive) && !(trackId ?? "").isEmpty
    }

    func mayPrefetch(cool: Bool) -> Bool {
        active && canRequest && cool
    }

    private var explicitRequest: String?

    mutating func finishRequest() { explicitRequest = nil }

    func mayReplaceAudio(for id: String, hasAlignment: Bool) -> Bool {
        canRequest && hasAlignment && trackId == id && explicitRequest == id
    }

    mutating func setEnabled(_ on: Bool, explicit: Bool = false) {
        explicitRequest = on && explicit ? trackId : nil
        enabled = on
    }

    /// Scene phase only; no surface may write this.
    mutating func setActive(_ on: Bool) {
        active = on
    }

    mutating func setPictureInPictureActive(_ active: Bool) {
        pictureInPictureActive = active
    }

    mutating func setTrack(_ id: String?) {
        if trackId != id { finishRequest() }
        trackId = id
    }

    mutating func surfaceAppeared(videoId: String?) {
        surfaces += 1
        // Always assign: a local file or an addon track has no videoId, and
        // keeping the previous one would draw its video over this song.
        setTrack(videoId)
    }

    mutating func surfaceDisappeared() {
        surfaces = max(0, surfaces - 1)
        // `active` belongs to the scene phase, not to whichever surface left:
        // closing Now Playing while the pill still shows must not stop it.
    }
}

/// Only a completed search with no failed lookups can confirm absence.
struct VideoLookupFailures {
    var lookupFailed = false
    var timingUnavailable = false

    var notice: String {
        if timingUnavailable { return "Couldn’t check music video timing" }
        if lookupFailed { return "The music video couldn’t be loaded" }
        return "No music video for this song"
    }
}

// Only for muted picture sync. Audio replacement still requires native verification.
enum VideoPictureAlignment {
    static func strongSingleOffset(segments: Int, similarity: Double, minimum: Double,
                                   baseline: Double, coverage: Double) -> Bool {
        segments == 1 && coverage >= 0.99 && similarity >= 0.995 && minimum >= 0.99
            && similarity - baseline >= 0.06 && minimum - baseline >= 0.05
    }
}
