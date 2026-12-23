#if os(iOS)
import SwiftUI
import GoogleSignIn
import BitChordShared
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

@MainActor @Observable
final class GoogleDriveBackup {
    static let shared = GoogleDriveBackup()
    private static let scope = "https://www.googleapis.com/auth/drive.appdata"
    private static let scheme: String? = {
        guard let client = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String,
              client.range(of: #"^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$"#, options: .regularExpression) != nil,
              let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] else { return nil }
        let reversed = client.split(separator: ".").reversed().joined(separator: ".")
        return types.contains { ($0["CFBundleURLSchemes"] as? [String])?.contains(reversed) == true } ? reversed : nil
    }()
    static var configured: Bool { scheme != nil }

    static func handleCallback(_ url: URL) -> Bool {
        guard let incoming = url.scheme?.lowercased(), incoming.hasPrefix("com.googleusercontent.apps.") else { return false }
        if incoming == scheme { _ = GIDSignIn.sharedInstance.handle(url) }
        return true
    }

    enum Action: String { case connect, upload, restore }
    private(set) var email: String?
    private(set) var file: GoogleDriveAPI.File?
    private(set) var busy = false
    private(set) var failed = false
    private(set) var completed: Action?

    func signOut() {
        guard !busy else { return }
        GIDSignIn.sharedInstance.signOut()
        email = nil
        file = nil
        completed = nil
        failed = false
        PlaybackDebugLog.shared.record("drive signed out")
    }

    func perform(_ action: Action, presenter: UIViewController? = nil) {
        guard !busy, Self.configured else { return }
        busy = true
        failed = false
        completed = nil
        Task {
            let started = PlaybackDebugLog.beginTiming()
            defer {
                busy = false
                PlaybackDebugLog.finish(started, "drive \(action.rawValue)")
            }
            let auth = GIDSignIn.sharedInstance
            do {
                let user: GIDGoogleUser
                if action == .connect {
                    guard let presenter, presenter.viewIfLoaded?.window != nil else { throw DriveSnapshot.Failure.service }
                    user = try await auth.signIn(withPresenting: presenter, hint: nil, additionalScopes: [Self.scope]).user
                } else {
                    guard let current = auth.currentUser, current.profile?.email == email else { throw DriveSnapshot.Failure.service }
                    user = try await current.refreshTokensIfNeeded()
                }
                guard user.grantedScopes?.contains(Self.scope) == true, let account = user.profile?.email,
                      !account.isEmpty else { throw DriveSnapshot.Failure.service }
                let api = GoogleDriveAPI(token: user.accessToken.tokenString)
                switch action {
                case .connect:
                    file = try await api.latest()
                    email = account
                case .upload:
                    let prefs = AppSettings.shared.exportPrefsJson()
                    guard let history = ListeningStore.shared.exportJSON() else { throw DriveSnapshot.Failure.invalid }
                    let data = try await Task.detached(priority: .utility) {
                        try DriveSnapshot.encode(settings: prefs, history: history)
                    }.value
                    file = try await api.save(data, replacing: file)
                case .restore:
                    guard let file else { throw DriveSnapshot.Failure.invalid }
                    let snapshot = try await api.restore(file)
                    let prefs = try JSONEncoder().encode(snapshot.prefs)
                    try ListeningStore.shared.restoreValidatedMonths(snapshot.listening.months)
                    AppSettings.shared.importPrefsJson(raw: String(decoding: prefs, as: UTF8.self))
                }
                completed = action
                PlaybackDebugLog.shared.record("drive \(action.rawValue) completed")
            } catch {
                // Discard stale metadata and require a fresh account check on retry.
                auth.signOut()
                email = nil
                file = nil
                // GoogleSignIn 9.0 GIDSignIn.h defines kGIDSignInErrorCodeCanceled as -5.
                let cancelled = (error as NSError).domain == kGIDSignInErrorDomain && (error as NSError).code == -5
                failed = !cancelled
                PlaybackDebugLog.shared.record("drive \(action.rawValue) \(failed ? "failed" : "cancelled")")
            }
        }
    }
}

