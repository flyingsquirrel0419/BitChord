import Foundation

private final class Decoder: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var calls: Int { lock.withLock { count } }
    func read(_ start: Double, _ length: Double) -> LyricAudioPasses.Region {
        lock.withLock { count += 1 }
        return .init(samples: Array(repeating: Float(start), count: Int(length * 16000)),
                     sampleRate: 16000, startSeconds: start)
    }
}

@main
struct Check {
    @MainActor static func main() async {
        let decoder = Decoder()
        let audio = LyricAudioPasses { decoder.read($0, $1) }
        for pass in 1...2 {
            for start in stride(from: 0, to: 234, by: 32) {
                let region = await audio.read(start: Double(start), length: Double(min(32, 234 - start)), lastPass: pass == 2)
                precondition(region?.samples.first == Float(start))
            }
        }
        precondition(decoder.calls == 8 && audio.reused == 8 && audio.retainedBytes == 0)
        print("234 seconds, two languages: 16 requests, 8 decodes, 8 hits")

        let batch = Decoder()
        let continuous = LyricAudioPasses { batch.read($0, $1) }
        for last in [false, true] {
            var start = 0.0
            while start < 234 {
                let length = min(LyricAudioPasses.continuousSeconds, 234 - start)
                let region = await continuous.read(start: start, length: length, lastPass: last)
                precondition(region?.startSeconds == start && region?.samples.count == Int(length * 16000))
                start += length
            }
        }
        precondition(batch.calls == 4 && continuous.reused == 4 && continuous.retainedBytes == 0)
        print("Continuous transcription: 4 decodes, 4 hits")

        let single = LyricAudioPasses { decoder.read($0, $1) }
        _ = await single.read(start: 0, length: 32, lastPass: true)
        precondition(single.retainedBytes == 0 && single.reused == 0)

        let long = LyricAudioPasses { decoder.read($0, $1) }
        for start in 0..<12 {
            _ = await long.read(start: Double(start * 32), length: 32, lastPass: false)
            precondition(long.retainedBytes <= 16 * 1024 * 1024)
        }
        _ = await long.read(start: 352, length: 32, lastPass: true)
        _ = await long.read(start: 0, length: 16, lastPass: true)
        precondition(long.reused == 0)

        let progressive = LyricAudioPasses { decoder.read($0, $1 / 2) }
        for last in [false, true] {
            _ = await progressive.read(start: 0, length: 32, lastPass: last)
        }
        precondition(progressive.reused == 0 && progressive.retainedBytes == 0)

        precondition(AnalysisPressure.nominal.permitsAnalysis(availableBytes: 1 << 30))
        precondition(!AnalysisPressure.nominal.permitsAnalysis(availableBytes: (1 << 30) - 1))
        precondition(AnalysisPressure.fair.permitsAnalysis(availableBytes: .max))
        precondition(!AnalysisPressure.serious.allowsPlanning && !AnalysisPressure.critical.allowsPlanning)
        var entered = false
        let queued = await AnalysisTurns.take { @MainActor in
            let job = Task { @MainActor in
                try await AnalysisTurns.translation { entered = true }
            }
            try? await Task.sleep(for: .milliseconds(20))
            precondition(!entered)
            job.cancel()
            return job
        }
        _ = await queued.result
        precondition(!entered)
        enum Failure: Error { case expected }
        do {
            try await AnalysisTurns.translation { throw Failure.expected }
            fatalError("expected translation failure")
        } catch {}
        try! await AnalysisTurns.translation { entered = true }
        precondition(entered)
        print("Thermal policy, exclusive translation, cancellation and error release passed")

        let before = decoder.calls
        let cancelled = await AnalysisTurns.take {
            let task = Task { await single.read(start: 0, length: 8, lastPass: true) }
            try? await Task.sleep(for: .milliseconds(30))
            task.cancel()
            return task
        }
        let result = await cancelled.value
        precondition(result == nil)
        precondition(decoder.calls == before)
        print("Single pass, memory cap, changed length, short reads and cancellation passed")
    }
}
