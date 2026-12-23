import AuthenticationServices
import SwiftUI

@main struct PocketShelf: App {
    @StateObject private var service = Spotify()
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                if service.credentials == nil { Login() }
                else { Library() }
            }
            .environmentObject(service)
            .tint(.mint)
            .preferredColorScheme(.dark)
        }
    }
}

struct Login: View {
    @Environment(\.webAuthenticationSession) private var browser
    @EnvironmentObject private var service: Spotify
    @State private var client = ""
    @State private var busy = false
    @State private var failed = false
    var body: some View {
        ZStack {
            LinearGradient(colors: [.mint.opacity(0.28), .black, .indigo.opacity(0.4)],
                           startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: 54)).foregroundStyle(.mint)
                    Text(verbatim: "PocketShelf").font(.largeTitle.bold())
                    Text("Spotify Library").font(.title2)
                    Link("Client ID", destination: URL(string: "https://developer.spotify.com/dashboard")!)
                    Text(verbatim: Spotify.redirect).font(.callout.monospaced()).textSelection(.enabled)
                    TextField("Client ID", text: $client).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    Button {
                        busy = true
                        Task {
                            defer { busy = false }
                            do { try await service.login(client.trimmingCharacters(in: .whitespacesAndNewlines), using: browser) }
                            catch { failed = true }
                        }
                    } label: {
                        Text(failed ? LocalizedStringKey("Retry") : LocalizedStringKey("Sign In"))
                            .bold().frame(maxWidth: .infinity).padding(6)
                    }.buttonStyle(.borderedProminent).disabled(busy || client.isEmpty)
                    if busy { ProgressView() }
                }.padding(28).frame(maxWidth: 520).padding(.top, 70)
            }
        }
    }
}

struct Library: View {
    @EnvironmentObject private var service: Spotify
    @State private var section = Shelf.playlists
    @State private var term = ""
    var body: some View {
        VStack(spacing: 12) {
            if term.isEmpty {
                Picker("Library", selection: $section) {
                    Text("Playlists").tag(Shelf.playlists)
                    Text("Songs").tag(Shelf.songs)
                }.pickerStyle(.segmented).padding(.horizontal)
            }
            let shelf = term.isEmpty ? section : Shelf.search(term)
            Rows(shelf: shelf).id(shelf)
        }
        .navigationTitle("Spotify Library")
        .searchable(text: $term, prompt: "Search")
        .toolbar {
            Menu {
                Button("Disconnect", role: .destructive) { service.disconnect() }
            } label: { Image(systemName: "person.crop.circle") }
            .accessibilityLabel("Library")
        }
    }
}

struct Rows: View {
    let shelf: Shelf
    @EnvironmentObject private var service: Spotify
    @Environment(\.openURL) private var openURL
    @State private var page: Page?
    @State private var offset = 0
    @State private var failed = false
    @State private var retry = 0
    @State private var playing: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if failed {
                    Button("Retry") { retry += 1 }.buttonStyle(.bordered)
                } else if let page {
                    if page.entries.isEmpty { ContentUnavailableView("No results", systemImage: "music.note") }
                    let sorted = page.entries.enumerated().sorted {
                        service.pins.contains($0.element.uri) && !service.pins.contains($1.element.uri)
                    }
                    ForEach(sorted, id: \.offset) { pair in
                        row(pair.element)
                    }
                } else { ProgressView() }
                HStack {
                    if offset > 0 { Button("Previous") { offset -= 10 } }
                    Spacer()
                    if page?.next != nil { Button("Next") { offset += 10 } }
                }.buttonStyle(.bordered)
            }.padding().frame(maxWidth: 720)
        }
        .task(id: [offset, retry]) {
            failed = false
            page = nil
            do {
                if case .search = shelf { try await Task.sleep(for: .milliseconds(400)) }
                let result = try await service.page(shelf, offset: offset)
                try Task.checkCancellation()
                page = result
            } catch { if !Task.isCancelled { failed = true } }
        }
    }

    func row(_ entry: Entry) -> some View {
        let pinned = service.pins.contains(entry.uri)
        return HStack(spacing: 14) {
            Button { service.toggle(entry.uri) } label: {
                Image(systemName: pinned ? "pin.fill" : "pin").frame(width: 44, height: 44)
                    .background(.mint.opacity(pinned ? 0.24 : 0.08), in: Circle())
            }.accessibilityLabel(pinned ? Text("Unpin") : Text("Pin"))
            VStack(alignment: .leading, spacing: 6) {
                if entry.type == "playlist" {
                    NavigationLink {
                        Rows(shelf: .playlist(entry.id)).navigationTitle(Text(verbatim: entry.name))
                    } label: { Text(verbatim: entry.name).bold() }
                } else {
                    Text(verbatim: entry.name).font(.headline)
                    Text(verbatim: entry.artists?.map(\.name).joined(separator: ", ") ?? "").foregroundStyle(.secondary)
                }
                Link(destination: entry.link) {
                    Label { Text(verbatim: "Spotify") } icon: { Image(systemName: "arrow.up.right") }
                }.font(.footnote)
            }
            Spacer()
            if entry.type == "track" {
                Button {
                    playing = entry.id
                    Task {
                        defer { playing = nil }
                        do { try await service.play(entry) }
                        catch { if service.credentials != nil { openURL(entry.link) } }
                    }
                } label: {
                    Image(systemName: "play.fill").frame(width: 44, height: 44)
                }.disabled(playing != nil).accessibilityLabel("Play")
            }
        }
        .padding(14)
        .background(LinearGradient(colors: [.indigo.opacity(0.24), .mint.opacity(0.07)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 24))
    }
}
