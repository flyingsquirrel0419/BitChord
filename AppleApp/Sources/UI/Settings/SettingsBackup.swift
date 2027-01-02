import SwiftUI
import BitChordShared
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct SettingsBackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(data: configuration.file.regularFileContents ?? Data(), encoding: .utf8) ?? "{}"
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

@MainActor
enum BitChordBackup {
    static func suggestedName() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "bitchord-backup-\(formatter.string(from: Date()))"
    }

    private static func keys() throws -> Set<String> {
        let raw = Data(AppSettings.shared.exportPrefsJson().utf8)
        let shared = try JSONDecoder().decode([String: String].self, from: raw)
        return BackupArchive.additionalKeys.union(shared.keys)
    }

    static func snapshot() async throws -> BackupArchive {
        guard let sources = SourceRegistry.shared.backupSources() else { throw CocoaError(.fileWriteUnknown) }
        let history = try await ListeningStore.shared.backupData()
        return BackupArchive(settings: try BackupArchive.snapshot(defaults: .standard, keys: keys()),
                             sources: sources, listening: history)
    }

    static func restore(_ archive: BackupArchive) async throws {
        let allowed = try keys()
        let values = try archive.preferences(keys: allowed)
        try await ListeningStore.shared.restoreBackup(archive.listening) {
            SourceRegistry.shared.restoreBackupSources(raw: archive.sources)
        }
        // Absence in a full snapshot restores the app default on the destination.
        for key in allowed { UserDefaults.standard.set(values[key], forKey: key) }
    }

    private struct LegacyImport {
        let prefs: String
        let listening: Data?
        let genres: Bool?
    }

    static func importLegacy(_ data: Data) async throws -> Bool {
        let exported = Data(AppSettings.shared.exportPrefsJson().utf8)
        let plan = try await Task.detached(priority: .userInitiated) {
            try parseLegacy(data, exported: exported)
        }.value
        guard let plan else { return false }
        if let listening = plan.listening {
            try await ListeningStore.shared.restoreBackup(listening, allowLegacy: true)
        }
        AppSettings.shared.importPrefsJson(raw: plan.prefs)
        if let genres = plan.genres { PlatformSettings.shared.putBoolean(key: "replay_genres", value: genres) }
        return true
    }

    private nonisolated static func parseLegacy(_ data: Data, exported: Data) throws -> LegacyImport? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if obj["app"] != nil && (obj["app"] as? String != "bitchord" || obj["version"] as? Int != 1) { return nil }
        guard let known = try? JSONSerialization.jsonObject(with: exported) as? [String: Any] else { return nil }
        if obj["settings"] != nil {
            guard let preferences = PortablePreferences.android(obj, allowed: Set(known.keys)) else { return nil }
            return LegacyImport(prefs: preferences, listening: nil, genres: nil)
        }
        guard let prefs = (obj["prefs"] ?? obj) as? [String: Any] else { return nil }
        let compatible = prefs.filter { key, value in
            (known[key] != nil || key == "replay_genres") && (value is String || value is NSNumber)
        }
        guard !compatible.isEmpty,
              let payload = try? JSONSerialization.data(withJSONObject: compatible) else { return nil }
        let listening = try obj["listening"].map { value -> Data in
            guard JSONSerialization.isValidJSONObject(value) else { throw CocoaError(.fileReadCorruptFile) }
            return try JSONSerialization.data(withJSONObject: value)
        }
        let flag = (compatible["replay_genres"] as? String) ?? (compatible["replay_genres"] as? Bool).map { $0 ? "true" : "false" }
        return LegacyImport(prefs: String(decoding: payload, as: UTF8.self), listening: listening,
                            genres: flag.map { $0 == "true" })
    }
}
