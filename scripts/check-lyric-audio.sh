#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
swiftc -parse-as-library -swift-version 5 \
  AppleApp/Sources/PlaybackSession/{MusicAnalysisQueue,LyricAudioPasses}.swift \
  scripts/lyric-audio-verify/check.swift -o "$dir/check"
"$dir/check"
