import SwiftUI
import UniformTypeIdentifiers

@Observable @MainActor
private final class BackupGate {
    static let shared = BackupGate()
    var busy = false
}

/// Present from the visible row, including when pushed through a settings route.
/// Password edits invalidate this small view rather than the entire settings tree.
struct BackupActionRow: View {
    let importing: Bool
    private let gate = BackupGate.shared
    private enum Input { case encrypted(BackupEncryption), legacy(Data), unreadable }
    @State private var confirmImport = false
    @State private var exportPresented = false
    @State private var importPresented = false
    @State private var backupNote: String?
    @State private var backupPrompt = false
    @State private var backupPassword = ""
    @State private var pendingBackup: BackupEncryption?
    @State private var backupDocument: SettingsBackupFile?
    @State private var backupBusy = false

    var body: some View {
        Button {
            backupNote = nil
            if importing {
                confirmImport = true
            } else {
                pendingBackup = nil
                backupPassword = ""
                backupPrompt = true
            }
        } label: {
            SettingsLine(
                glyph: importing ? .importData : .export,
                title: importing ? "Import Data" : "Export Data",
                subtitle: backupNote ?? "Encrypted settings, addons and listening history"
            ) {
                if backupBusy { ProgressView() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(gate.busy)
        // Asked before the picker opens rather than after a file is chosen: the
        // thing being confirmed is that this device's own data is about to be
        // replaced, and that is true whichever file gets picked.
        .alert("Replace this device's data?", isPresented: $confirmImport) {
            Button("Cancel", role: .cancel) {}
            Button("Choose File") { importPresented = true }
        } message: {
            Text("This can replace settings, addons and listening history. Only import trusted files.")
        }
        .alert("Backup password", isPresented: $backupPrompt) {
            SecureField("Backup password", text: $backupPassword)
            Button("Cancel", role: .cancel) {
                backupPassword = ""
                pendingBackup = nil
            }
            Button("OK") { processBackup() }
                .disabled(backupPassword.count < 8)
        } message: {
            Text("Use at least 8 characters. Keep this password to restore your backup.")
        }
        .fileExporter(
            isPresented: $exportPresented,
            document: backupDocument,
            contentType: .json,
            defaultFilename: BitChordBackup.suggestedName()
        ) { result in
            backupDocument = nil
            switch result {
            case .success: backupNote = "Settings exported"
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { backupNote = "Backup failed" }
            }
        }
        .fileImporter(isPresented: $importPresented, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else {
                if case .failure(let error) = result, (error as NSError).code != NSUserCancelledError {
                    backupNote = "Backup failed"
                }
                return
            }
            guard !gate.busy else { return }
            gate.busy = true
            backupBusy = true
            backupNote = nil
            Task { @MainActor in
                let start = PlaybackDebugLog.shared.developerEnabled ? Date() : nil
                defer { finish(start, phase: "read") }
                let input = await Task.detached(priority: .userInitiated) { () -> Input in
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else { return .unreadable }
                    if let file = try? JSONDecoder().decode(BackupEncryption.self, from: data),
                       file.app == "bitchord", file.version == 2 { return .encrypted(file) }
                    return .legacy(data)
                }.value
                switch input {
                case .encrypted(let file):
                    pendingBackup = file
                    backupPassword = ""
                    backupPrompt = true
                case .legacy(let data):
                    do {
                        backupNote = try await BitChordBackup.importLegacy(data)
                            ? "Imported. Restart BitChord to apply all settings." : "Unsupported settings file"
                    } catch ListeningStore.RestoreFailure.storage {
                        backupNote = "Could not save listening history. Check free space and try again."
                    } catch is ListeningStore.RestoreFailure {
                        backupNote = "Backup failed"
                    } catch {
                        backupNote = "Unsupported settings file"
                    }
                case .unreadable:
                    backupNote = "Backup failed"
                }
            }
        }
    }

    private func processBackup() {
        guard !gate.busy else { return }
        gate.busy = true
        let password = backupPassword
        let input = pendingBackup
        backupPassword = ""
        pendingBackup = nil
        backupBusy = true
        backupNote = nil
        Task { @MainActor in
            let start = PlaybackDebugLog.shared.developerEnabled ? Date() : nil
            defer { finish(start, phase: input == nil ? "export" : "restore") }
            do {
                if let input {
                    let archive = try await Task.detached(priority: .userInitiated) {
                        try input.decrypt(password: password)
                    }.value
                    try await BitChordBackup.restore(archive)
                    backupNote = "Imported. Restart BitChord to apply all settings."
                } else {
                    let archive = try await BitChordBackup.snapshot()
                    let text = try await Task.detached(priority: .userInitiated) {
                        try BackupEncryption.encrypt(archive, password: password)
                    }.value
                    backupDocument = SettingsBackupFile(text: text)
                    exportPresented = true
                }
            } catch ListeningStore.RestoreFailure.storage {
                backupNote = "Could not save listening history. Check free space and try again."
            } catch is ListeningStore.RestoreFailure {
                backupNote = "Backup failed"
            } catch {
                backupNote = input == nil ? "Backup failed" : "Wrong password or invalid backup"
            }
        }
    }

    private func finish(_ start: Date?, phase: String) {
        gate.busy = false
        backupBusy = false
        guard let start else { return }
        let failed = backupNote != nil && backupNote != "Imported. Restart BitChord to apply all settings."
        PlaybackDebugLog.shared.record("Backup phase=\(phase) failed=\(failed) elapsed_ms=\(Int(Date().timeIntervalSince(start) * 1000))")
    }
}
