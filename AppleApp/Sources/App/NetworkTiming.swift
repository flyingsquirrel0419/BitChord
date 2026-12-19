import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Installed only during collection. Never pass a URL, request headers or body to the sink.
enum NetworkTiming {
    typealias Sink = @Sendable (String) -> Void
    private static let lock = NSLock()
    private nonisolated(unsafe) static var sink: Sink?
    static func install(_ callback: Sink?) { lock.withLock { sink = callback } }

    static func data(_ request: URLRequest, session: URLSession = .shared,
                     caller: String = #fileID) async throws -> (Data, URLResponse) {
        guard let record = lock.withLock({ sink }) else { return try await session.data(for: request) }
        let start = ProcessInfo.processInfo.systemUptime
        var outcome = "cancelled"
        defer {
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            record("HTTP \(caller) \(outcome) durationMs=\(elapsed)")
        }
        do {
            let result = try await session.data(for: request)
            outcome = "status=\((result.1 as? HTTPURLResponse)?.statusCode ?? 0)"
            return result
        } catch {
            outcome = "errorCode=\((error as NSError).code)"
            throw error
        }
    }
}
