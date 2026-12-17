// swiftc AppleApp/Sources/{PlaybackSession/LyricPreview,Shared/LiveLyricsAttributes}.swift scripts/live-lyrics-verify/main.swift -o /tmp/live-lyrics && /tmp/live-lyrics
import Foundation

let lyrics = LyricPreview(starts: [0, 1000, 1500, 2000, 3000, 4000],
                          texts: ["[Intro]", "First", "[Verse]", "Second", "", "Third"])
precondition(lyrics.hasTimedLines && !LyricPreview().hasTimedLines)
precondition(!LyricPreview(starts: [0, 1000], texts: ["[Chorus]", " "]).hasTimedLines)
for (time, offset, current, next) in [
    (0.0, 0, nil, 1), (1.5, 0, 1, 3), (1.9, -200, 3, 5), (3.0, 0, nil, 5),
    (4.0, 0, 5, nil), (2.1, 200, 1, 3), (Double.nan, 0, nil, nil)
] {
    let rows = lyrics.liveRows(at: time, offsetMs: Int32(offset))
    precondition(rows.current == current && rows.next == next)
    if time.isFinite { precondition(rows.current == lyrics.row(at: time, offsetMs: Int32(offset))) }
}
let now = Date(timeIntervalSince1970: 1000)
let interval = LiveLyricsState.interval(at: now, position: 30, duration: 120, rate: 1.5)!
precondition(interval.lowerBound == now - 20 && interval.upperBound == now + 60)
precondition(LiveLyricsState.interval(at: now, position: 0, duration: 0, rate: 1) == nil)
precondition(LiveLyricsState.interval(at: now, position: .nan, duration: 12, rate: 1) == nil)
let normal = LiveLyricsState(title: "Track", artist: "Artist", line: "첫 줄", next: "다음 줄",
    translation: "First", playing: true, tint: true, cover: Data(repeating: 15, count: 1100), progress: interval)
precondition(normal.bounded() == normal)
var update = normal
update.progress = LiveLyricsState.interval(at: now + 1, position: 31.6, duration: 120, rate: 1.5)
update.stabilizeProgress(against: normal)
precondition(update == normal)
update.progress = LiveLyricsState.interval(at: now + 1, position: 80, duration: 120, rate: 1.5)
update.stabilizeProgress(against: normal)
precondition(update != normal)
for text in ["\u{0300}", "🚀", "\u{0000}", "아"] {
    let huge = String(repeating: text, count: 5000)
    let state = LiveLyricsState(title: huge, artist: huge, line: huge, next: huge, translation: huge,
        playing: true, tint: true, cover: Data(repeating: 255, count: 20000), progress: interval)
    let data = try JSONEncoder().encode(state.bounded())
    precondition(data.count <= 3600)
    let decoded = try JSONDecoder().decode(LiveLyricsState.self, from: data)
    precondition(decoded.cover == nil && decoded.line != nil)
}
print("Live Lyrics timing, seek, translation payload and size limits passed")

var chorus = normal
chorus.row = 4
var repeatLine = chorus
repeatLine.row = 5
precondition(chorus.bounded() != repeatLine.bounded())
var recovery = LiveLyricsRecovery()
precondition(recovery.keepCard(synced: false, pending: false, now: now))
precondition(recovery.keepCard(synced: false, pending: true, now: now + 11))
precondition(recovery.keepCard(synced: false, pending: false, now: now + 20))
precondition(recovery.keepCard(synced: true, pending: false, now: now + 21))
precondition(recovery.keepCard(synced: false, pending: false, now: now + 30))
precondition(!recovery.keepCard(synced: false, pending: false, now: now + 42))
precondition(recovery.canRequest(at: now))
recovery.requestFailed(at: now)
precondition(!recovery.canRequest(at: now + 2) && recovery.canRequest(at: now + 3))
recovery.requestFailed(at: now + 3)
precondition(!recovery.canRequest(at: now + 17) && recovery.canRequest(at: now + 18))
recovery.requestFailed(at: now + 18)
precondition(!recovery.canRequest(at: now + 120))
print("Live Lyrics repeated rows, handoff, alignment and bounded retry passed")

