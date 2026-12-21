/// Scratch space for sequential language passes over a single recording.
/// Never shared between requests or written to disk. At 16 kHz mono the
/// budget covers about 262 seconds. Longer songs decode the rest as usual.
@MainActor
final class LyricAudioPasses {
    struct Region: Sendable {
        let samples: [Float]
        let sampleRate: Double
        let startSeconds: Double
    }
    typealias Decode = @Sendable (Double, Double) -> Region?
    private struct Window: Hashable {
        let start: Double
        let length: Double
    }
    private let decode: Decode
    private var slices: [Window: Region] = [:]
    private(set) var retainedBytes = 0
    private(set) var reused = 0
    // Four MiB of mono Float32 per full read. Keep the same cache budget.
    static let continuousSeconds = 64.0
    private static let budget = 16 * 1024 * 1024

    init(decode: @escaping Decode) { self.decode = decode }

    func read(start: Double, length: Double, lastPass: Bool) async -> Region? {
        guard !Task.isCancelled else { return nil }
        let key = Window(start: start, length: length)
        if let hit = slices[key] {
            // Yield between conversions even when the decoder is bypassed.
            await Task.yield()
            guard !Task.isCancelled else { return nil }
            reused += 1
            if lastPass {
                slices[key] = nil
                retainedBytes -= hit.samples.capacity * MemoryLayout<Float>.stride
            }
            return hit
        }
        let region: Region? = await AnalysisTurns.take { [decode] in
            // A track or provider change can cancel us while waiting for Automix.
            guard !Task.isCancelled else { return nil }
            return await Task.detached(priority: .utility) { decode(start, length) }.value
        }
        guard !Task.isCancelled, let region else { return nil }
        // Progressive downloads can return a short read. Try it afresh next pass.
        let bytes = region.samples.capacity * MemoryLayout<Float>.stride
        if !lastPass, region.sampleRate > 0, !region.samples.isEmpty,
           Double(region.samples.count) >= (length * region.sampleRate).rounded(.down),
           bytes <= Self.budget - retainedBytes {
            slices[key] = region
            retainedBytes += bytes
        }
        return region
    }
}
