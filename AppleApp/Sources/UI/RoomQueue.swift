#if os(iOS)
import SwiftUI

private extension DirectSong.Kind {
    var symbol: String {
        switch self {
        case .youtube: "play.rectangle.fill"
        case .addon: "puzzlepiece.extension.fill"
        case .library: "music.note.house.fill"
        }
    }
    var label: String {
        switch self {
        case .youtube: "YouTube"
        case .addon: "Add-on"
        case .library: "Library"
        }
    }
}

struct RoomQueue: View {
    let room: DirectListening

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Room queue").font(.title2.bold())
                Spacer()
                if !room.canControl { Image(systemName: "lock.fill").accessibilityLabel("Locked") }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if room.songs.isEmpty {
                        Text("Waiting for music…").foregroundStyle(.secondary)
                    }
                    ForEach(Array(room.songs.enumerated()), id: \.offset) { index, song in
                        if index < 2 {
                            Text(index == 0 ? "Now playing" : "Up next")
                                .font(.headline).foregroundStyle(.white.opacity(0.7))
                        }
                        HStack(spacing: 4) {
                            Button { room.jump(to: index, song: song) } label: {
                                HStack(spacing: 12) {
                                    if song.kind == .youtube {
                                        ArtworkView(entry: song.displayEntry, side: 44)
                                            .frame(width: 44, height: 44)
                                            .clipShape(.rect(cornerRadius: 8))
                                    } else {
                                        Image(systemName: song.kind.symbol)
                                            .accessibilityLabel(song.kind.label)
                                            .frame(width: 44, height: 44)
                                            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(song.title).font(.body.weight(.medium)).lineLimit(1)
                                        Text(song.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    if index == 0 {
                                        Image(systemName: room.playing ? "waveform" : "pause.fill").foregroundStyle(.mint)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(index == 0 || !room.canControl || !room.supportsSelection)
                            if let window = room.window, room.canControl, index > 0 {
                                QueueEditMenu(
                                    title: song.title, index: index,
                                    up: window.allows(from: index, to: index - 1),
                                    down: window.allows(from: index, to: index + 1)
                                ) { room.editQueue(window, from: index, to: $0) }
                            }
                        }
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
    }
}

struct AddRoomMusic: View {
    let room: DirectListening
    @State private var adding = false

    var body: some View {
        Button { adding = true } label: {
            Image(systemName: "plus.circle.fill")
                .font(.title2).frame(width: 44, height: 44)
                .foregroundStyle(.mint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add music to room")
        .disabled(!room.canControl)
        .sheet(isPresented: $adding) { RoomPicker(room: room) }
    }
}

struct RoomPicker: View {
    let room: DirectListening
    @Environment(\.dismiss) private var dismiss
    @State private var source = 0
    @State private var query = ""
    @State private var results: [QueueEntry] = []
    @State private var busy = false
    @State private var error = false

    var body: some View {
        NavigationStack {
            List {
                Picker("Source", selection: $source) {
                    Text("YouTube").tag(0)
                    Text("Add-ons").tag(1)
                    Text("Local").tag(2)
                }.pickerStyle(.segmented)
                if source == 2 && !room.broadcasting {
                    ContentUnavailableView("Share your player first", systemImage:"airplayaudio",
                        description: Text("Switch to your player in the room to share music stored on this device."))
                } else {
                    if source == 1 && !room.broadcasting {
                        Text("Add-on requests need a matching song on the device sharing audio.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if busy { ProgressView() }
                    else if error { Text("Search failed. Check your connection and enabled sources.") }
                    else if results.isEmpty {
                        Text(query.isEmpty && source != 2 ? "Search for a song or artist." : "No songs found.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(results.prefix(60)) { entry in
                        Button {
                            room.enqueue(entry, next: true)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(entry.title).lineLimit(1).foregroundStyle(.primary)
                                    Text(entry.artist).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "plus.circle.fill").font(.title2)
                            }
                        }.disabled(!room.canControl || !room.ready)
                    }
                }
            }
            .navigationTitle("Play next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .searchable(text: $query, prompt: "Songs or artists")
            .task(id: "\(source)-\(room.broadcasting)-\(query)") { await search() }
        }
    }

    @MainActor private func search() async {
        results = []
        error = false
        busy = false
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if source == 2 {
            guard room.broadcasting else { return }
            results = LocalLibrary.shared.tracks.lazy.filter {
                term.isEmpty || $0.title.localizedCaseInsensitiveContains(term) || $0.artist.localizedCaseInsensitiveContains(term)
            }.prefix(60).map { QueueEntry.from($0) }
            return
        }
        guard !term.isEmpty else { return }
        busy = true
        do {
            try await Task.sleep(for: .milliseconds(350))
            let hits: [SearchHitDTO]
            if source == 1 { hits = try await SourceSearch.shared.addons(term) }
            else { hits = try await InnertubeSearch.shared.search(term, scope: "songs") }
            guard !Task.isCancelled else { return }
            var ids = Set<String>()
            results = hits.filter { $0.isTrack && ids.insert($0.id).inserted }.map { $0.asEntry() }
        } catch {
            guard !Task.isCancelled else { return }
            self.error = true
        }
        busy = false
    }
}
#endif
