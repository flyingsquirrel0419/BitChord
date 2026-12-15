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

struct RoomSongLine: View {
    let song: DirectSong
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: song.kind.symbol)
                .foregroundStyle(.indigo)
                .frame(width: 38, height: 38)
                .background(.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel(song.kind.label)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title).font(.body.weight(.medium)).lineLimit(1)
                Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

struct RoomDeck: View {
    let room: DirectListening
    @State private var drag: Double?
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Label(room.broadcasting ? "Your player" : "Live audio", systemImage: "waveform")
                    .font(.caption.bold()).foregroundStyle(.mint)
                Spacer()
                if let track = room.songs.first {
                    Label(track.kind.label, systemImage: track.kind.symbol)
                        .font(.caption.weight(.medium))
                }
            }
            VStack(spacing: 4) {
                Text(room.songs.first?.title ?? "Choose a song")
                    .font(.title2.bold()).lineLimit(2).multilineTextAlignment(.center)
                Text(room.songs.first?.artist ?? "Start playing in BitChord")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
            if room.duration > 0 {
                VStack(spacing: 0) {
                    Slider(value: Binding(get: { min(room.duration, drag ?? room.position) }, set: { drag = $0 }),
                           in: 0...max(1, room.duration), onEditingChanged: { editing in
                        if !editing, let seconds = drag {
                            room.command(.seek, seconds: seconds)
                            drag = nil
                        }
                    })
                    .disabled(!room.canControl)
                    .accessibilityLabel("Room position")
                    .tint(.mint)
                    HStack {
                        Text(QueueEntry.formatDuration(drag ?? room.position))
                        Spacer()
                        Text(QueueEntry.formatDuration(room.duration))
                    }.font(.caption.monospacedDigit())
                }
            }
            HStack(spacing: 22) {
                Button { room.command(.previous) } label: {
                    Image(systemName: "backward.fill").frame(width: 44, height: 44)
                }.accessibilityLabel("Previous")
                Button { room.command(room.playing ? .pause : .play) } label: {
                    Image(systemName: room.playing ? "pause.fill" : "play.fill")
                        .foregroundStyle(.black).frame(width: 56, height: 56)
                        .background(.white, in: Circle())
                }.accessibilityLabel(room.playing ? "Pause" : "Play")
                Button { room.command(.next) } label: {
                    Image(systemName: "forward.fill").frame(width: 44, height: 44)
                }.accessibilityLabel("Next")
            }
            .buttonStyle(.plain).font(.title2)
            .disabled(!room.canControl)
            if !room.canControl { Label("Host controls playback", systemImage: "lock.fill").font(.caption) }
        }
        .padding(20).foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red:0.16, green:0.12, blue:0.38),
                                              Color(red:0.04, green:0.22, blue:0.26)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .onChange(of: room.songs.first) { drag = nil }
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
