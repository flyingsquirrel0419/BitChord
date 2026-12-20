import Foundation

/// Activation can finish after an interruption/reset invalidated it. Keep the
/// event generation as well as the success flag so that late success cannot
/// make an interrupted audio session appear ready to the engine or Now Playing.
final class AudioSessionReadiness: @unchecked Sendable {
    enum ActivationError: Error { case invalidatedDuringActivation }
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var active = false

    var isActive: Bool { lock.withLock { active } }

    func invalidate() {
        lock.withLock {
            generation &+= 1
            active = false
        }
    }

    func activate<T>(_ operation: () throws -> T) throws -> T {
        let intent = lock.withLock { () -> UInt64 in
            generation &+= 1
            active = false
            return generation
        }
        // A thrown category/activation error leaves readiness false. The
        // operation runs outside the lock so notifications can invalidate it.
        let result = try operation()
        try lock.withLock {
            guard generation == intent else { throw ActivationError.invalidatedDuringActivation }
            active = true
        }
        return result
    }
}

/// The interruption-ended notification may precede release of the audio route.
/// Only retry the system activation, never a user play or an engine command.
enum InterruptionActivation {
    static func run<Value>(
        recovering: Bool,
        stillCurrent: () async -> Bool,
        wait: (Int) async throws -> Void,
        activate: () async throws -> Value
    ) async throws -> Value {
        var delays = [250, 750, 1500].makeIterator()
        while true {
            try Task.checkCancellation()
            do { return try await activate() }
            catch {
                guard recovering, !(error is AudioSessionReadiness.ActivationError),
                      (error as NSError).domain == NSOSStatusErrorDomain,
                      let delay = delays.next() else { throw error }
                try await wait(delay)
                guard await stillCurrent() else { throw CancellationError() }
            }
        }
    }
}

enum InterruptedLoadBookmark {
    static func capture(
        entryID: String?, position: Double, loadingGeneration: UInt64?, playbackGeneration: UInt64
    ) -> (entryId: String, position: Double)? {
        guard let entryID, loadingGeneration == playbackGeneration,
              position.isFinite, position >= 0 else { return nil }
        return (entryID, position)
    }
}