// Anchor the system sign-in UI to this sheet, including in iPad multiwindow.
private struct DrivePresenter: UIViewControllerRepresentable {
    let controller: UIViewController
    func makeUIViewController(context: Context) -> UIViewController { controller }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

struct DriveBackupRow: View {
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 12) {
                SettingsGlyph(kind: .storage)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Google Drive")
                    Text("Files").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing) { BackupDestinations() }
    }
}

private struct BackupDestinations: View {
    @Environment(\.dismiss) private var dismiss
    @State private var presenter = UIViewController()
    @State private var picking = false
    @State private var restoring = false
    @State private var replacing = false
    private let drive = GoogleDriveBackup.shared
    private let folder = DriveBackup.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Image(systemName: "lock.shield.fill")
                                .font(.title2).foregroundStyle(.white)
                                .frame(width: 46, height: 46)
                                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 13))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: "Google Drive").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                                if let email = drive.email {
                                    Text(verbatim: email).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Text("Only when you tap Back Up, BitChord saves selected settings and listening history in its private Drive space. It cannot read your other Drive files.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if !GoogleDriveBackup.configured {
                            Label("Google Drive is not configured in this build.", systemImage: "info.circle")
                                .font(.footnote.weight(.medium))
                        } else if drive.busy {
                            ProgressView().frame(maxWidth: .infinity)
                        } else if drive.email == nil {
                            if drive.failed {
                                Label("Google Drive could not complete the request. Sign in to try again.", systemImage: "exclamationmark.triangle")
                                    .font(.footnote)
                            }
                            Button { drive.perform(.connect, presenter: presenter) } label: {
                                Text("Sign In").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                        } else {
                            if let date = drive.file?.date {
                                Label {
                                    Text(date, format: .dateTime.year().month().day().hour().minute())
                                } icon: { Image(systemName: "clock") }
                            } else {
                                Text("No backup yet")
                            }
                            if drive.completed == .upload {
                                Label("Backup saved", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            } else if drive.completed == .restore {
                                Label("Imported to BitChord", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                            Button {
                                if drive.file == nil { drive.perform(.upload) } else { replacing = true }
                            } label: {
                                Label("Back Up", systemImage: "arrow.up.circle").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                            .confirmationDialog("Replace the Google Drive backup?", isPresented: $replacing, titleVisibility: .visible) {
                                Button("Back Up", role: .destructive) { drive.perform(.upload) }
                            }
                            Button { restoring = true } label: {
                                Label("Restore", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered).controlSize(.large).disabled(drive.file == nil)
                            .confirmationDialog("Importing a backup replaces the settings and listening history on this device. This cannot be undone.",
                                                isPresented: $restoring, titleVisibility: .visible) {
                                Button("Restore", role: .destructive) { drive.perform(.restore) }
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    if drive.email != nil {
                        Button("Sign Out", role: .destructive) { drive.signOut() }.disabled(drive.busy)
                    }
                }
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Files", systemImage: "folder.fill").font(.headline).accessibilityAddTraits(.isHeader)
                        Text("Save daily backups to a folder you choose. Use Import Data to restore a file.")
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if let last = folder.last { Text(last, format: .dateTime.year().month().day().hour().minute()).font(.footnote) }
                        if folder.writing { ProgressView() }
                    }.padding(.vertical, 4)
                    if folder.active {
                        if folder.failed { Button("Retry") { folder.runIfDue(force: true) } }
                        Button("Disconnect", role: .destructive) { folder.disconnect() }
                    } else {
                        Button { picking = true } label: {
                            if folder.failed { Text("Retry") } else { Text("Enable") }
                        }
                    }
                }.disabled(folder.writing || drive.busy)
            }
            .background(DrivePresenter(controller: presenter).frame(width: 0, height: 0))
            .navigationTitle("Your Data & Backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(drive.busy) }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { folder.select(url) }
            }
        }
        .interactiveDismissDisabled(drive.busy)
    }
}
#endif
