import Foundation

/// One Opus packet is 40 ms. Count buffers through rendering, independent of
/// downstream Bluetooth latency. Each source gets a fresh buffer policy.
struct DirectAudioBuffer {
    private(set) var queued = 0
    private(set) var target = 5
    private(set) var drains = 0
    private(set) var drops = 0

    mutating func enqueue() -> Bool {
        guard queued < 12 else { drops += 1; return false }
        queued += 1
        return true
    }

    mutating func rendered(expectingAudio: Bool) {
        guard queued > 0 else { return }
        queued -= 1
        if queued == 0 && expectingAudio {
            drains += 1
            target = min(8, target + 1)
        }
    }
}

/// Monotonic times in seconds. Keep the last arrival across report windows.
struct DirectPacketTiming {
    private var last: Double?
    private var reported: Double?
    private var packets = 0
    private var peak = 0
    private var gaps = 0

    mutating func resetGap() { last = nil }

    mutating func observe(_ now: Double) -> String? {
        let ms = Int(((now - (last ?? now)) * 1000).rounded())
        last = now
        peak = max(peak, ms)
        packets += 1
        if ms >= 120 { gaps += 1 }
        guard reported == nil || now - (reported ?? now) >= 10 else { return nil }
        reported = now
        return flush()
    }

    mutating func flush() -> String? {
        guard packets > 0 else { return nil }
        defer { packets = 0; peak = 0; gaps = 0 }
        return "packets=\(packets) maxGapMs=\(peak) gaps120ms=\(gaps)"
    }
}
