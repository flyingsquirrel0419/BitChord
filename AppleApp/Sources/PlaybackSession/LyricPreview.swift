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
            if let last = entries.last, last.start > start { ordered = false }
            if !text.isEmpty { hasTimedLines = true }
            entries.append((start, text.isEmpty ? nil : index))
        }
    }

    private var ordered = true
    private(set) var hasTimedLines = false

    // Preserve document order for malformed timestamps and choose the last
    // matching row when multiple lines start together.
    private func currentIndex(_ ms: Int64) -> Int? {
        guard ordered else { return entries.lastIndex { $0.start <= ms } }
        var lower = 0, upper = entries.count
        while lower < upper {
            let mid = (lower + upper) / 2
            if entries[mid].start <= ms { lower = mid + 1 }
            else { upper = mid }
        }
        return lower == 0 ? nil : lower - 1
    }

    func row(at position: Double, offsetMs: Int32) -> Int? {
        guard position.isFinite, (0...604800).contains(position) else { return nil }
        let ms = Int64(position * 1000) - Int64(offsetMs)
        return currentIndex(ms).flatMap { entries[$0].row }
    }

    /// A gap has no active line. The following sung line can still be previewed.
    func liveRows(at position: Double, offsetMs: Int32) -> (current: Int?, next: Int?) {
        guard position.isFinite, (0...604800).contains(position) else { return (nil, nil) }
        let ms = Int64(position * 1000) - Int64(offsetMs)
        let index = currentIndex(ms)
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

/// Keep a single user-started task through a continuous listening session.
/// Near its deadline, budget for the remaining audio and a brief handoff.
struct LyricsSyncWindow {
    static let initialDuration = 15 * 60
    private(set) var duration = initialDuration
    enum Step: Equatable { case syncing(Int), finished, paused, launchTimeout }
    let start: TimeInterval
    private var idleSince: TimeInterval?

    init(start: TimeInterval) { self.start = start }

    mutating func step(at now: TimeInterval, playing: Bool, launched: Bool, remaining: TimeInterval = 0) -> Step {
        let elapsed = max(0, now - start)
        if !launched && elapsed >= 10 { return .launchTimeout }
        if playing { idleSince = nil }
        else if let idleSince {
            if now - idleSince >= 30 { return .paused }
        } else { idleSince = now }
        if launched && playing && elapsed >= Double(duration - 15) {
            // Unknown durations (including room streams) still have a finite
            // horizon. A stopped player never extends the task.
            let audio = remaining.isFinite && remaining > 0 ? min(remaining, 604800) : 0
            duration = Int(elapsed.rounded(.up)) + Int(audio.rounded(.up)) + 45
        }
        if elapsed >= Double(duration) { return .finished }
        return .syncing(Int(elapsed))
    }
}

/// A foreground play action can precede the decoder, timed lyrics and card.
/// Consume it once. Neither a stale request nor a later automatic handoff
/// should launch another system job.
struct LyricsSyncIntent {
    private var target: String?
    private var deadline: TimeInterval = 0

    mutating func request(track: String, now: TimeInterval) {
        target = track
        deadline = now + 20
    }

    mutating func consume(track: String, now: TimeInterval, foreground: Bool, ready: Bool) -> Bool {
        guard let target else { return false }
        guard foreground, target == track, now < deadline else {
            self.target = nil
            return false
        }
        guard ready else { return false }
        self.target = nil
        return true
    }
}

/// Only repeat a still-current payload. A delayed ActivityKit readback must
/// never postpone a new line, a seek, or the switch to a different song.
struct LiveLyricsRetry {
    private(set) var deferred = false
    private(set) var attempts = 0
    private var lastRetry: TimeInterval?
    private(set) var checkAt: TimeInterval?

    mutating func submitted(at now: TimeInterval, retry: Bool) {
        deferred = false
        if retry {
            attempts += 1
            lastRetry = now
        } else {
            attempts = 0
        }
        checkAt = now + 1
    }

    mutating func observe(at now: TimeInterval, matched: Bool, eligible: Bool) -> Bool {
        checkAt = nil
        if matched { lastRetry = nil }
        guard !matched, eligible, attempts < 2 else { return false }
        // After a missed retry, allow four seconds for delivery. A new
        // submission replaces this deadline instead of replaying old words.
        if let lastRetry, now < lastRetry + 4 {
            checkAt = lastRetry + 4
            deferred = true
            return false
        }
        return true
    }
}
