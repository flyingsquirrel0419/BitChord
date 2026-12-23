#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
{
    sed -n '/^enum CastHTTP {/,/^}/p' AppleApp/Sources/PlaybackSession/CastFileServer.swift
    cat <<'SWIFT'
let cases: [(String, Range<Int64>?)] = [
    ("bytes=0-0", 0..<1), ("bytes=3-", 3..<10), ("bytes=-4", 6..<10),
    ("bytes=-20", 0..<10), ("bytes=5-9223372036854775807", 5..<10),
    ("bytes=10-", nil), ("bytes=2-1", nil), ("bytes=-0", nil),
    ("bytes=0-1,3-4", nil), ("bytes=--1", nil), ("items=1-2", nil)
]
for (field, expected) in cases {
    precondition(CastHTTP.range(field, size: 10) == expected, field)
}
print("PASS Cast byte ranges")
SWIFT
} | swift -
python3 - <<'PY'
import json, pathlib, re
root = pathlib.Path('AppleApp')
regions = set(re.search(r'knownRegions: \[(.*?)\]', (root/'project.yml').read_text())[1].split(', '))
for catalog, keys in [
    ('Localization/Localizable', ['Cast current track', 'Couldn’t cast', 'The selected device receives', 'Cast playback controls']),
    ('Privacy/InfoPlist', ['NSLocalNetworkUsageDescription'])
]:
    strings = json.loads((root/'Resources'/(catalog+'.xcstrings')).read_text())['strings']
    for prefix in keys:
        units = next(v['localizations'] for k, v in strings.items() if k.startswith(prefix))
        assert set(units) == regions, prefix
        assert all(u['stringUnit']['value'] and u['stringUnit']['state'] == 'translated' for u in units.values())
print("PASS Cast localization coverage")
PY
