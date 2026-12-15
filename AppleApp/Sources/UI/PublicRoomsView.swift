#if os(iOS)
import SwiftUI
import WebKit

struct PublicRoomsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rooms: [PublicRoom] = []
    @State private var query = ""
    @State private var request = UUID()
    @State private var loading = true
    @State private var offline = false
    @State private var selection: PublicRoom?

    private func refresh() {
        request = UUID()
        loading = true
    }

    @ViewBuilder private var status: some View {
        if loading {
            ProgressView("Finding public parties…")
        } else if offline || rooms.isEmpty {
            ContentUnavailableView {
                Label(offline ? "Directory unavailable" : "No public parties yet",
                      systemImage: offline ? "wifi.exclamationmark" : "music.note.list")
            } description: {
                Text(offline ? "Check your connection and try again." : "When someone starts a public party, refresh to see it here.")
            } actions: {
                Button(action: refresh) {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.headline).padding(.horizontal, 12)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            }
        } else {
            ContentUnavailableView {
                Label("No matching parties", systemImage: "magnifyingglass")
            } description: {
                Text("Try another party name.")
            } actions: {
                Button("Clear search") { query = "" }.buttonStyle(.bordered)
            }
        }
    }

    var body: some View {
        let matches = rooms.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        NavigationStack {
            List {
                if !loading && !offline {
                    ForEach(matches) { row in
                        Button { selection = row } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "waveform").font(.headline)
                                    .foregroundStyle(.white).frame(width: 42, height: 42)
                                    .background(Color.accentColor.gradient, in: Circle())
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(row.name).font(.headline).lineLimit(2).foregroundStyle(.primary)
                                    Label("\(row.count) / \(row.limit)", systemImage: "person.2.fill")
                                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                Spacer()
                                PartyBadge(text: row.count == row.limit ? "Full" : "Join")
                            }.padding(.vertical, 4)
                        }
                        .disabled(row.count >= row.limit)
                    }
                }
            }
            .overlay {
                if loading || offline || matches.isEmpty { status }
            }
            .navigationTitle("Public parties")
            .searchable(text: $query, prompt: "Find a party by name")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
                        .disabled(loading)
                }
            }
            .background {
                if loading {
                    let current = request
                    DirectoryReader { result in
                        guard current == request, loading else { return }
                        rooms = result ?? []
                        offline = result == nil
                        loading = false
                    }
                    .id(current).frame(width: 1, height: 1).opacity(0).accessibilityHidden(true)
                    .task {
                        do { try await Task.sleep(for: .seconds(18)) } catch { return }
                        if current == request && loading { offline = true; loading = false }
                    }
                }
            }
            .alert(item: $selection) { row in
                Alert(title: Text("Join \(row.name)?"),
                      message: Text("Your player will pause. You’ll hear live audio from a public party. The host may see your IP address."),
                      primaryButton: .default(Text("Join party")) {
                          let room = DirectListening.shared
                          guard !room.active else { return }
                          room.input = row.link
                          room.start(host: false, name: row.name)
                          dismiss()
                      }, secondaryButton: .cancel())
            }
        }
    }
}

private struct DirectoryReader: UIViewRepresentable {
    let finish: ([PublicRoom]?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.inactiveSchedulingPolicy = .none
        config.userContentController.add(context.coordinator, name: "direct")
        let view = WKWebView(frame: .zero, configuration: config)
        if let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "DirectListening") {
            view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.finish = nil
        view.configuration.userContentController.removeScriptMessageHandler(forName: "direct")
        view.evaluateJavaScript("stopBrowse?.()")
    }

    @MainActor final class Coordinator: NSObject, WKScriptMessageHandler {
        var finish: (([PublicRoom]?) -> Void)?
        init(_ finish: @escaping ([PublicRoom]?) -> Void) { self.finish = finish }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
            switch body["event"] as? String {
            case "loaded": message.webView?.evaluateJavaScript("browseRooms()")
            case "directory":
                guard let status = body["result"] as? String, ["ok", "empty"].contains(status),
                      let rows = body["rows"] as? [Any],
                      let data = try? JSONSerialization.data(withJSONObject: rows),
                      let parties = try? JSONDecoder().decode([PublicRoom].self, from: data)
                else { finish?(nil); return }
                finish?(parties.filter(\.valid).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
            default: break
            }
        }
    }
}
#endif
