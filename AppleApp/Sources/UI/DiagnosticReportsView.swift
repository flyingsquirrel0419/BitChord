import SwiftUI

struct DiagnosticReportsView: View {
    private typealias Channel = PlaybackDebugLog.Channel
    @Environment(PlaybackController.self) private var controller
    @AppStorage(PlaybackDebugLog.preference) private var enabled = false
    @State private var consent = false
    @State private var clearing: Channel?
    @State private var generalReport: URL?
    @State private var developerReport: URL?
    @State private var busy = false
    @State private var message: String?
    @State private var visible = false

    var body: some View {
        Form {
            Section {
                Button("Export General Report") { prepare(.general) }
                if let generalReport { ShareLink("Share General Report", item: generalReport) }
                Button("Clear General Logs", role: .destructive) { clearing = .general }
            } header: {
                Text("General Logs")
            } footer: {
                Text("Playback errors, interruptions and environment details stay on this device for up to five launches. Audio capture requires separate consent in Audio Pipeline.")
            }
            Section {
                Toggle("Developer Mode", isOn: Binding(get: { enabled }, set: { value in
                    if value { consent = true }
                    else { LoadingMonitor.shared.configure(false) }
                }))
                if enabled {
                    DisclosureGroup("Performance Monitoring") {
                        TimelineView(.periodic(from: .now, by: 10)) { _ in
                            Text(verbatim: LoadingMonitor.shared.metrics.summary)
                                .font(.caption.monospaced()).textSelection(.enabled)
                        }
                    }
                    Button("Export Developer Report") { prepare(.developer) }
                    if let developerReport { ShareLink("Share Developer Report", item: developerReport) }
                }
                Button("Clear Developer Logs", role: .destructive) { clearing = .developer }
            } footer: {
                Text("Developer reports include general logs, detailed playback history and a performance summary. Review the file before sharing.")
            }
            if busy { ProgressView() }
            if let message { Text(message).foregroundStyle(.red) }
        }
        .disabled(busy)
        .navigationTitle("Diagnostics")
        .onAppear { visible = true }
        .onDisappear { visible = false; discardReports() }
        .onChange(of: enabled) { _, value in if !value { discardReports() } }
        .alert("Enable Developer Mode?", isPresented: $consent) {
            Button("Enable") { LoadingMonitor.shared.configure(true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Records track identifiers, source searches, AutoMix, lyrics, service activity and device performance. Monitoring may use more battery and stays on after restarting. Reports are shared only when you choose.")
        }
        .confirmationDialog("Delete saved logs?", isPresented: Binding(
            get: { clearing != nil }, set: { if !$0 { clearing = nil } }
        ), presenting: clearing) { channel in
            Button("Clear", role: .destructive) {
                discardReports()
                message = nil
                do {
                    try PlaybackDebugLog.shared.clear(channel)
                    if channel == .developer { LoadingMonitor.shared.clear() }
                } catch { message = error.localizedDescription }
            }
        }
    }

    private func prepare(_ channel: Channel) {
        busy = true
        message = nil
        discardReports()
        let summary = channel == .developer ? LoadingMonitor.shared.metrics.summary : ""
        let snapshot = channel == .developer ? controller.diagnosticSnapshot : ""
        Task {
            defer { busy = false }
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try PlaybackDebugLog.shared.export(channel, summary: summary, snapshot: snapshot)
                }.value
                guard visible, channel == .general || enabled else {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                if channel == .general { generalReport = url }
                else { developerReport = url }
            } catch { message = error.localizedDescription }
        }
    }

    private func discardReports() {
        for url in [generalReport, developerReport].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: url)
        }
        generalReport = nil
        developerReport = nil
    }
}
