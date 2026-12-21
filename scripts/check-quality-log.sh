#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
python3 - "$root" <<'PY'
import sys
from pathlib import Path

root = Path(sys.argv[1])
load = (root / "AppleApp/Sources/PlaybackSession/PlaybackController+LoadResults.swift").read_text()
log = (root / "AppleApp/Sources/PlaybackSession/PlaybackDebugLog.swift").read_text()
sheet = (root / "AppleApp/Sources/UI/AudioPipelineSheet.swift").read_text()
fields = [
    "source=", "route_kind=", "claimed_quality=", "claimed_max_kbps=", "measured_codec=", "measured_rate=",
    "measured_depth=", "measured_kbps=", "output_rate=", "output_format=",
    "loudness_origin=", "bit_perfect=",
]
checks = {
    "one quality record is emitted on every successful track start": "quality-start" in load,
    "source field reports the resolved playback origin": "switch resolvedOrigin[entry.id]" in load and all(origin in load for origin in ["case .local:", "case .cache:", "case .youtube:", "case .substitute:"]),
    "quality record includes claimed and measured stream/output fields": all(field in load for field in fields),
    "pipeline sheet shows claimed quality beside measured stream": 'row("Requested Source Quality", claimedQuality)' in sheet and 'row("Measured Stream", measuredStream)' in sheet,
    "missing loudness takes precedence over measurement substring": load.index("== \"no measurement\"") < load.index("contains(\"measurement\")"),
    "loudness origin maps the engine's actual metadata": 'loudnessOrigin = "player_response"' in load and 'loudnessOrigin = "analyzed"' in load and 'loudnessOrigin = "none"' in load,
    "diagnostic persistence sanitizes and bounds each event": "Self.sanitize(" in log and "capacity" in log and "limit = 2 * 1024 * 1024" in log,
}
for label, passed in checks.items():
    print(f"{'PASS' if passed else 'FAIL'} {label}")
if not all(checks.values()):
    raise SystemExit(1)
PY

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat >"$work/main.swift" <<'SWIFT'
import Foundation
let report = "failure\n[clients] A=x, B=y, B=y, C=z, B=y"
precondition(PlaybackDebugLog.compactClientReport(report) == "failure\n[clients] A=x, B=y, C=z (2 duplicates omitted)")
precondition(PlaybackDebugLog.compactClientReport("other, other") == "other, other")
let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { try? FileManager.default.removeItem(at: folder); defaults.removePersistentDomain(forName: suite) }
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
try Data("legacy\nCookie: secret123".utf8).write(to: folder.appendingPathComponent("1.log"))
let log = PlaybackDebugLog(directory: folder, defaults: defaults)
func unexpected() -> String { fatalError("eager developer log") }
log.record(unexpected())
log.health(.playbackError)
func read(_ channel: PlaybackDebugLog.Channel) throws -> String {
    let url = try log.export(channel, summary: "summary", snapshot: "snapshot")
    defer { try? FileManager.default.removeItem(at: url) }
    return try String(contentsOf: url, encoding: .utf8)
}
let general = try read(.general)
precondition(general.contains("playbackError") && !general.contains("legacy") && !general.contains("snapshot"))
log.setDeveloperEnabled(true)
log.record("detail", about: "song")
let reason = "A preferred source failed while searching or opening its stream. Check the source's connection and authorization."
log.record(PlaybackDebugLog.upgradeEvent(reason))
log.record(PlaybackDebugLog.upgradeEvent(reason + " Authorization: sensitive123"))
log.record("code=private456")

log.record("accessToken=private123")
let dev = try read(.developer)
for item in ["summary","snapshot","legacy","song","playbackError"] { precondition(dev.contains(item)) }
precondition(dev.contains("source_error stage=search_or_open"))
precondition(!dev.contains("sensitive123") && !dev.contains("private456"))
precondition(!dev.contains("private123") && !dev.contains("secret123"))
try log.clear(.developer)
let cleared = try read(.developer)
precondition(!cleared.contains("song") && cleared.contains("playbackError") && log.dump().isEmpty)
log.setDeveloperEnabled(false)
precondition((try? read(.developer)) == nil)
SWIFT
swiftc "$root/AppleApp/Sources/PlaybackSession/PlaybackDebugLog.swift" "$work/main.swift" -o "$work/test"
"$work/test"
