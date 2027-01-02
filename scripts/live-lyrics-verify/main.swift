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
for starts: [Int64] in [[500, 500, 1500], [500, 1500, 700], []] {
    let preview = LyricPreview(starts: starts, texts: ["A", "B", "C"])
    for ms: Int64 in [0, 500, 700, 1000, 1500, 2000] {
        let expected = starts.lastIndex { $0 <= ms }
        let rows = preview.liveRows(at: Double(ms) / 1000, offsetMs: 0)
        precondition(rows.current == expected)
        precondition(rows.next == starts.indices.first { $0 > (expected ?? -1) })
    }
}
// A positive offset must delay even a lyric timed at exactly zero.
let fromZero = LyricPreview(starts: [0, 4000], texts: ["First", "Second"])
let beforeFirst = fromZero.liveRows(at: 1.999, offsetMs: 2000)
precondition(beforeFirst.current == nil && beforeFirst.next == 0)
precondition(fromZero.row(at: 1.999, offsetMs: 2000) == nil)
let firstAtBoundary = fromZero.liveRows(at: 2, offsetMs: 2000)
precondition(firstAtBoundary.current == 0 && firstAtBoundary.next == 1)
precondition(fromZero.row(at: 2, offsetMs: 2000) == 0)
precondition(fromZero.row(at: 0, offsetMs: -4000) == 1)
precondition(fromZero.row(at: .infinity, offsetMs: 0) == nil)
let now = Date(timeIntervalSince1970: 1000)
let interval = LiveLyricsState.interval(at: now, position: 30, duration: 120, rate: 1.5)!
precondition(interval.lowerBound == now - 20 && interval.upperBound == now + 60)
precondition(LiveLyricsState.interval(at: now, position: 0, duration: 0, rate: 1) == nil)
precondition(LiveLyricsState.interval(at: now, position: .nan, duration: 12, rate: 1) == nil)
let normal = LiveLyricsState(title: "Track", artist: "Artist", line: "첫 줄", next: "다음 줄",
    translation: "First", playing: true, tint: true, cover: Data(repeating: 15, count: 1100), progress: interval)
precondition(normal.bounded() == normal)
let suite = UUID().uuidString
let preferences = UserDefaults(suiteName: suite)!
defer { preferences.removePersistentDomain(forName: suite) }
let legacy = try JSONDecoder().decode(LiveLyricsState.self, from: JSONEncoder().encode(normal))
precondition(legacy.style == nil)
preferences.set(1, forKey: "live_lyrics_size")
preferences.set(2, forKey: "live_lyrics_alignment")
preferences.set(1, forKey: "live_lyrics_color")
var styled = legacy
styled.style = LiveLyricsStyle(defaults: preferences)
let encoded = try JSONEncoder().encode(styled.bounded())
let decoded = try JSONDecoder().decode(LiveLyricsState.self, from: encoded)
precondition(encoded.count <= 3600 && decoded.style?.size == 1 &&
             decoded.style?.alignment == 2 && decoded.style?.color == 1)
precondition(styled.shouldPublish(after: normal, age: 2) && styled.matchesLyrics(normal))
print("PASS legacy and styled activity payloads")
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

// Reproduce the Atlantis stall without changing system player metadata.
var delivered = normal
delivered.row = 3
var missed = normal
missed.row = 4
var advanced = normal
advanced.row = 5
precondition(missed.shouldRetry(sent: missed, observed: delivered))
precondition(!advanced.shouldRetry(sent: missed, observed: delivered))
precondition(!missed.shouldRetry(sent: missed, observed: missed))
precondition(!paused.shouldRetry(sent: paused, observed: delivered))
precondition(!normal.shouldRetry(sent: normal, observed: delivered))
var longLine = missed
longLine.line = String(repeating: "가", count: 200)
precondition(longLine.shouldRetry(sent: longLine.bounded(), observed: delivered))
print("Live Activity retry skips stale, delivered, paused and instrumental rows")

