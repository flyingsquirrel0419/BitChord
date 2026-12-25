import Foundation
import Observation
import BitChordShared

/// Translation and romanisation of the lyric on screen.
///
/// Two separate actions, and the distinction is the whole point: a Japanese lyric
/// asked for *in English* is a translation, and the same lyric asked for *as
/// romaji* is a pronunciation. Offering one control for both produced requests
/// that could not be answered — a translation endpoint asked for a romanisation
/// returns a translation, which is the wrong answer presented confidently.
@MainActor
@Observable
final class LyricsTranslator {
    enum Mode: String, CaseIterable, Identifiable {
        case translate
        case romanize
        var id: String { rawValue }

        var title: String {
            switch self {
            case .translate: return "Translate"
            case .romanize: return "Romanise"
            }
        }

        var subtitle: String {
            switch self {
            case .translate: return "Show the words in another language"
            case .romanize: return "Show them in Latin script, as a pronunciation"
            }
        }

        var symbol: String {
            switch self {
            case .translate: return "character.bubble"
            case .romanize: return "textformat.abc"
            }
        }
    }

    struct Language: Identifiable, Hashable, Decodable {
        var code: String
        var name: String
        var romanizable: Bool
        var id: String { code }
    }

    /// What the last request produced, so the pane can say so.
    enum Outcome: Equatable {
        case idle
        case working
        /// Translated. [fromCache] distinguishes "already done" from "just now".
        case done(language: String, fromCache: Bool)
        /// The lyric was already in that language, or already in Latin script.
        case alreadyInLanguage(language: String)
        /// Nothing — an empty lyric, a failure, a language the endpoint lacks.
        ///
        /// Not an error, and not reported as one: this is a normal outcome and the
        /// pane says so plainly rather than showing a failure.
        case unavailable
    }

    private(set) var outcome: Outcome = .idle
    private(set) var translatedLines: [LyricLineDto]?

    enum Engine: String, Sendable {
        case device, fluent, google
    }

    struct DeviceJob: Sendable {
        let id: Int
        let target: String
        let engine: Engine
        let batch: LyricBatch
        let resume = LyricBatch.Resume()
    }
    private(set) var deviceJob: DeviceJob?
    private var generation = 0
    private struct Request: Equatable {
        let engine: Engine
        let track: String
        let language: String
        let text: [String]
        let backing: [String?]
    }
    private var automaticRequest: Request?

    /// The pane can reappear or receive new timings without the words changing.
    func translateAutomatically(trackId: String, lines: [LyricLineDto], preferred: String, locale: Locale, engine: Engine) {
        guard !trackId.isEmpty, !lines.isEmpty else {
            reset()
            return
        }
        loadLanguages()
        let code = preferred.isEmpty ? locale.identifier : preferred
        guard let target = translationTarget(code) else {
            reset()
            outcome = .unavailable
            return
        }
        let request = Request(engine: engine, track: trackId, language: target.code,
                              text: lines.map(\.text), backing: lines.map { $0.background?.text })
        guard request != automaticRequest else { return }
        automaticRequest = request
        if engine == .google {
            run(mode: .translate, target: target, trackId: trackId, lines: lines) { _ in }
            return
        }
        generation &+= 1
        translatedLines = nil
        let batch = LyricBatch(front: request.text, backing: request.backing)
        guard !batch.groups.isEmpty else {
            deviceJob = nil
            outcome = .idle
            return
        }
        outcome = .working
        deviceJob = DeviceJob(id: generation, target: target.code, engine: engine, batch: batch)
    }

    func publishSlot(_ slot: Int, text: String, job: DeviceJob, lines: [LyricLineDto]) {
        guard deviceJob?.id == job.id, generation == job.id, job.batch.words[slot] != nil,
              lines.indices.contains(slot / 2), !text.isEmpty else { return }
        let index = slot / 2
        if translatedLines == nil { translatedLines = lines }
        guard let previous = translatedLines?[index] else { return }
        let row = Line(from: previous)
        if slot.isMultiple(of: 2) { row.text = text } else { row.background?.text = text }
        translatedLines?[index] = row.toModel()
    }

