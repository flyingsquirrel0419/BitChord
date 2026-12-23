#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class DriveBackup {
    static let shared = DriveBackup()
    private let defaults = UserDefaults.standard
    private var filePrefix: String {
        let key = "backup.installation"
        if let existing = defaults.string(forKey: key) { return existing }
        let prefix = UUID().uuidString
        defaults.set(prefix, forKey: key)
        return prefix
    }

    private let bookmarkKey = "backup.selectedFolder"
    private(set) var active = UserDefaults.standard.data(forKey: "backup.selectedFolder") != nil
    private(set) var writing = false
    private(set) var failed = false
    private(set) var last = UserDefaults.standard.object(forKey: "backup.lastWrite") as? Date

    func disconnect() {
        guard !writing else { return }
        defaults.removeObject(forKey: bookmarkKey)
        defaults.removeObject(forKey: "backup.lastWrite")
        last = nil
        active = false
        failed = false
    }

    func select(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else { failed = true; return }
        defer { url.stopAccessingSecurityScopedResource() }
        do {
            let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(bookmark, forKey: bookmarkKey)
            active = true
            runIfDue(force: true)
        } catch { failed = true }
    }

    func runIfDue(force: Bool = false) {
        guard active, !writing, let bookmark = defaults.data(forKey: bookmarkKey),
              force || Date().timeIntervalSince(last ?? .distantPast) >= 86400 else { return }
        writing = true
        Task {
            let started = PlaybackDebugLog.beginTiming()
            defer {
                writing = false
                PlaybackDebugLog.finish(started, "folder backup")
            }
            let snapshot = Data(BitChordBackup.exportText().utf8)
            let day = Int(Date().timeIntervalSince1970 / 86400)
            let prefix = filePrefix
            let success = await Task.detached(priority: .utility) {
                // Never rotate out a good snapshot if listening history encoding failed.
                guard let root = try? JSONSerialization.jsonObject(with: snapshot) as? [String: Any],
                      let history = root["listening"] as? [String: Any], !history.isEmpty,
                      root["prefs"] is [String: Any] else { return false }
                var stale = false
                guard let folder = try? URL(resolvingBookmarkData: bookmark, options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &stale),
                      !stale, folder.startAccessingSecurityScopedResource() else { return false }
                defer { folder.stopAccessingSecurityScopedResource() }
                let url = folder.appendingPathComponent("BitChord-\(prefix)-\(day % 7).json")
                var failure: NSError?
                var written = false
                NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &failure) { target in
                    do {
                        try snapshot.write(to: target, options: .atomic)
                        written = true
                    } catch { written = false }
                }
                return written && failure == nil
            }.value
            failed = !success
            if success {
                last = Date()
                defaults.set(last, forKey: "backup.lastWrite")
            }
            PlaybackDebugLog.shared.record(success ? "folder backup saved" : "folder backup failed")
        }
    }
}

struct DriveBackupRow: View {
    @State private var picking = false
    private let backup = DriveBackup.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "Google Drive").font(.headline)
            Text("Choose a private Drive folder in Files for daily settings and history backups.")
                .font(.footnote).foregroundStyle(.secondary)
            if backup.active {
                if let last = backup.last { Text(last, style: .relative) }
                if backup.failed { Button("Retry") { backup.runIfDue(force: true) } }
                Button("Disconnect", role: .destructive) { backup.disconnect() }
            } else {
                Button { picking = true } label: { Text(backup.failed ? LocalizedStringKey("Retry") : LocalizedStringKey("Enable")) }
            }
            if backup.writing { ProgressView() }
        }
        .buttonStyle(.borderless)
        .disabled(backup.writing)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { backup.select(url) }
        }
    }
}
#endif
