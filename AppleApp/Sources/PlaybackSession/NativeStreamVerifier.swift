import Foundation
import BitChordShared

/// Bounded worker admission: slow providers cannot create an unbounded probe queue.
final class NativeStreamVerifier: StreamVerificationVerifier, @unchecked Sendable {
    static let shared = NativeStreamVerifier()
    private let slots = DispatchSemaphore(value: 3)
    private let admissions = DispatchSemaphore(value: 6)
    private let probe = PlayerEngine()
    private let cachedLock = NSLock()
    private var cached: [String: (bytes: Int64, modified: Date, result: VerifiedAudioSourceRec)] = [:]

    static func verifyCachedFile(_ path: String) -> VerifiedAudioSourceRec? {
        let fm = FileManager.default
        guard let attributes = try? fm.attributesOfItem(atPath: path),
              let bytes = attributes[.size] as? NSNumber,
              let modified = attributes[.modificationDate] as? Date else { return nil }
        if let hit = shared.cachedLock.withLock({ shared.cached[path] }),
           hit.bytes == bytes.int64Value, hit.modified == modified { return hit.result }
        guard let result = try? shared.probe.verifyAudioSource(source: path, headers: nil) else { return nil }
        shared.cachedLock.withLock {
            if shared.cached.count >= 64 { shared.cached.removeAll(keepingCapacity: true) }
            shared.cached[path] = (bytes.int64Value, modified, result)
        }
        return result
    }

    static func install() { StreamVerification.shared.register(verifier: shared) }

    func verify(url: String, headers: [String: String], callback: StreamVerificationCallback) {
        guard admissions.wait(timeout: .now()) == .success else {
            callback.onResult(codec: nil, kbps: nil, sampleRateHz: nil, bitDepth: nil)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            defer { admissions.signal() }
            // A temporary burst of provider answers should wait for a probe
            // slot rather than fail verification immediately. Bound both the
            // active probes and the queued work.
            guard slots.wait(timeout: .now() + .seconds(7)) == .success else {
                callback.onResult(codec: nil, kbps: nil, sampleRateHz: nil, bitDepth: nil)
                return
            }
            defer { slots.signal() }
            do {
                let result = try probe.verifyAudioSource(source: url, headers: headers)
                callback.onResult(
                    codec: result.format.codec,
                    kbps: result.estimatedKbps.map { KotlinInt(value: Int32(clamping: $0)) },
                    sampleRateHz: KotlinInt(value: Int32(clamping: result.format.sampleRate)),
                    bitDepth: KotlinInt(value: Int32(clamping: result.format.bitDepth))
                )
            } catch {
                callback.onResult(codec: nil, kbps: nil, sampleRateHz: nil, bitDepth: nil)
            }
        }
    }
}
