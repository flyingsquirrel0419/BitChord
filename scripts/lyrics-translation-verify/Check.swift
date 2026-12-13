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
                                               preferred: preferred, locale: Locale(identifier: locale))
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
    }
}
