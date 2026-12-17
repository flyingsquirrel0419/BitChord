import Foundation
#if os(iOS)
import ActivityKit

struct LiveLyricsAttributes: ActivityAttributes {
    typealias ContentState = LiveLyricsState
}
#endif

/// Only the visible lines cross into the widget. No track IDs, file paths,
/// listening links or provider URLs are required to render a lyric.
struct LiveLyricsState: Codable, Hashable {
    var title: String
    var artist: String
    var line: String?
    var next: String?
    var translation: String?
    var playing: Bool
    var tint: Bool
    var cover: Data?
    var progress: ClosedRange<Date>?
    var row: Int? = nil

    // Leave headroom below ActivityKit's 4 KB limit, including JSON escaping.
    func bounded() -> Self {
        var value = self
        value.title = String(title.prefix(72))
        value.artist = String(artist.prefix(48))
        value.line = line.map { String($0.prefix(160)) }
        value.next = next.map { String($0.prefix(100)) }
        value.translation = translation.map { String($0.prefix(100)) }
        func fits() -> Bool {
            guard let encoded = try? JSONEncoder().encode(value) else { return false }
            return encoded.count <= 3600
        }
        if !fits() { value.cover = nil }
        if !fits() { value.next = nil }
        if !fits() { value.translation = nil }
        // One grapheme can contain arbitrarily many combining scalars.
        if !fits() {
            value.title = "BitChord"
            value.artist = ""
            value.line = value.line.map { String($0.unicodeScalars.prefix(160)) }
        }
        return value
    }

    mutating func stabilizeProgress(against previous: Self) {
        if let current = progress, let old = previous.progress,
           abs(current.lowerBound.timeIntervalSince(old.lowerBound)) < 0.8,
           abs(current.upperBound.timeIntervalSince(old.upperBound)) < 0.8 {
            progress = old
        }
    }

    static func interval(at date: Date, position: Double, duration: Double, rate: Double) -> ClosedRange<Date>? {
        guard position.isFinite, duration.isFinite, duration > 0, rate.isFinite, rate > 0 else { return nil }
        let start = date.addingTimeInterval(-min(max(0, position), duration) / rate)
        return start...start.addingTimeInterval(duration / rate)
    }
}

// Compare the delivered lyric separately from the artwork and timer. Neither
// date rounding nor a changed thumbnail should trigger another lyric update.
extension LiveLyricsState {
    func matchesLyrics(_ other: Self) -> Bool {
        title == other.title && artist == other.artist && playing == other.playing &&
        row == other.row && line == other.line && next == other.next &&
        translation == other.translation
    }
}

struct LiveLyricsDelivery {
    private var checked = false
    private var retried = false

    mutating func sent(retry: Bool) {
        checked = false
        retried = retry
    }

    enum Action: Equatable { case wait, accepted, retry, missed }

    mutating func check(age: TimeInterval, matched: Bool) -> Action {
        guard !checked, age >= 1 else { return .wait }
        checked = true
        if matched { return .accepted }
        return retried ? .missed : .retry
    }
}
