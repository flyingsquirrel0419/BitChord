import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers

/// Export a fresh snapshot for each transfer. A URL saved in view state
/// would keep pointing at the report from before the latest playback attempt.
private struct LatestDiagnostics: Transferable {
    let snapshot: @MainActor @Sendable () -> String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { item in
            let snapshot = await item.snapshot()
            let file = try PlaybackDebugLog.shared.saveReport(snapshot: snapshot)
            return SentTransferredFile(file)
        }
    }
}

struct DiagnosticReportsView: View {
    @Environment(PlaybackController.self) private var controller
    @State private var message: String?
    var body: some View {
        Form {
            Section {
                Text("Recent technical events stay on this device. Reports exclude credentials and private paths. Audio capture is available separately in Audio Pipeline.")
                ShareLink(
                    item: LatestDiagnostics(snapshot: { [controller] in controller.diagnosticSnapshot }),
                    preview: SharePreview("BitChord Diagnostic Report")
                ) {
                    Label("Save or Share Diagnostic Report", systemImage: "square.and.arrow.up")
                }
                Text("Each export includes the latest events. Choose Save to Files to review the report before sharing it.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            Section {
                Button("Clear Diagnostic History", role: .destructive) {
                    PlaybackDebugLog.shared.clearHistory()
                    message = "Diagnostic history cleared."
                }
            }
        }.navigationTitle("Diagnostic Reports")
    }
}