    func finishDevice(_ job: DeviceJob, lines: [LyricLineDto], results: [Int: String]?, same: Bool = false,
                      cached: Bool = false) {
        guard job.id == deviceJob?.id, job.id == generation, let request = automaticRequest,
              request.text == lines.map(\.text), request.backing == lines.map({ $0.background?.text }) else { return }
        deviceJob = nil
        if same { outcome = .alreadyInLanguage(language: job.target); return }
        guard let results, job.batch.complete(results) else { outcome = .unavailable; return }
        translatedLines = lines.enumerated().map { i, line in
            let copy = Line(from: line)
            copy.text = results[2 * i] ?? line.text
            if let backing = results[2 * i + 1] { copy.background?.text = backing }
            return copy.toModel()
        }
        outcome = .done(language: job.target, fromCache: cached)
    }

    func translationTarget(_ identifier: String) -> Language? {
        let tag = identifier.replacingOccurrences(of: "_", with: "-").lowercased()
        if let exact = translateLanguages.first(where: { $0.code.lowercased() == tag }) { return exact }
        let parts = tag.split(separator: "-")
        guard let base = parts.first else { return nil }
        let code: String
        switch base {
        case "zh":
            let traditional = parts.contains("hant") ||
                (!parts.contains("hans") && !Set(parts).isDisjoint(with: ["tw", "hk", "mo"]))
            code = traditional ? "zh-TW" : "zh-CN"
        case "he": code = "iw"
        case "fil": code = "tl"
        case "nb", "nn": code = "no"
        case "jv": code = "jw"
        case "in": code = "id"
        case "ji": code = "yi"
        default: code = String(base)
        }
        return translateLanguages.first { $0.code == code }
    }

