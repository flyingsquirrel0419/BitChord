import Foundation

enum ArtistFacts { static let genresEnabled = true }

@main
struct BackupCheck {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("history")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        ListeningStore.folderOverride = folder
        ListeningStore.persistenceDisabled = true
        let store = ListeningStore()
        for i in 1...12 {
            let key = String(format: "2001-%02d", i)
            let tracks = (0..<500).map {
                ListeningStore.Track(id: "\(i)-\($0)", title: "Track", artist: "Artist", ms: 120000, plays: 1)
            }
            let month = ListeningStore.StoredBucket(month: key, tracks: tracks)
            try JSONEncoder().encode(month).write(to: folder.appendingPathComponent(key + ".json"))
        }
        let source = folder.appendingPathComponent("2001-01.json")
        let start = Date()
        let reference = store.exportJSON()!
        let original = Date().timeIntervalSince(start)
        let pulse = Task { @MainActor in
            var previous = Date()
            var peak = 0.0
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000)
                let now = Date()
                peak = max(peak, now.timeIntervalSince(previous))
                previous = now
                ticks += 1
            }
            return (ticks, peak)
        }
        let data = try await store.backupData()
        pulse.cancel()
        let sample = await pulse.value
        precondition(sample.0 > 1)
        print("6000 tracks, synchronous export ms", Int(original * 1000), "async heartbeats", sample.0, "longest gap ms", Int(sample.1 * 1000))
        let a = try JSONSerialization.jsonObject(with: reference) as! NSDictionary
        let b = try JSONSerialization.jsonObject(with: data) as! NSDictionary
        precondition(a == b)
        try Data("broken".utf8).write(to: source)
        do { _ = try await store.backupData(); fatalError("Silent incomplete export") } catch {}
        do {
            try await store.restoreBackup(data) { false }
            fatalError("Failed sources accepted")
        } catch ListeningStore.RestoreFailure.sources {}
        let preserved = try Data(contentsOf: source)
        precondition(preserved == Data("broken".utf8))
        try await store.restoreBackup(data)
        let again = try await store.backupData()
        let c = try JSONSerialization.jsonObject(with: again) as! NSDictionary
        precondition(a == c)
        print("PASS async backup equivalence, read failure, rollback and retry")
    }
}
