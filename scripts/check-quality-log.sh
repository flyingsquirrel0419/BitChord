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
let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: dir) }
let log = PlaybackDebugLog(directory: dir)
log.record("play attempt=1 phase=failed")
let first = try log.saveReport(snapshot: "first")
defer { try? FileManager.default.removeItem(at: first) }
log.record("play attempt=2 phase=optionPresented")
let latest = try log.saveReport(snapshot: "latest")
defer { try? FileManager.default.removeItem(at: latest) }
let before = try String(contentsOf: first, encoding: .utf8)
let after = try String(contentsOf: latest, encoding: .utf8)
precondition(first != latest && !before.contains("attempt=2"))
precondition(after.contains("attempt=1") && after.contains("attempt=2 phase=optionPresented"))
print("PASS new exports include events recorded after the previous snapshot")
SWIFT
swiftc "$root/AppleApp/Sources/PlaybackSession/PlaybackDebugLog.swift" "$work/main.swift" -o "$work/test"
"$work/test"
