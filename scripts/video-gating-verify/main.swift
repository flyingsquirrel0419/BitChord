import Foundation

// The O9 picture gate, with fake surfaces and scene values.
//
// Two rules are easy to get wrong and both were: a surface leaving is not the
// scene going inactive, and a surface appearing on a track without a videoId
// must clear the previous one. This pins both, plus the switch and the last
// surface leaving.
//
// Run: scripts/check-video-gating.sh

do {
    var gate = VideoSurfaceState()
    gate.surfaceAppeared(videoId: "track")
    precondition(!gate.mayPrefetch(cool: true))
    gate.setEnabled(true)
    precondition(gate.mayPrefetch(cool: true))
    precondition(!gate.mayPrefetch(cool: false))
    gate.setPictureInPictureActive(true)
    gate.setActive(false)
    precondition(gate.canRequest && !gate.mayPrefetch(cool: true))
}

var failures = 0
var checks = 0

func check(_ label: String, _ ok: Bool, _ detail: String = "") {
    checks += 1
    if ok {
        print("  ok   \(label)\(detail.isEmpty ? "" : " — \(detail)")")
    } else {
        failures += 1
        print("  FAIL \(label)\(detail.isEmpty ? "" : " — \(detail)")")
    }
}

func videoSide(kbpsPerMegapixel: Double, musicVideoType: String?) -> ResolvedVideoSide {
    let width = 1920
    let height = 1080
    let bitrate = Int((kbpsPerMegapixel * 1000 * Double(width * height) / 1_000_000).rounded())
    return ResolvedVideoSide(
        url: "https://example.invalid/video",
        width: width,
        height: height,
        itag: 137,
        mimeType: "video/mp4",
        codecs: "avc1.640028",
        bitrate: bitrate,
        headers: [:],
        availableVideoHeights: [1080],
        hasNParameter: false,
        clientName: "test",
        profileId: "test",
        musicVideoType: musicVideoType
    )
}

let lowMotionOMV = videoSide(kbpsPerMegapixel: 120, musicVideoType: "MUSIC_VIDEO_TYPE_OMV")
check("a low-bitrate OMV qualifies for search", lowMotionOMV.qualifiesAsSearchVideo(isOfficialMusicVideo: true),
      "\(Int(lowMotionOMV.kbpsPerMegapixel ?? 0)) kbps/MP")

let lowBitrateNonOMV = videoSide(kbpsPerMegapixel: 120, musicVideoType: nil)
check("a low-bitrate non-OMV does not qualify for search",
      !lowBitrateNonOMV.qualifiesAsSearchVideo(isOfficialMusicVideo: false),
      "\(Int(lowBitrateNonOMV.kbpsPerMegapixel ?? 0)) kbps/MP")

let unknownTypeOMV = videoSide(kbpsPerMegapixel: 120, musicVideoType: nil)
check("a low-bitrate side qualifies when the search row identifies its OMV type",
      unknownTypeOMV.qualifiesAsSearchVideo(isOfficialMusicVideo: true),
      "\(Int(unknownTypeOMV.kbpsPerMegapixel ?? 0)) kbps/MP")

let staticOMV = videoSide(kbpsPerMegapixel: 30, musicVideoType: "MUSIC_VIDEO_TYPE_OMV")
check("a static OMV qualifies for neither search nor counterpart",
      !staticOMV.qualifiesAsSearchVideo(isOfficialMusicVideo: true) && !staticOMV.qualifiesAsCounterpartVideo(),
      "\(Int(staticOMV.kbpsPerMegapixel ?? 0)) kbps/MP")

var gate = VideoSurfaceState()
gate.setEnabled(true)

gate.surfaceAppeared(videoId: "A")
gate.surfaceAppeared(videoId: "A")
check("two surfaces on a video track allow a request", gate.canRequest && gate.surfaces == 2)

gate.surfaceDisappeared()
check("closing one surface keeps the other's picture", gate.canRequest, "surfaces \(gate.surfaces)")
check("a surface leaving does not change the scene state", gate.active)

gate.setActive(false)
check("a backgrounded app stops requests", !gate.canRequest)
gate.surfaceDisappeared()
check("the last surface leaving does not re-activate the scene", !gate.active && !gate.canRequest)
gate.setActive(true)
check("returning to the foreground with no surface still stops", !gate.canRequest)

gate.surfaceAppeared(videoId: "A")
gate.surfaceAppeared(videoId: nil)
check("a surface appearing on a file clears the previous video id",
      gate.trackId == nil && !gate.canRequest, "track \(gate.trackId ?? "nil")")

gate.setTrack("B")
check("a video track set explicitly allows a request", gate.canRequest)
gate.setEnabled(false)
check("the switch off stops requests", !gate.canRequest)
gate.setEnabled(true)
check("the switch on allows a request again", gate.canRequest)

check("a restored switch keeps song audio", !gate.mayReplaceAudio(for: "B", hasAlignment: true))
gate.setEnabled(false)
gate.setEnabled(true, explicit: true)
check("a timeout keeps song audio", !gate.mayReplaceAudio(for: "B", hasAlignment: false))
check("a deliberate switch can play a different cut", gate.mayReplaceAudio(for: "B", hasAlignment: true))
gate.setTrack("C")
check("the next track keeps its own audio", !gate.mayReplaceAudio(for: "C", hasAlignment: true))
gate.setTrack("B")
check("a previous request cannot be reused", !gate.mayReplaceAudio(for: "B", hasAlignment: true))

gate.setTrack("")
check("an empty video id is not a request", !gate.canRequest)

var lookup = VideoLookupFailures()
check("completed empty search", lookup.notice == "No music video for this song")
lookup.lookupFailed = true
check("failed candidate prevents a false absence", lookup.notice == "The music video couldn’t be loaded")
lookup.timingUnavailable = true
check("a found video with unavailable timing is distinct", lookup.notice == "Couldn’t check music video timing")

func strongPicture(_ count: Int, _ minimum: Double, _ baseline: Double, _ coverage: Double) -> Bool {
    VideoPictureAlignment.strongSingleOffset(segments: count, similarity: 0.998,
        minimum: minimum, baseline: baseline, coverage: coverage)
}
check("high baseline with one stable offset", strongPicture(1, 0.991, 0.934, 1))
check("reject edits", !strongPicture(2, 0.991, 0.934, 1))
check("reject a weak window", !strongPicture(1, 0.98, 0.934, 1))
check("reject ambiguous matches", !strongPicture(1, 0.991, 0.96, 1))
check("reject incomplete maps", !strongPicture(1, 0.991, 0.934, 0.8))

print(failures == 0 ? "\nall \(checks) checks passed" : "\n\(failures) of \(checks) checks FAILED")
exit(failures == 0 ? 0 : 1)
