#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
sources=AppleApp/Sources/PlaybackSession
# Isolate the production dimension reader from network and ImageIO dependencies.
{ echo 'import Foundation'; sed -n '/^actor CoverDimensions {/,/^}/p' "$sources/ArtworkRequests.swift"; } > "$dir/Cover.swift"
swiftc -parse-as-library -swift-version 5 "$sources/AudioFileDigests.swift" \
    "$sources/AutomixReload.swift" "$dir/Cover.swift" scripts/playback-work-verify/check.swift -o "$dir/check"
"$dir/check"
