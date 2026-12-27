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

    static func snapshot() throws -> BackupArchive {
        guard let sources = SourceRegistry.shared.backupSources(),
              let history = ListeningStore.shared.exportJSON() else { throw CocoaError(.fileWriteUnknown) }
        return BackupArchive(settings: try BackupArchive.snapshot(defaults: .standard, keys: keys()),
                             sources: sources, listening: history)
    }

    static func restore(_ archive: BackupArchive) throws {
        let allowed = try keys()
        let values = try archive.preferences(keys: allowed)
        guard ListeningStore.shared.acceptsBackup(archive.listening),
              SourceRegistry.shared.restoreBackupSources(raw: archive.sources) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // Absence in a full snapshot restores the app default on the destination.
        for key in allowed { UserDefaults.standard.set(values[key], forKey: key) }
        ListeningStore.shared.importJSON(archive.listening)
    }

    static func importText(_ raw: String) -> Bool {
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        if obj["app"] != nil && (obj["app"] as? String != "bitchord" || obj["version"] as? Int != 1) { return false }
        let exported = Data(AppSettings.shared.exportPrefsJson().utf8)
        guard let known = try? JSONSerialization.jsonObject(with: exported) as? [String: Any] else { return false }
        if obj["settings"] != nil {
            guard let preferences = PortablePreferences.android(obj, allowed: Set(known.keys)) else { return false }
            AppSettings.shared.importPrefsJson(raw: preferences)
            return true
        }
        guard let prefs = (obj["prefs"] ?? obj) as? [String: Any] else { return false }
        let compatible = prefs.filter { key, value in
            (known[key] != nil || key == "replay_genres") && (value is String || value is NSNumber)
        }
        guard !compatible.isEmpty,
              let payload = try? JSONSerialization.data(withJSONObject: compatible) else { return false }
        AppSettings.shared.importPrefsJson(raw: String(decoding: payload, as: UTF8.self))
        let flag = (compatible["replay_genres"] as? String) ?? (compatible["replay_genres"] as? Bool).map { $0 ? "true" : "false" }
        if let flag { PlatformSettings.shared.putBoolean(key: "replay_genres", value: flag == "true") }
        if let listening = obj["listening"], JSONSerialization.isValidJSONObject(listening),
           let data = try? JSONSerialization.data(withJSONObject: listening) {
            ListeningStore.shared.importJSON(data)
        }
        return true
    }
}
