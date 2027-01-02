#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc AppleApp/Sources/PlaybackSession/LyricPreview.swift AppleApp/Sources/Shared/LiveLyricsAttributes.swift scripts/live-lyrics-verify/main.swift -o "$tmp/check"
"$tmp/check"
