#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
swiftc -parse-as-library -swift-version 5 \
  AppleApp/Sources/PlaybackSession/PlaybackRegionProbe.swift \
  scripts/region-probe-verify/check.swift -o "$dir/check"
"$dir/check"

# Compile the production SponsorBlock actor with an offline transport.
{
  echo 'import Foundation'
  echo '#if canImport(FoundationNetworking)'
  echo 'import FoundationNetworking'
  echo '#endif'
  sed -n '/^struct NonMusicSegment:/,/^\/\/\/ Only complete/p' AppleApp/Sources/PlaybackSession/PlaybackRegionStore.swift | sed '$d'
} > "$dir/Segments.swift"
swiftc -parse-as-library -swift-version 5 "$dir/Segments.swift" \
  scripts/region-probe-verify/sponsor.swift -o "$dir/sponsor"
"$dir/sponsor"
