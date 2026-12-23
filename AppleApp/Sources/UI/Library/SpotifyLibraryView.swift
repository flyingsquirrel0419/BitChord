import SwiftUI

struct SpotifyLibraryLink: View {
    var body: some View {
        PushLink {
            SpotifyLibraryView()
        } label: {
            HStack {
                Label("Spotify Library", systemImage: "music.note.list")
                    .font(.headline)
                Spacer()
                Image(systemName: "chevron.forward").foregroundStyle(.secondary)
            }
            .padding()
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

private struct SpotifyLibraryView: View {
    @State private var playlists: [SpotifyPlaylistsPayload.Item]?
    @State private var loading = true
    @State private var retry = 0
    @State private var search = ""

    private var filtered: [SpotifyPlaylistsPayload.Item] {
        (playlists ?? []).filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List {
            if loading {
                ProgressView()
            } else if playlists == nil {
                Text("Check Spotify Canvas in Settings to load your playlists.")
                Button("Retry") { retry += 1 }
            } else if filtered.isEmpty {
                Text("No playlists found")
            } else {
                ForEach(filtered) { item in
                    PushLink {
                        SpotifyTracksView(item: item)
                    } label: {
                        Label(item.name, systemImage: "music.note.list")
                    }
                }
            }
        }
        .navigationTitle("Spotify Library")
        .searchable(text: $search)
        .task(id: retry) {
            loading = playlists == nil
            let start = PlaybackDebugLog.beginTiming()
            let result = SpotifyReader.hasCookie ? await SpotifyReader.fetchPlaylists() : nil
            guard !Task.isCancelled else { return }
            playlists = result
            loading = false
            PlaybackDebugLog.finish(start, "Spotify library attempt=\(retry) loaded=\(result != nil)")
        }
    }
}

private struct SpotifyTracksView: View {
    let item: SpotifyPlaylistsPayload.Item
    @Environment(PlaybackController.self) private var controller
    @State private var tracks: [SpotifyPlaylistPayload.Track] = []
    @State private var playback = SpotifyPlayback()
    @State private var loading = true
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        let rows = tracks
        List {
            if loading && rows.isEmpty {
                ProgressView()
            } else if failed {
                Text("Couldn’t load tracks")
                Button("Retry") { retry += 1 }
            } else if tracks.isEmpty {
                Text("No tracks")
            } else {
                Section {
                    HStack {
                        Button("Play", systemImage: "play.fill") { play(at: 0) }
                        Spacer()
                        Button("Shuffle", systemImage: "shuffle") { play(at: 0, shuffle: true) }
                    }
                    .buttonStyle(.bordered)
                    .disabled(playback.entries.isEmpty)
                    if loading {
                        ProgressView(value: Double(playback.completed), total: Double(tracks.count))
                    } else if playback.failures > 0 || playback.entries.isEmpty {
                        Button("Retry") { retry += 1 }
                    }
                } header: {
                    Text("Play current YouTube Music matches (\(playback.entries.count))")
                }
                ForEach(rows.indices, id: \.self) { index in
                    let track = rows[index]
                    let position = playback.positions[index]
                    Button {
                        if let position { play(at: position) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(track.title).font(.body)
                                Text(track.artists).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if position != nil {
                                Image(systemName: "play.fill").accessibilityLabel("Play")
                            } else if index < playback.completed {
                                Text("Unavailable").font(.caption)
                            } else {
                                Image(systemName: "circle.dotted").accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(position == nil)
                }
            }
        }
        .navigationTitle(item.name)
        .task(id: retry) { await load() }
    }

    private func play(at index: Int, shuffle: Bool = false) {
        controller.play(playback.entries, at: index, context: item.name, contextID: "spotify:\(item.id)",
                        shuffleRequested: shuffle, shuffleStart: shuffle)
    }

    private func load() async {
        tracks = []
        playback = SpotifyPlayback()
        loading = true
        failed = false
        let start = PlaybackDebugLog.beginTiming()
        let (playlist, _) = await SpotifyReader.fetchPlaylist(item.id)
        guard !Task.isCancelled else { return }
        guard let playlist else {
            failed = true
            loading = false
            PlaybackDebugLog.finish(start, "Spotify playlist attempt=\(retry) failed")
            return
        }
        tracks = playlist.tracks
        // Keep a playable prefix in playlist order. Navigation away stops new searches.
        for offset in stride(from: 0, to: tracks.count, by: 3) {
            guard !Task.isCancelled else { return }
            let batch = playlist.tracks[offset..<min(offset + 3, tracks.count)]
            let results = await withTaskGroup(of: (Int, SpotifyMatchResult).self) { group in
                for index in batch.indices {
                    let track = batch[index]
                    group.addTask {
                        (index, await SpotifyReader.fetchMatch(track.title, track.artists, track.durationMs))
                    }
                }
                var matches: [(Int, SpotifyMatchResult)] = []
                for await match in group { matches.append(match) }
                return matches.sorted { $0.0 < $1.0 }
            }
            guard !Task.isCancelled else { return }
            for (index, result) in results {
                playback.append(result, for: batch[index])
            }
        }
        loading = false
        PlaybackDebugLog.finish(start, "Spotify playlist attempt=\(retry) matched=\(playback.entries.count) failed=\(playback.failures)")
    }
}
