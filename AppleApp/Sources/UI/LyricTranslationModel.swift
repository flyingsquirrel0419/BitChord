import SwiftUI
import NaturalLanguage
import Translation
import CryptoKit
import BitChordShared

extension LyricsTranslator.Engine {
    var availability: LanguageAvailability {
        if #available(iOS 26.4, macOS 26.4, *) {
            return LanguageAvailability(preferredStrategy: self == .fluent ? .highFidelity : .lowLatency)
        }
        return LanguageAvailability()
    }

    func configuration(from source: Locale.Language, to target: Locale.Language) -> TranslationSession.Configuration {
        if #available(iOS 26.4, macOS 26.4, *) {
            return .init(source: source, target: target, preferredStrategy: self == .fluent ? .highFidelity : .lowLatency)
        }
        return .init(source: source, target: target)
    }
}

private func languageName(_ code: String) -> String {
    Locale.current.localizedString(forIdentifier: code) ?? code
}

/// The system owns the language packs and asks for consent before installation.
struct LyricModelSettings: View {
    let target: String
    let engine: LyricsTranslator.Engine
    @State private var languages: [String] = []
    @State private var source = "en"

    var body: some View {
        Section {
            if !languages.isEmpty {
                Picker("From", selection: $source) {
                    ForEach(languages, id: \.self) { code in Text(languageName(code)).tag(code) }
                }
            } else {
                Text("No on-device languages available yet")
            }
            LabeledContent("To", value: languageName(target))
            if !languages.isEmpty {
                LyricModelSession(engine: engine, target: target, source: source)
                    .id("\(source)|\(target)|\(engine.rawValue)")
            }
        } header: {
            Text("On-Device Languages · Experimental")
        } footer: {
            Text("Choose a source to prepare for offline use. Lyrics detect their language automatically. Manage downloaded languages in system settings.")
        }
        .task(id: engine) {
            let supported = await engine.availability.supportedLanguages
            guard !Task.isCancelled else { return }
            languages = supported.map(\.minimalIdentifier).sorted {
                languageName($0).localizedStandardCompare(languageName($1)) == .orderedAscending
            }
            if !languages.contains(source) || Locale.Language(identifier: source).isEquivalent(to: Locale.Language(identifier: target)) {
                source = languages.first { !Locale.Language(identifier: $0).isEquivalent(to: Locale.Language(identifier: target)) } ?? "en"
            }
        }
    }
}

struct LyricModelSession: View {
    let engine: LyricsTranslator.Engine
    let target: String
    var source: String? = nil
    var batch: LyricBatch? = nil
    var resume: LyricBatch.Resume? = nil
    var progress: ((Int, String) -> Void)? = nil
    var finish: ([Int: String]?, Bool, Bool) -> Void = { _, _, _ in }
    @State private var documentKey: String? = nil