    /// Both voices stay under their source row. Skip unchanged words and gaps.
    func subtitle(at index: Int, original: LyricLineDto) -> String? {
        guard let translatedLines, translatedLines.indices.contains(index) else { return nil }
        let translated = translatedLines[index]
        var parts: [String] = []
        for (source, result) in [(original.text, translated.text),
                                 (original.background?.text ?? "", translated.background?.text ?? "")] {
            let text = result.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty && text != source.trimmingCharacters(in: .whitespacesAndNewlines) {
                parts.append(text)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    private var translateLanguages: [Language] = []
    private var romanizeLanguages: [Language] = []
    private var loaded = false

    /// Languages for [mode], with the platform's own name where it has one.
    func languages(for mode: Mode) -> [Language] {
        let list = mode == .translate ? translateLanguages : romanizeLanguages
        return list.map { language in
            Language(
                code: language.code,
                // The platform's display name is localised into whatever the app is
                // set to, and the shared list's is not — so the platform's wins.
                name: AppLanguage.selected.localizedString(forIdentifier: language.code)
                    ?? language.name,
                romanizable: language.romanizable
            )
        }
    }

    /// Whether the lyric on screen is in a script that has a romanisation.
    ///
    /// A cheap all-Latin test, so the button can be absent rather than present
    /// and apologising — the overwhelmingly common case is a lyric that has
    /// nothing to romanise, and a control that always says "already romanised" is
    /// a control nobody needs.
    func canRomanize(lines: [LyricLineDto]) -> Bool {
        lines.contains { line in
            line.text.unicodeScalars.contains { scalar in
                CharacterSet.letters.contains(scalar) && !isLatin(scalar)
            }
        }
    }

    /// Run one translation or romanisation and hand back the new lines.
    func run(
        mode: Mode,
        target: Language,
        trackId: String,
        lines: [LyricLineDto],
        then: @escaping ([LyricLineDto]?) -> Void,
    ) {
        generation &+= 1
        deviceJob = nil
        let requestGeneration = generation
        let count = lines.count
        translatedLines = nil
        guard !lines.isEmpty else {
            outcome = .unavailable
            then(nil)
            return
        }
        guard let document = encode(lines) else {
            outcome = .unavailable
            then(nil)
            return
        }
        outcome = .working
        let settle: @Sendable (String, String, String, Bool) -> Void = { status, body, language, cached in
            Task { @MainActor in
                guard self.generation == requestGeneration else { return }
                switch status {
                case "translated":
                    guard let decoded = self.decode(body), decoded.count == count else {
                        self.outcome = .unavailable
                        then(nil)
                        return
                    }
                    self.translatedLines = decoded
                    self.outcome = .done(language: target.code, fromCache: cached)
                    then(decoded)
                case "same":
                    // Nothing to do, and nothing wrong. The original stays.
                    self.translatedLines = nil
                    self.outcome = language.isEmpty
                        ? .alreadyInLanguage(language: "")
                        : .alreadyInLanguage(language: language)
                    then(nil)
                default:
                    self.translatedLines = nil
                    self.outcome = .unavailable
                    then(nil)
                }
            }
        }
        let callback = TranslationAdapter(settle)
        if mode == .translate {
            LyricsBridge.shared.translate(
                trackId: trackId,
                linesJson: document,
                targetLanguageTag: target.code,
                callback: callback
            )
        } else {
            LyricsBridge.shared.romanize(
                trackId: trackId,
                linesJson: document,
                targetLanguageTag: target.code,
                callback: callback
            )
        }
    }

    /// Back to the lyric as fetched.
    func reset() {
        generation &+= 1
        deviceJob = nil
        automaticRequest = nil
        translatedLines = nil
        outcome = .idle
    }

    // MARK: - Plumbing

    func loadLanguages() {
        guard !loaded else { return }
        guard let data = LyricsBridge.shared.languagesJson().data(using: .utf8),
              let listing = try? JSONDecoder().decode(LanguageListing.self, from: data)
        else { return }
        loaded = true
        translateLanguages = listing.translate
        romanizeLanguages = listing.romanize
    }

    private struct LanguageListing: Decodable {
        let translate: [Language]
        let romanize: [Language]
    }

    private func encode(_ lines: [LyricLineDto]) -> String? {
        let document = LineList(lines: lines.map { Line(from: $0) })
        guard let data = try? JSONEncoder().encode(document) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func decode(_ document: String) -> [LyricLineDto]? {
        guard let data = document.data(using: .utf8),
              let list = try? JSONDecoder().decode(LineList.self, from: data)
        else { return nil }
        return list.lines.map { $0.toModel() }
    }

    // MARK: - Wire shape

    /**
     * The lyric as it crosses the bridge.
     *
     * A mirror rather than making [LyricLineDto] itself `Codable`: that type is a
     * Kotlin class, and its properties are not Swift `Codable` — a synthesised
     * conformance would not compile, and a hand-written one on an imported type is
     * not possible. So the shape is restated here, in the two directions, and the
     * two can be compared at a glance.
     */
    private struct LineList: Codable {
        let lines: [Line]
    }

    private final class Line: Codable {
        var timeMs: Int64
        var text: String
        // Kotlin omits default empty lists on line-synced lyrics and gaps.
        var words: [Word]?
        var sungUntilMs: Int64?
        var background: Line?

        struct Word: Codable {
            var startMs: Int64
            var endMs: Int64
            var text: String
        }

        // A class rather than a struct because the nesting is genuinely recursive
        // — a few provider formats put a background vocal inside a background
        // vocal — and a Swift value type cannot contain itself, not even through
        // another struct. Bounding it at one level instead would have meant picking
        // a depth nobody agreed to.

        init(from line: LyricLineDto) {
            timeMs = line.timeMs
            text = line.text
            words = line.words.map {
                Word(startMs: $0.startMs, endMs: $0.endMs, text: $0.text)
            }
            sungUntilMs = line.sungUntilMs?.int64Value
            background = line.background.map { Line(from: $0) }
        }

        func toModel() -> LyricLineDto {
            LyricLineDto(
                timeMs: timeMs,
                text: text,
                words: (words ?? []).map {
                    LyricWordDto(startMs: $0.startMs, endMs: $0.endMs, text: $0.text)
                },
                sungUntilMs: sungUntilMs.map { KotlinLong(value: $0) },
                background: background?.toModel(),
                // Left on the default side deliberately. A translation is drawn
                // under its original and is looked up by index, so the side comes
                // from the original at display time — see `translatedLines`. It is
                // a property of who was singing, and only the original knows.
                alignment: LyricAlignment.start
            )
        }
    }

    /// Whether a scalar is a letter outside the Latin blocks.
    private func isLatin(_ scalar: Unicode.Scalar) -> Bool {
        (0x0041...0x007A).contains(scalar.value)
            || (0x00C0...0x00FF).contains(scalar.value)
            || (0x0100...0x024F).contains(scalar.value)
            || (0x1E00...0x1EFF).contains(scalar.value)
    }
}

private final class TranslationAdapter: TranslationCallback {
    private let handler: @Sendable (String, String, String, Bool) -> Void
    init(_ handler: @escaping @Sendable (String, String, String, Bool) -> Void) {
        self.handler = handler
    }
    func onResult(
        status: String,
        document: String,
        sourceLanguage: String,
        fromCache: Bool
    ) {
        handler(status, document, sourceLanguage, fromCache)
    }
}

/// Keep a short verse together for context. Each row owns an even slot for
/// its lead vocal and an odd slot for backing vocals, including across gaps.
struct LyricBatch: Sendable {
    struct Group: Sendable {
        let slots: [Int]
        let text: String

        func aligned(_ translation: String) -> [Int: String]? {
            let parts = translation.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard parts.count == slots.count, !parts.contains("") else { return nil }
            return Dictionary(uniqueKeysWithValues: zip(slots, parts))
        }
    }

    private(set) var groups: [Group] = []
    private(set) var words: [Int: String] = [:]

    init(front: [String], backing: [String?]) {
        for voice in 0...1 {
            var slots: [Int] = []
            var length = 0
            func flush() {
                if !slots.isEmpty {
                    groups.append(Group(slots: slots, text: slots.compactMap { words[$0] }.joined(separator: "\n")))
                    slots.removeAll()
                    length = 0
                }
            }
            for i in front.indices {
                let raw = voice == 0 ? front[i] : (backing[i] ?? "")
                let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard text.contains(where: \.isLetter),
                      !(text.hasPrefix("[") && text.hasSuffix("]")) else { flush(); continue }
                if slots.count == 4 || length + text.count > 320 { flush() }
                let slot = 2 * i + voice
                words[slot] = text
                slots.append(slot)
                length += text.count
            }
            flush()
        }
    }

    func complete(_ results: [Int: String]) -> Bool {
        words.keys.allSatisfy { results[$0]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
    }

    static func languageID(_ tag: String) -> String {
        switch tag.lowercased() {
        case "zh-cn", "zh-sg": return "zh-Hans"
        case "zh-tw", "zh-hk", "zh-mo": return "zh-Hant"
        case "iw": return "he"
        case "tl": return "fil"
        case "jw": return "jv"
        case "no": return "nb"
        default: return tag
        }
    }

    /// Owned by one DeviceJob across SwiftUI view lifetimes. Never shared
    /// between tracks, language pairs or translation engines.
    @MainActor final class Resume {
        nonisolated init() {}
        fileprivate var cache: [String: String] = [:]
        fileprivate var published: [Int: String] = [:]
    }

    // Keep inference serial and bounded. A translated verse may have fewer
    // lines, in which case only its constituent lines are requested again.
    @MainActor
    func translate(progress: ((Int, String) -> Void)? = nil, resume: Resume? = nil, using perform: ([String]) async throws -> [Int: String]) async throws -> [Int: String] {
        #if canImport(BitChordShared)
        let measuredAt = PlaybackDebugLog.beginTiming()
        defer { PlaybackDebugLog.finish(measuredAt, "lyrics translation") }
        #endif
        let state = resume ?? Resume()
        func fetch(_ texts: [String]) async throws {
            var seen = Set<String>()
            let inputs = texts.filter { state.cache[$0] == nil && seen.insert($0).inserted }
            for offset in stride(from: 0, to: inputs.count, by: 12) {
                try Task.checkCancellation()
                let end = min(offset + 12, inputs.count)
                let slice = Array(inputs[offset..<end])
                let responses = try await perform(slice)
                try Task.checkCancellation()
                for (index, text) in responses where slice.indices.contains(index) {
                    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !value.isEmpty { state.cache[slice[index]] = value }
                }
            }
        }
        var result: [Int: String] = [:]
        if progress == nil { try await fetch(groups.map(\.text)) }
        // Return the first verse immediately, then amortize session calls
        // over small batches without changing the order of visible lines.
        for (index, group) in groups.enumerated() {
            try Task.checkCancellation()
            if progress != nil {
                if index == 0 {
                    try await fetch([group.text])
                } else if (index - 1).isMultiple(of: 4) {
                    try await fetch(groups[index...].prefix(4).map(\.text))
                }
            }
            if let value = state.cache[group.text], let aligned = group.aligned(value) {
                result.merge(aligned) { _, latest in latest }
            } else {
                try await fetch(group.slots.compactMap { words[$0] })
                for slot in group.slots {
                    if let text = words[slot] { result[slot] = state.cache[text] }
                }
            }
            if let progress {
                for slot in group.slots {
                    try Task.checkCancellation()
                    guard let text = result[slot], state.published[slot] != text else { continue }
                    progress(slot, text)
                    state.published[slot] = text
                    // The system may return an entire verse in one run-loop turn.
                    // Give each subtitle its own frame, including duplicate lines.
                    try await Task.sleep(for: .milliseconds(40))
                }
            }
        }
        return result
    }
}
