import Foundation

enum ArtistFacts { static let genresEnabled = true }

@main
struct TasteCheck {
    @MainActor static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        ListeningStore.folderOverride = folder
        ListeningStore.persistenceDisabled = true
        let store = ListeningStore()
        store.knownGenres = ["Artist": ["Pop"]]
        let now = Date()
        for i in (0...12).reversed() {
            let start = Calendar.current.date(byAdding: .month, value: -i, to: now)!
            store.onSample(id: String(i), title: "Track", artist: "Artist", album: nil,
                           albumId: nil, artistId: nil, art: nil, duration: 60,
                           at: start.addingTimeInterval(-1))
            store.onSample(id: String(i), title: "Track", artist: "Artist", album: nil,
                           albumId: nil, artistId: nil, art: nil, duration: 60, at: start)
        }
        var reads = 0
        ListeningStore.observeMonthRead = { _ in reads += 1 }
        precondition(store.latestTaste == nil)
        let first = await store.autoplayTaste()
        precondition(first.lastPlayed.count == 13 && first.genres.first?.name == "Pop")
        precondition(first.artists == ["Artist"] && reads == 12)
        precondition(store.latestTaste?.lastPlayed == first.lastPlayed)
        let warm = await store.autoplayTaste()
        precondition(first.lastPlayed == warm.lastPlayed && reads == 12)
        let empty = ListeningStore.StoredBucket(month: ListeningStore.monthKey())
        try store.importJSON(JSONEncoder().encode([empty]))
        precondition(store.latestTaste == nil)
        let restored = await store.autoplayTaste()
        precondition(restored.lastPlayed.isEmpty && restored.artists.isEmpty)
        print("12 closed months read once, zero warm reads, restore invalidates taste")
    }
}