var observed = chorus
observed.cover = nil
observed.progress = nil
precondition(observed.matchesLyrics(chorus))
precondition(!observed.matchesLyrics(repeatLine))
precondition(!chorus.shouldPublish(after: chorus, age: 2))
precondition(!chorus.shouldPublish(after: chorus, age: 120))
precondition(!repeatLine.shouldPublish(after: chorus, age: 0.3))
precondition(!repeatLine.shouldPublish(after: chorus, age: 0.9))
precondition(repeatLine.shouldPublish(after: chorus, age: 1.5))
var paused = chorus
paused.playing = false
precondition(paused.shouldPublish(after: chorus, age: 0.1))
precondition(update.shouldPublish(after: normal, age: 0.1))
let gap = LyricPreview(starts: [0, 90000], texts: ["", "After gap"])
precondition(gap.liveValidity(position: 1, offsetMs: 1000, rate: 1.5, duration: 180) == 75)
precondition(gap.liveValidity(position: 89, offsetMs: 0, rate: 1, duration: 180) == 35)
precondition(gap.liveValidity(position: 100, offsetMs: 0, rate: 1, duration: 180) == 95)
print("Live Lyrics coalescing, immediate seek/pause and long instrumental passed")

var system = NowPlayingLyric()
system.metadata(id: "a", artist: "First")
precondition(system.replace("One\nline", for: "a") && system.displayedArtist == "One line")
precondition(!system.replace("One line", for: "a"))
system.metadata(id: "a", artist: "Updated")
precondition(system.displayedArtist == "One line")
precondition(system.replace(nil, for: nil) && system.displayedArtist == "Updated")
precondition(system.replace("Another", for: "a"))
system.metadata(id: "b", artist: "Second")
precondition(!system.replace("Late", for: "a") && system.displayedArtist == "Second")
precondition(system.replace("가사", for: "b"))
precondition(system.replace("  ", for: "b") && system.displayedArtist == "Second")
print("Now Playing metadata deduplication, restoration and track isolation passed")

// Build 76 stayed in the intro. Build 75 stopped at row 8. An unchanged
// readback across later submissions must not restart the recovery clock.
for (stuck, first) in [(nil, 1), (Optional(8), 9)] {
    var delivery = LiveLyricsDelivery()
    func check(_ time: Double, _ sent: Int?, _ observed: Int?, background: Bool = true,
               enabled: Bool = true) -> LiveLyricsDelivery.Action {
        delivery.check(sent: sent, observed: observed, background: background,
                       canSwitch: enabled, now: now + time)
    }
    precondition(check(0, first, stuck) == .wait)
    precondition(check(1, first, stuck) == .wait)
    precondition(check(1.6, first, stuck) == .retry)
    precondition(check(2.5, first + 1, stuck) == .wait)
    precondition(check(4, first + 1, stuck, enabled: false) == .wait)
    precondition(check(4.1, first + 1, stuck) == .switchPlayer)
    precondition(check(5, first + 1, stuck, background: false) == .wait && !delivery.checking)
    precondition(check(6, first, stuck) == .wait)
    precondition(check(11, first + 1, first) == .wait)
    precondition(check(12, first + 1, first + 1) == .wait && !delivery.checking)
    precondition(check(13, first, stuck) == .wait)
    precondition(check(18, nil, stuck) == .wait && !delivery.checking)
}
print("Background stalls, bounded retry, opt-in fallback and late delivery passed")

// Preview 5, Atlantis. Row 5 arrives just after retrying row 4.
var atlantis = LiveLyricsDelivery()
func sample(_ seconds: Double, _ sent: Int, _ observed: Int) -> LiveLyricsDelivery.Action {
    atlantis.check(sent: sent, observed: observed, background: true, canSwitch: true, now: now + seconds)
}
precondition(sample(41, 3, 3) == .wait)
precondition(sample(47, 4, 3) == .wait)
precondition(sample(48.5, 4, 3) == .retry)
precondition(sample(49.4, 5, 3) == .wait)
precondition(sample(49.5, 5, 3) == .switchPlayer)
precondition(sample(50, 5, 4) == .wait)
precondition(sample(51, 5, 5) == .wait && !atlantis.checking)
print("Preview 5 stall across a new submission and delayed recovery passed")
