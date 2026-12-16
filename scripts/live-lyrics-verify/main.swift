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