    private enum Phase { case checking, same, missing, installed, running, unsupported, failed }
    @State private var phase: Phase = .checking
    @State private var detected = ""
    @State private var configuration: TranslationSession.Configuration? = nil
    @State private var attempt = 0
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lyrics_installed_model_revision") private var installedRevision = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch phase {
            case .checking:
                if batch == nil { ProgressView("Checking languages…") }
                else { Text("Checking translation…") }
            case .same: Text("Choose two different languages")
            case .missing:
                Button {
                    start()
                } label: {
                    Label("Download \(languageName(detected)) → \(languageName(target))", systemImage: "arrow.down.circle")
                }
            case .installed: Label("Ready offline", systemImage: "checkmark.circle")
            case .running:
                if batch == nil { ProgressView("Preparing languages…") }
                else { Text("Translating…") }
            case .unsupported:
                Text("On-device translation unavailable for \(languageName(detected)) → \(languageName(target)). Choose another language or Google Translate in settings.")
            case .failed:
                HStack {
                    Text("Couldn’t prepare or translate this language pair.")
                    Button("Retry") { attempt &+= 1 }
                }
            }
        }
        .onChange(of: phase) { _, state in
            guard state != .checking else { return }
            PlaybackDebugLog.shared.record("lyrics model: engine=\(engine.rawValue) pair=\(detected)->\(target) phase=\(state)")
        }
        .onChange(of: installedRevision) { _, _ in
            if batch != nil && phase == .missing { attempt &+= 1 }
        }
        .onChange(of: scenePhase) { _, state in
            if state == .active && (phase == .missing || phase == .installed) { attempt &+= 1 }
        }
        .task(id: attempt) {
            configuration = nil
            phase = .checking
            if let source {
                detected = source
            } else if let batch {
                let (key, cached) = await Self.cached(batch, engine: engine.rawValue, target: target)
                guard !Task.isCancelled else { return }
                if let cached { finish(cached, false, true); return }
                documentKey = key
                let code = await Self.detect(batch)
                guard !Task.isCancelled else { return }
                guard let code else { finish(nil, false, false); return }
                detected = code
            }
            let from = Locale.Language(identifier: detected)
            let to = Locale.Language(identifier: target)
            if from.isEquivalent(to: to) {
                phase = .same
                finish(nil, true, false)
                return
            }
            let status = await engine.availability.status(from: from, to: to)
            guard !Task.isCancelled else { return }
            switch status {
            case .installed:
                if batch == nil { phase = .installed } else { start() }
            case .supported: phase = .missing
            case .unsupported: phase = .unsupported
            @unknown default: phase = .unsupported
            }
        }
        .translationTask(configuration) { session in
            do {
                if batch != nil {
                    try await AnalysisTurns.translation {
                        try await session.prepareTranslation()
                    }
                } else {
                    // Installation may wait for user consent.
                    try await session.prepareTranslation()
                }
                try Task.checkCancellation()
                if let batch {
                    let result = try await Self.translate(batch, using: session, resume: resume, progress: progress)
                    try Task.checkCancellation()
                    if let documentKey, batch.complete(result) {
                        await Self.save(result, key: documentKey)
                    }
                    try Task.checkCancellation()
                    finish(result, false, false)
                } else {
                    phase = .installed
                    installedRevision &+= 1
                }
            } catch {
                if !Task.isCancelled { phase = .failed }
            }
        }
    }

    private func start() {
        phase = .running
        configuration = engine.configuration(from: Locale.Language(identifier: detected),
                                             to: Locale.Language(identifier: target))
    }

    nonisolated private static func detect(_ batch: LyricBatch) async -> String? {
        let sample = batch.groups.prefix(12).map(\.text).joined(separator: "\n")
        return NLLanguageRecognizer.dominantLanguage(for: sample)?.rawValue
    }

    nonisolated private static func cached(_ batch: LyricBatch, engine: String, target: String) async -> (String?, [Int: String]?) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(batch.words) else { return (nil, nil) }
        let key = engine + "|" + target + "|" + Data(SHA256.hash(data: data)).base64EncodedString()
        guard let json = LyricsBridge.shared.cachedDeviceLyrics(key: key),
              let result = try? JSONDecoder().decode([Int: String].self, from: Data(json.utf8)),
              batch.complete(result) else { return (key, nil) }
        return (key, result)
    }

    nonisolated private static func save(_ result: [Int: String], key: String) async {
        guard !Task.isCancelled, let data = try? JSONEncoder().encode(result) else { return }
        LyricsBridge.shared.storeDeviceLyrics(key: key, document: String(decoding: data, as: UTF8.self))
    }

    private static func translate(_ batch: LyricBatch, using session: TranslationSession, resume: LyricBatch.Resume?,
                                  progress: ((Int, String) -> Void)?) async throws -> [Int: String] {
        try await batch.translate(progress: progress, resume: resume) { texts in
            let requests = texts.enumerated().map { index, text in
                TranslationSession.Request(sourceText: text, clientIdentifier: String(index))
            }
            var results: [Int: String] = [:]
            try await AnalysisTurns.translation {
                for response in try await session.translations(from: requests) {
                    guard let key = response.clientIdentifier, let index = Int(key) else { continue }
                    results[index] = response.targetText
                }
            }
            return results
        }
    }
}
