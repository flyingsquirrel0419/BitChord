import SwiftUI

@MainActor
struct ResonanceSection: View {
    private let service = Resonance.shared
    @AppStorage("resonance_threshold_percent") private var threshold = 45
    @AppStorage("resonance_primary_artist_only") private var primaryOnly = false
    @State private var server = ""
    @State private var username = ""
    @State private var key = ""
    @State private var verification: Task<Void, Never>?
    @State private var invalid = false

    var body: some View {
        Section {
            if let account = service.account {
                Text(verbatim: account.username + " · " + account.server)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Toggle("Share now playing and listens", isOn: Binding(
                    get: { service.enabled }, set: { service.setEnabled($0) }
                ))
                Toggle("Lead artist only", isOn: $primaryOnly)
                Stepper(value: $threshold, in: 10...100, step: 5) {
                    LabeledContent("Scrobble threshold") {
                        Text(Double(threshold) / 100, format: .percent)
                    }
                }
                Button("Disconnect", role: .destructive) {
                    service.disconnect()
                    invalid = false
                }
            } else {
                Group {
                    TextField("HTTPS server", text: $server)
                        #if os(iOS)
                        .keyboardType(.URL)
                        #endif
                    TextField("Username", text: $username)
                    SecureField("API key", text: $key)
                    Button("Share now playing and listens") { verify() }
                        .disabled(server.isEmpty || username.isEmpty || key.isEmpty)
                }
                .disabled(verification != nil)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                if verification != nil { ProgressView() }
            }
            if invalid || service.failed {
                Text("Resonance error. Check the server, username and API key.")
                    .foregroundStyle(.red)
            }
        } header: {
            Text(verbatim: "Resonance")
        }
        .onDisappear {
            verification?.cancel()
            verification = nil
            key = ""
        }
    }

    private func verify() {
        guard let candidate = ResonanceAccount(server: server, username: username, key: key) else {
            invalid = true
            return
        }
        invalid = false
        verification = Task {
            let saved = await service.connect(candidate)
            guard !Task.isCancelled else { return }
            invalid = !saved
            if saved { server = ""; username = ""; key = "" }
            verification = nil
        }
    }
}
