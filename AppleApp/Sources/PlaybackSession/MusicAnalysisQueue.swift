import Foundation
#if os(iOS)
import os
#endif

/// One accelerator analysis at a time, shared by overlapping requests for the
/// same file. Obsolete consumers release their interest instead of multiplying
/// expensive sessions. The last cancelled consumer cancels the work as well.
actor MusicAnalysisQueue {
    static let shared = MusicAnalysisQueue()
    private struct Flight {
        let id: UUID
        let task: Task<Bool, Never>
        var waiters: Set<UUID>
    }
    private var flights: [String: Flight] = [:]
    private var tail: Task<Void, Never>?
    var pendingCount: Int { flights.values.reduce(0) { $0 + $1.waiters.count } }

    func perform(key: String, operation: @escaping @Sendable () async -> Bool) async -> Bool {
        guard !Task.isCancelled else { return false }
        let waiter = UUID()
        let flight: Flight
        if var existing = flights[key] {
            existing.waiters.insert(waiter); flights[key] = existing
            flight = existing
        } else {
            // Two tracks per pair, with room for one replacement pair. Let
            // excess speculative work use cached/fallback analysis.
            guard flights.count < 4 else { return false }
            let previous = tail
            let task = Task(priority: .utility) {
                await previous?.value
                guard !Task.isCancelled else { return false }
                return await operation()
            }
            flight = Flight(id: UUID(), task: task, waiters: [waiter])
            flights[key] = flight
            tail = Task { _ = await task.value }
        }
        return await withTaskCancellationHandler {
            let result = await flight.task.value
            release(key: key, id: flight.id, waiter: waiter, cancelled: false)
            return result && !Task.isCancelled
        } onCancel: {
            Task { await self.release(key: key, id: flight.id, waiter: waiter, cancelled: true) }
        }
    }

    private func release(key: String, id: UUID, waiter: UUID, cancelled: Bool) {
        guard var flight = flights[key], flight.id == id else { return }
        flight.waiters.remove(waiter)
        if flight.waiters.isEmpty {
            if cancelled { flight.task.cancel() }
            flights[key] = nil
        } else { flights[key] = flight }
    }

    func cancelAll() {
        flights.values.forEach { $0.task.cancel() }
        flights.removeAll()
        // Keep the tail barrier until the cancelled active session has
        // actually stopped; a new foreground request must not overlap it.
    }
}

/// Turns for the app's heavy, CPU-bound analyses: the transition planner,
/// Music Understanding, and version alignment (the video map and recording
/// identity checks).
///
/// Each is fine on its own. A track change used to start them together, and
/// side by side they put the process past a whole core for seconds at a time,
/// the burst a listener sees in Activity Monitor. None of them is waited on by
/// sound: a transition already has its safety overlap queued, and a video map
/// is built ahead of the toggle. Taking turns makes them a little later and
/// keeps the machine quiet. First come, first served; a job is never nested in
/// another, so a turn cannot wait on itself.
actor AnalysisTurns {
    static let shared = AnalysisTurns()
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    private func acquire() async {
        guard busy else { busy = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    private func release() {
        if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
    }

    // Keep TranslationSession and its requests on the main actor. Yield the
    // turn between batches, including while waiting for a cooler device.
    @MainActor
    static func translation<T>(_ operation: @MainActor () async throws -> T) async throws -> T {
        while true {
            try Task.checkCancellation()
            if AnalysisPressure.current == .critical {
                try await Task.sleep(for: .seconds(5))
                continue
            }
            await shared.acquire()
            if AnalysisPressure.current == .critical {
                await shared.release()
                continue
            }
            do {
                try Task.checkCancellation()
                let result = try await operation()
                await shared.release()
                return result
            } catch {
                await shared.release()
                throw error
            }
        }
    }

    /// Runs `job` once no other heavy analysis is running.
    static func take<T: Sendable>(_ job: @Sendable () async throws -> T) async rethrows -> T {
        await shared.acquire()
        do {
            let value = try await job()
            await shared.release()
            return value
        } catch {
            await shared.release()
            throw error
        }
    }
}


enum AnalysisPressure: Int {
    case nominal, fair, serious, critical

    static var current: Self {
        #if canImport(Darwin)
        Self(rawValue: ProcessInfo.processInfo.thermalState.rawValue) ?? .critical
        #else
        .nominal
        #endif
    }

    // Leave room for a CPU beat pass (observed bursts around 800 MiB)
    // and for the active player. This is an admission check, not a hard cap.
    func permitsAnalysis(availableBytes: UInt64) -> Bool {
        (self == .nominal || self == .fair) && availableBytes >= 1_024 * 1_024 * 1_024
    }

    var allowsPlanning: Bool {
        #if os(iOS)
        permitsAnalysis(availableBytes: UInt64(os_proc_available_memory()))
        #else
        permitsAnalysis(availableBytes: .max)
        #endif
    }
}
