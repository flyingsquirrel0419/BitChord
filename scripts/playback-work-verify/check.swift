import Foundation

enum OfflineArtworkStore {
    static let calls = Counter()
    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func increment() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }
    static func pixels(_ data: Data) -> Int? {
        calls.increment()
        return data.first.map(Int.init)
    }
}

enum DownloadStore {
    static let reads = OfflineArtworkStore.Counter()
    static func hashFile(_ path: String) -> String? {
        reads.increment()
        return try? String(contentsOfFile: path, encoding: .utf8)
    }
}

@main
struct Check {
    static func checkDigests() throws {
        let fm = FileManager.default
        let file = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: file) }
        var digests = AudioFileDigests()
        var reads = 0
        func read(_ path: String) -> String? {
            reads += 1
            return try? String(contentsOfFile: path, encoding: .utf8)
        }
        try Data("aaa".utf8).write(to: file)
        for _ in 0..<10 { precondition(digests.digest(file.path, read: read) == "aaa") }
        precondition(reads == 1)
        let date = try fm.attributesOfItem(atPath: file.path)[.modificationDate]!
        try Data("bbb".utf8).write(to: file, options: .atomic)
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        precondition(digests.digest(file.path, read: read) == "bbb")
        Thread.sleep(forTimeInterval: 0.02)
        try Data("ccc".utf8).write(to: file)
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        precondition(digests.digest(file.path, read: read) == "ccc")
        digests.forget(file.path)
        let unstable = digests.digest(file.path) { path in
            let result = read(path)
            try! Data("dddd".utf8).write(to: file)
            return result
        }
        precondition(unstable == nil && digests.digest(file.path, read: read) == "dddd")
        try fm.removeItem(at: file)
        precondition(digests.digest(file.path, read: read) == nil)
        print("Digest hits, same-size replacement, rewrite, mutation during read and deletion passed")
    }

    @MainActor static func main() async throws {
        try checkDigests()
        let cache = StreamFileCache()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("first".utf8).write(to: file)
        let partial = await cache.regionDigest(file.path, complete: false)
        precondition(partial == nil && DownloadStore.reads.value == 0)
        let verified = await cache.verify(file.path)
        for _ in 0..<10 {
            let edge = await cache.regionDigest(file.path, complete: true)
            precondition(edge == verified && edge == "first")
        }
        precondition(DownloadStore.reads.value == 1)
        try Data("other".utf8).write(to: file, options: .atomic)
        let changed = await cache.regionDigest(file.path, complete: true)
        precondition(changed == "other" && DownloadStore.reads.value == 2)
        print("Ten region requests reuse one verification, replacement triggers a new read")
        for data in [Data([42]), Data()] {
            let cover = CoverDimensions(data: data)
            for _ in 0..<8 {
                let size = await cover.pixels()
                precondition(size == data.first.map(Int.init))
            }
        }
        precondition(OfflineArtworkStore.calls.value == 2)
        let reload = AutomixReload()
        var calls: [Int] = []
        for i in 0..<5 { reload.schedule(immediate: false) { calls.append(i) } }
        try await Task.sleep(for: .milliseconds(500))
        precondition(calls == [4])
        reload.schedule(immediate: false) { calls.append(5) }
        reload.schedule(immediate: true) { calls.append(6) }
        try await Task.sleep(for: .milliseconds(450))
        precondition(calls == [4, 6])
        print("One dimension lookup per revision and one reload per burst passed")
    }
}
