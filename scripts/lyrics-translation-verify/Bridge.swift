import Foundation

// Stand-ins for the Kotlin bridge. Tests control when each reply arrives.
struct KotlinLong {
    let int64Value: Int64
    init(value: Int64) { int64Value = value }
}
enum LyricAlignment { case start, end }
struct LyricWordDto {
    let startMs: Int64
    let endMs: Int64
    let text: String
}
final class LyricLineDto {
    let timeMs: Int64
    let text: String
    let words: [LyricWordDto]
    let sungUntilMs: KotlinLong?
    let background: LyricLineDto?
    let alignment: LyricAlignment
    init(timeMs: Int64, text: String, words: [LyricWordDto] = [], sungUntilMs: KotlinLong? = nil,
         background: LyricLineDto? = nil, alignment: LyricAlignment = .start) {
        self.timeMs = timeMs
        self.text = text
        self.words = words
        self.sungUntilMs = sungUntilMs
        self.background = background
        self.alignment = alignment
    }
}
protocol TranslationCallback {
    func onResult(status: String, document: String, sourceLanguage: String, fromCache: Bool)
}
@MainActor final class LyricsBridge {
    static let shared = LyricsBridge()
    var requests: [(target: String, callback: TranslationCallback)] = []
    var codes: [String] = []
    func languagesJson() -> String {
        let items = codes.map { #"{"code":"\#($0)","name":"\#($0)","romanizable":false}"# }
        return #"{"translate":[\#(items.joined(separator: ","))],"romanize":[]}"#
    }
    func translate(trackId: String, linesJson: String, targetLanguageTag: String, callback: TranslationCallback) {
        requests.append((targetLanguageTag, callback))
    }
    func romanize(trackId: String, linesJson: String, targetLanguageTag: String, callback: TranslationCallback) {
        fatalError("Unexpected romanization")
    }
}
