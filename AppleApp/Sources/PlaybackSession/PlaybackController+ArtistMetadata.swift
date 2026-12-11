import Foundation

extension PlaybackController {
    /// Repair a missing type-only credit using the exact video ID, never a guess
    /// based on the title alone.
    func recoverArtistCredit(for entry: QueueEntry) {
        let credit = entry.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard credit.isEmpty || ["song", "unknown artist"].contains(credit.lowercased()),
              let videoID = entry.videoId else { return }
        let generation = playGeneration
        Task { [weak self] in
            guard let hit = try? await InnertubeSearch.shared.search(entry.title, scope: "songs")
                .first(where: { $0.videoId == videoID && !$0.resolvedArtist.isEmpty }),
                  let self, self.playGeneration == generation, self.current?.id == entry.id else { return }
            let name = hit.resolvedArtist
            for index in self.queue.indices where self.queue[index].id == entry.id {
                self.queue[index].artist = name
                if let id = hit.artistId { self.queue[index].artistId = id }
            }
            guard var current = self.current, current.id == entry.id else { return }
            current.artist = name
            if let id = hit.artistId { current.artistId = id }
            self.current = current
            self.nowPlaying.update(id: current.id, title: current.title, artist: name,
                duration: self.duration, artworkData: current.artworkData, thumbnailUrl: current.thumbnailUrl,
                isPlaying: self.isPlaying, position: self.position)
            self.fetchCanvas(for: current)
        }
    }
}
