#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
swiftc -parse-as-library -swift-version 5 \
  AppleApp/Sources/PlaybackSession/PlaybackRegionProbe.swift \
  scripts/region-probe-verify/check.swift -o "$dir/check"
"$dir/check"