var session = LyricsSyncWindow(start: 100)
precondition(session.step(at: 109, playing: true, launched: false) == .syncing(9))
precondition(session.step(at: 110, playing: true, launched: false) == .launchTimeout)
session = LyricsSyncWindow(start: 100)
precondition(session.step(at: 120, playing: false, launched: true) == .syncing(20))
precondition(session.step(at: 149, playing: true, launched: true) == .syncing(49))
precondition(session.step(at: 999.9, playing: true, launched: true) == .syncing(899))
precondition(session.duration > 900)
precondition(session.step(at: 1000, playing: true, launched: true) == .syncing(900))
precondition(session.step(at: 1031, playing: true, launched: true, remaining: 180) == .syncing(931))
precondition(session.duration == 1156)
precondition(session.step(at: 1256, playing: true, launched: true, remaining: 140) == .syncing(1156))
precondition(session.duration == 1341)
session = LyricsSyncWindow(start: 100)
precondition(session.step(at: 1000, playing: false, launched: true) == .finished)
session = LyricsSyncWindow(start: 100)
precondition(session.step(at: 130, playing: false, launched: true) == .syncing(30))
precondition(session.step(at: 160, playing: false, launched: true) == .paused)
print("Extended lyrics launch timeout, short interruptions, idle cutoff and completion passed")

var intent = LyricsSyncIntent()
func consume(_ id: String, _ seconds: Double, foreground: Bool = true, ready: Bool = true) -> Bool {
    intent.consume(track: id, now: seconds, foreground: foreground, ready: ready)
}
precondition(!consume("a", 0))
intent.request(track: "a", now: 1)
precondition(!consume("a", 2, ready: false))
precondition(consume("a", 5) && !consume("a", 6))
intent.request(track: "a", now: 10)
precondition(!consume("b", 12) && !consume("a", 13))
intent.request(track: "a", now: 15)
precondition(!consume("a", 16, foreground: false) && !consume("a", 17))
intent.request(track: "a", now: 18)
precondition(!consume("a", 38))
print("Automatic sync waits for lyrics, consumes one play action and rejects stale requests")

var delivery = LiveLyricsRetry()
delivery.submitted(at: 0, retry: false)
precondition(delivery.checkAt == 1)
precondition(delivery.observe(at: 1, matched: false, eligible: true))
delivery.submitted(at: 1, retry: true)
precondition(!delivery.observe(at: 2, matched: false, eligible: true))
precondition(delivery.checkAt == 5)
precondition(delivery.observe(at: 5, matched: false, eligible: true))
delivery.submitted(at: 5, retry: true)
precondition(!delivery.observe(at: 6, matched: false, eligible: true))
precondition(delivery.checkAt == nil)
delivery.submitted(at: 6, retry: false)
precondition(!delivery.observe(at: 7, matched: false, eligible: true))
precondition(delivery.checkAt == 9)
delivery.submitted(at: 7.5, retry: false)
precondition(delivery.checkAt == 8.5 && delivery.attempts == 0)
precondition(!delivery.observe(at: 8.5, matched: true, eligible: false))
precondition(delivery.checkAt == nil)
delivery.submitted(at: 9, retry: false)
precondition(!delivery.observe(at: 10, matched: false, eligible: false))
precondition(delivery.checkAt == nil)
print("PASS bounded recovery, backoff, superseded deadlines, delivery and ineligible updates")

var rapid = LiveLyricsRetry()
var repeats = 0
for index in 0..<30 {
    let time = Double(index * 2)
    rapid.submitted(at: time, retry: false)
    if rapid.observe(at: time + 1, matched: false, eligible: true) {
        rapid.submitted(at: time + 1, retry: true)
        repeats += 1
    }
}
precondition(repeats == 15)
print("PASS 15 retries across 30 two-second lines with persistent readback lag")
