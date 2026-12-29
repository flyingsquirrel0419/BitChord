import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum PlaybackDebugLog {
    static let shared = Sink()
    struct Sink { func record(_ message: String) {} }
}

actor NetworkTiming {
    static let transport = NetworkTiming()
    private(set) var calls = 0
    private func count() { calls += 1 }

    static func data(_ request: URLRequest) async throws -> (Data, URLResponse) {
        await transport.count()
        if request.url!.absoluteString.contains("slowRequest") {
            try await Task.sleep(nanoseconds: 5_000_000_000)
        }
        let payload = #"[{"category":"music_offtopic","actionType":"skip","segment":[1.0,2.0]}]"#
        return (Data(payload.utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
                                                  httpVersion: nil, headerFields: nil)!)
    }
}

@main
struct SponsorCheck {
    static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let key = UUID().uuidString
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let store = SponsorBlockStore(directory: folder) { UserDefaults.standard.bool(forKey: key) }
        let id = "testVideo01"
        let disabled = await store.segments(videoId: id)
        let before = await NetworkTiming.transport.calls
        precondition(disabled.isEmpty && before == 0)
        UserDefaults.standard.set(true, forKey: key)
        let result = await store.segments(videoId: id)
        let cached = await store.segments(videoId: id)
        let after = await NetworkTiming.transport.calls
        precondition(result.count == 1 && result == cached && after == 1)
        let pending = Task { await store.segments(videoId: "slowRequest") }
        while await NetworkTiming.transport.calls < 2 { await Task.yield() }
        UserDefaults.standard.set(false, forKey: key)
        await store.cancelIfDisabled()
        let cancelled = await pending.value
        let revoked = await store.segments(videoId: id)
        precondition(cancelled.isEmpty && revoked.isEmpty)
        print("SponsorBlock default off, opt-in, cache and revocation passed")
    }
}
