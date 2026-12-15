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

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    HStack { ProgressView(); Text("Finding public parties…") }
                } else if offline || rooms.isEmpty {
                    ContentUnavailableView(offline ? "Directory unavailable" : "No public parties found",
                        systemImage: offline ? "wifi.exclamationmark" : "music.note.list",
                        description: Text("Refresh to check again or join with an invite."))
                } else {
                    ForEach(rooms.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { row in
                        Button { selection = row } label: {
                            HStack {
                                Image(systemName: "waveform.circle.fill").font(.title).foregroundStyle(.teal)
                                Text(row.name).font(.headline).lineLimit(2)
                                Spacer()
                                Text(row.count == row.limit ? "Full" : "\(row.count) / \(row.limit)")
                                    .monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        .disabled(row.count >= row.limit)
                    }
                }
            }
            .navigationTitle("Public parties")
            .searchable(text: $query, prompt: "Find a party by name")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        request = UUID()
                        loading = true
                    }.disabled(loading)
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
