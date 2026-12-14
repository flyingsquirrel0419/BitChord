import Foundation

/// Coalesce preference bursts and adjacent model installation notifications.
/// Audio commands and the safety transition still run immediately.
@MainActor
final class AutomixReload {
    private var pending: Task<Void, Never>?

    func schedule(immediate: Bool, _ work: @escaping @MainActor () async -> Void) {
        pending?.cancel()
        pending = Task {
            if !immediate { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            await work()
        }
    }
}
