#if os(iOS)
import SwiftUI

struct UsageChoiceView: View {
    var prompt = false
    @Environment(\.dismiss) private var dismiss
    private let sharing = UsageSharing.shared

    var body: some View {
        Form {
            Section {
                Label("Share usage statistics", systemImage: "chart.bar.xaxis")
                    .font(.title2.bold()).foregroundStyle(.primary)
                Text("Help improve BitChord with one daily report. No songs, accounts or logs.")
                Text("App version and channel, iOS, device type, first participation and weekly returns.")
                Text("AutoMix, Live Lyrics, add-ons, quality settings and yesterday’s playback time range.")
                Text("Random IDs expire after 2, 8 and 32 days. We keep totals, not IP addresses. Turn sharing off in Settings.")
            }
            if prompt {
                Section {
                    Button("Share usage statistics") { sharing.setEnabled(true); dismiss() }
                    Button("Don’t share", role: .cancel) { sharing.setEnabled(false); dismiss() }
                }
            } else {
                Toggle("Share usage statistics", isOn: Binding(
                    get: { sharing.choice?.enabled == true },
                    set: { sharing.setEnabled($0) }
                ))
            }
        }
        .formStyle(.grouped)
        .interactiveDismissDisabled(prompt)
    }
}

struct UsagePrompt: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @State private var presented = false
    func body(content: Content) -> some View {
        content
            .task(id: phase) {
                guard phase == .active else { return }
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                if UsageSharing.shared.choice == nil { presented = true }
                else { UsageSharing.shared.active() }
            }
            .sheet(isPresented: $presented) { UsageChoiceView(prompt: true) }
    }
}
#endif
