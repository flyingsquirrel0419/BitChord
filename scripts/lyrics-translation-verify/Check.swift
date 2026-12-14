import Foundation

@main struct Check {
    @MainActor static func main() async throws {
        let bridge = LyricsBridge.shared
        bridge.codes = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
            .split(separator: "\n").map(String.init)
        precondition(!bridge.codes.isEmpty)
        let translator = LyricsTranslator()
        let line = LyricLineDto(timeMs: 500, text: "Hello", alignment: .end)
        let gap = LyricLineDto(timeMs: 2000, text: "")
        func request(_ preferred: String, locale: String = "ko_KR") {
            translator.translateAutomatically(trackId: "track", lines: [line, gap],
                                               preferred: preferred, locale: Locale(identifier: locale), engine: .google)
        }
        for code in bridge.codes {
            request(code)
            precondition(bridge.requests.last?.target == code, code)
        }
        request("", locale: "zh_Hant_HK")
        precondition(bridge.requests.last?.target == "zh-TW")
        request("")
        precondition(bridge.requests.last?.target == "ko")
        let count = bridge.requests.count
        request("")
        precondition(bridge.requests.count == count)
        let reply = #"{"lines":[{"timeMs":500,"text":"안녕"},{"timeMs":2000,"text":""}]}"#
        bridge.requests.last!.callback.onResult(status: "translated", document: reply, sourceLanguage: "en", fromCache: true)
        await Task.yield()
        precondition(translator.subtitle(at: 0, original: line) == "안녕")
        precondition(translator.subtitle(at: 1, original: gap) == nil)
        precondition(line.text == "Hello" && line.alignment == .end)
        request("fr")
        let stale = bridge.requests.last!.callback
        request("de")
        stale.onResult(status: "translated", document: reply, sourceLanguage: "en", fromCache: false)
        await Task.yield()
        precondition(translator.outcome == .working && translator.translatedLines == nil)
        bridge.requests.last!.callback.onResult(status: "translated", document: "{}", sourceLanguage: "", fromCache: false)
        await Task.yield()
        precondition(translator.outcome == .unavailable)
        request("de")
        precondition(translator.outcome == .unavailable)
        translator.reset()
        request("de")
        precondition(translator.outcome == .working)
        translator.reset()
        bridge.requests.last!.callback.onResult(status: "translated", document: reply, sourceLanguage: "en", fromCache: false)
        await Task.yield()
        precondition(translator.outcome == .idle && translator.translatedLines == nil)
        request("en")
        bridge.requests.last!.callback.onResult(status: "same", document: "", sourceLanguage: "en", fromCache: false)
        await Task.yield()
        precondition(translator.outcome == .alreadyInLanguage(language: "en"))
        precondition(translator.subtitle(at: 0, original: line) == nil)
        print("Passed automatic translation checks for \(bridge.codes.count) target codes")
        let originalRequests = bridge.requests.count
        let heading = LyricLineDto(timeMs: 0, text: "[Chorus]")
        let duet = LyricLineDto(timeMs: 700, text: "Stay", background: LyricLineDto(timeMs: 800, text: "Please"))
        let rows = [heading, line, duet, gap, line]
        func local(_ engine: LyricsTranslator.Engine = .device) {
            translator.translateAutomatically(trackId: "local", lines: rows, preferred: "ko",
                                               locale: Locale(identifier: "en"), engine: engine)
        }
        local()
        let job = translator.deviceJob!
        local()
        precondition(job.id == translator.deviceJob?.id && job.batch.groups.map(\.text) == ["Hello\nStay", "Hello", "Please"])
        var calls = [[String]]()
        let result = try await job.batch.translate { inputs in
            calls.append(inputs)
            if inputs.count == 1 { return [0: "있어 줘"] }
            return [2: "제발", 0: "collapsed verse", 1: "안녕"]
        }
        precondition(calls.count == 2 && calls[1] == ["Stay"])
        precondition(result == [2: "안녕", 4: "있어 줘", 5: "제발", 8: "안녕"])
        local(.fluent)
        translator.finishDevice(job, lines: rows, results: result)
        precondition(translator.outcome == .working && translator.translatedLines == nil)
        let active = translator.deviceJob!
        var seenSlots: [Int] = []
        var progressiveCalls = [[String]]()
        let streamed = try await active.batch.translate(progress: { slot, text in
            seenSlots.append(slot)
            translator.publishSlot(slot, text: text, job: active, lines: rows)
            if seenSlots.count == 1 {
                precondition(translator.outcome == .working && translator.subtitle(at: 1, original: line) == "안녕")
                precondition(translator.subtitle(at: 2, original: duet) == nil)
            }
        }) { texts in
            progressiveCalls.append(texts)
            let fake = ["Hello\nStay": "안녕\n있어 줘", "Hello": "안녕", "Please": "제발"]
            return Dictionary(uniqueKeysWithValues: texts.enumerated().map { ($0.offset, fake[$0.element]!) })
        }
        precondition(progressiveCalls == [["Hello\nStay"], ["Hello", "Please"]])
        precondition(seenSlots == [2, 4, 8, 5] && streamed == result)
        translator.publishSlot(2, text: "old", job: job, lines: rows)
        precondition(translator.subtitle(at: 1, original: line) == "안녕")
        translator.finishDevice(active, lines: rows, results: result, cached: true)
        precondition(translator.outcome == .done(language: "ko", fromCache: true))
        precondition(translator.subtitle(at: 2, original: duet) == "있어 줘\n제발")
        precondition(translator.subtitle(at: 0, original: heading) == nil)
        precondition(translator.subtitle(at: 3, original: gap) == nil)
        precondition(translator.translatedLines?.map(\.timeMs) == rows.map(\.timeMs))
        local()
        translator.finishDevice(translator.deviceJob!, lines: rows, results: [:])
        precondition(translator.outcome == .unavailable)
        translator.reset()
        local()
        translator.finishDevice(translator.deviceJob!, lines: rows, results: nil, same: true)
        precondition(translator.outcome == .alreadyInLanguage(language: "ko"))
        precondition(bridge.requests.count == originalRequests)
        precondition(LyricBatch.languageID("zh-TW") == "zh-Hant" && LyricBatch.languageID("iw") == "he")
        let large = LyricBatch(front: (0..<104).map { "Verse \($0)" }, backing: Array(repeating: nil, count: 104))
        var sizes = [Int]()
        let mapped = try await large.translate { inputs in
            sizes.append(inputs.count)
            return Dictionary(uniqueKeysWithValues: inputs.enumerated().map { ($0.offset, $0.element) })
        }
        precondition(sizes == [12, 12, 2] && mapped == large.words)
        // SwiftUI can recreate a translation session after publishing part of a verse.
        let resume = LyricBatch.Resume()
        let verse = LyricBatch(front: ["one", "two", "three"], backing: [nil, nil, nil])
        var published: [Int] = []
        let interrupted = Task { @MainActor in
            try await verse.translate(progress: { slot, _ in
                published.append(slot)
                withUnsafeCurrentTask { $0?.cancel() }
            }, resume: resume) { _ in [0: "a\nb\nc"] }
        }
        do {
            _ = try await interrupted.value
            preconditionFailure("Progress cancellation must stop delivery")
        } catch is CancellationError {}
        let resumed = try await verse.translate(progress: { slot, _ in published.append(slot) },
                                                resume: resume) { _ in
            preconditionFailure("A resumed session repeated completed inference")
        }
        precondition(published == [0, 2, 4] && resumed == [0: "a", 2: "b", 4: "c"])
        let fresh = try await verse.translate(resume: LyricBatch.Resume()) { _ in [0: "x\ny\nz"] }
        precondition(fresh[0] == "x")
        let cancelled = Task { @MainActor in
            try await large.translate { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return [:]
            }
        }
        do {
            _ = try await cancelled.value
            preconditionFailure("Cancelled inference should stop before the next batch")
        } catch is CancellationError {}
        translator.reset()
        local()
        let expired = translator.deviceJob!
        request("fr")
        translator.finishDevice(expired, lines: rows, results: result)
        precondition(translator.outcome == .working && translator.deviceJob == nil && translator.translatedLines == nil)
        print("Passed on-device batch, alignment, provider isolation and stale result checks")
    }
}
