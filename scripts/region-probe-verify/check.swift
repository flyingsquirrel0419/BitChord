import Foundation

@main
struct Check {
    static func main() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let path = dir.appendingPathComponent("audio").path
        func write(_ suffix: String, bytes: Int = 0) throws {
            try Data(count: bytes).write(to: URL(fileURLWithPath: path + suffix))
        }
        let probe = PlaybackRegionProbe()
        func check(_ expected: PlaybackRegionProbe.Action, _ tick: Int, trim: Bool = true) async {
            let actual = await probe.poll(path: path, tick: tick, trimEdges: trim)
            precondition(actual == expected, "tick \\(tick): \\(actual), expected \\(expected)")
        }

        try write("")
        await check(.final, 0)
        try write(".grow")
        await check(.final, 0, trim: false)
        await check(.wait, 0)
        try write("", bytes: 1)
        await check(.partial, 1)
        for tick in 2..<60 { await check(.wait, tick) }
        try write("", bytes: 2)
        await check(.partial, 60)
        // Same byte count, download finished while processing the partial scan.
        try write(".complete")
        await check(.final, 61)
        try fm.removeItem(atPath: path + ".complete")
        for suffix in [".failed", ".playback-cancelled"] {
            try write(suffix)
            await check(.stop, 62)
            try fm.removeItem(atPath: path + suffix)
        }

        let growing = PlaybackRegionProbe()
        var scans: [Int] = []
        for tick in 0..<60 {
            try write("", bytes: tick + 1)
            let action = await growing.poll(path: path, tick: tick, trimEdges: true)
            if action == .partial { scans.append(tick) }
        }
        precondition(scans == [0, 1, 3, 7, 15, 31])
        try fm.removeItem(atPath: path + ".grow")
        let final = await growing.poll(path: path, tick: 60, trimEdges: true)
        precondition(final == .final)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await growing.poll(path: path, tick: 61, trimEdges: true)
        }
        let action = await cancelled.value
        precondition(action == .stop)
        print("60 polls: 6 scans during growth, 1 on stalled data. Completion and cancellation passed.")
    }
}
