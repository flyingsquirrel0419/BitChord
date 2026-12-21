#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-quality-log.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sources=AppleApp/Sources
sed '/^#if canImport(Darwin)/,$d' "$sources/App/LoadingMonitor.swift" > "$work/Performance.swift"
cat > "$work/main.swift" <<'SWIFT'
import Foundation
var session = PerformanceSession()
session.sample(cpu: 15, seconds: 10, mb: 200)
session.sample(cpu: 3, seconds: 30, mb: 180)
session.recordLatency(200, cached: true, resolution: 120)
session.recordLatency(507, cached: false, resolution: 305)
precondition(session.summary.contains("305 ms (n=1)"))
var replay = PerformanceSession()
for sample in [(3252.0, 2956.0), (674, 322), (874, 305)] {
    replay.recordLatency(sample.0, cached: false, resolution: sample.1)
}
precondition(replay.summary.contains("1194 ms (n=3)"))
session.playback(true, at: 1)
session.playback(true, at: 2)
session.playback(false, at: 61)
session.playback(true, at: 999)
precondition(session.playingSeconds(at: 1001) == 62)
session.playback(false, at: 1001)
precondition(session.summary.contains("1m 2s"))
precondition(session.summary.contains("200 ms (n=1)"))
precondition(session.summary.contains("507 ms (n=1)"))
session.checks = 4
session.matches = 3
let text = session.summary
for item in ["45.0%", "150.0%", "200 MB", "180 MB", "353 ms", "75% (3/4)"] {
    precondition(text.contains(item), text)
}
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer {
    defaults.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: directory)
}
for i in 0..<7 {
    let log = PlaybackDebugLog(directory: directory, defaults: defaults)
    if i == 0 { log.setDeveloperEnabled(true) }
    precondition(log.developerEnabled)
    log.record("run-\(i)")
    log.health(.environment(rate: 48000, bitPerfect: true))
    log.health(.environment(rate: 48000, bitPerfect: true))
    for _ in 0..<31 { log.health(.underruns(11)) }
    log.health(.underruns(4))
    log.markCleanExit()
}
for folder in [directory, directory.appendingPathComponent("General")] {
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "log" }
    precondition(files.count == 5)
    for file in files {
        let body = try String(contentsOf: file, encoding: .utf8)
        precondition(!body.contains("run-0") && !body.contains("run-1"))
        if folder != directory {
            precondition(body.components(separatedBy: "environment").count == 2)
            precondition(body.contains("underruns(345)") && body.components(separatedBy: "underruns(").count == 2)
        }
    }
}
print("PASS session metrics, persistence, retention and environment deduplication")
SWIFT
swiftc "$sources/App/NetworkTiming.swift" "$sources/PlaybackSession/PlaybackDebugLog.swift" "$work/Performance.swift" "$work/main.swift" -o "$work/check"
"$work/check"
find "$sources" -name '*.swift' -print0 | xargs -0 swiftc -frontend -parse
