import Foundation

/// Row indices keep translated text in step with the original lyric's clock.
/// Prepare once per document, including when local alignment replaces the timings.
struct LyricPreview {
    private var entries: [(start: Int64, row: Int?)] = []

    init() {}

    init(starts: [Int64], texts: [String]) {
        for (index, (start, raw)) in zip(starts, texts).enumerated() {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !Self.isHeading(text) else { continue }
            // An instrumental gap clears the strip. A heading leaves the last
            // sung line in place until the next lyric starts.
            entries.append((start, text.isEmpty ? nil : index))
        }
    }

    func row(at position: Double, offsetMs: Int32) -> Int? {
        let ms = max(0, Int64(position * 1000) - Int64(offsetMs))
        return entries.last(where: { $0.start <= ms })?.row
    }

    /// A gap has no active line. The following sung line can still be previewed.
    func liveRows(at position: Double, offsetMs: Int32) -> (current: Int?, next: Int?) {
        guard position.isFinite, (0...604800).contains(position) else { return (nil, nil) }
        let ms = max(0, Int64(position * 1000) - Int64(offsetMs))
        let index = entries.lastIndex { $0.start <= ms }
        let upcoming = entries.dropFirst((index ?? -1) + 1).first { $0.row != nil }
        return (index.flatMap { entries[$0].row }, upcoming?.row)
    }

    // Let a long instrumental passage remain valid without heartbeat updates.
    func liveValidity(position: Double, offsetMs: Int32, rate: Double, duration: Double) -> TimeInterval {
        guard position.isFinite, rate.isFinite, rate > 0 else { return 35 }
        let offset = Double(offsetMs) / 1000
        let next = entries.first { Double($0.start) / 1000 + offset > position }
        let boundary = next.map { Double($0.start) / 1000 + offset } ?? duration
        guard boundary.isFinite else { return 35 }
        return max(35, (boundary - position) / rate + 15)
    }

    var hasTimedLines: Bool { entries.contains { $0.row != nil } }

    // Keep bracketed vocals such as [oh oh oh] and inline lyrics.
    private static func isHeading(_ text: String) -> Bool {
        guard text.first == "[", text.last == "]" else { return false }
        return text.range(
            of: #"^\[\s*(?:intro|outro|verse|(?:pre|post)[ -]?chorus|chorus|"#
                + #"refrain|bridge|hook|interlude|instrumental|breakdown|break|"#
                + #"벌스|버스|코러스|쵸러스|코러쓰|후렴구?|프리코러스|브[리릿]지|인트로|아웃트로|간주)"#
                + #"(?:\s*\d+)?(?:\s*[:：][^\]\n]+)?\s*\]$"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }
}

/// A handoff may briefly have no timed document. Ending a card at this point
/// prevents it from returning while playback continues behind the Lock Screen.
struct LiveLyricsRecovery {
    private var missingSince: Date?
    private var retryAt = Date.distantPast
    private var failures = 0

    mutating func keepCard(synced: Bool, pending: Bool, now: Date) -> Bool {
        if synced || pending {
            missingSince = nil
            return true
        }
        if let missingSince { return now.timeIntervalSince(missingSince) < 12 }
        missingSince = now
        return true
    }

    mutating func requestFailed(at now: Date) {
        failures += 1
        retryAt = now.addingTimeInterval(failures == 1 ? 3 : 15)
    }

    func canRequest(at now: Date) -> Bool {
        failures < 3 && now >= retryAt
    }
}

/// This override belongs only to the system player. Never edit the queue entry,
/// Discord presence, or library metadata when a lyric changes.
struct NowPlayingLyric {
    private(set) var trackID: String?
    private var artist = ""
    private var line: String?
    var displayedArtist: String { line ?? artist }

    mutating func metadata(id: String, artist: String) {
        if trackID != id { line = nil }
        trackID = id
        self.artist = artist
    }

    mutating func replace(_ text: String?, for id: String?) -> Bool {
        guard trackID != nil, id == nil || id == trackID else { return false }
        let value = text?.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let next = value.flatMap { $0.isEmpty ? nil : String($0.prefix(160)) }
        guard line != next else { return false }
        line = next
        return true
    }
}

/// Activity.update returning does not confirm delivery. Track an unchanged
/// observed row across submissions, even if the desired row keeps advancing.
struct LiveLyricsDelivery {
    enum Action { case wait, retry, switchPlayer }
    private var stalledSince: Date?
    private var observedRow: Int?
    private var retrySentAt: Date?
    var checking: Bool { stalledSince != nil }

    mutating func check(sent: Int?, observed: Int?, background: Bool,
                        canSwitch: Bool, now: Date) -> Action {
        guard background, let sent, sent != observed else {
            self = Self()
            return .wait
        }
        guard let stalledSince, observedRow == observed else {
            self.stalledSince = now
            observedRow = observed
            retrySentAt = nil
            return .wait
        }
        // Give the retry a full second. A new line submission must not
        // defer this check while ActivityKit still holds the same old row.
        if let retrySentAt {
            return canSwitch && now.timeIntervalSince(retrySentAt) >= 1 ? .switchPlayer : .wait
        }
        guard now.timeIntervalSince(stalledSince) >= 1.5 else { return .wait }
        retrySentAt = now
        return .retry
    }
}
