#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swiftc -parse-as-library AppleApp/Sources/PlaybackSession/CanvasPlaylist.swift \
    scripts/canvas-playlist-verify/check.swift -o "$work/verify"
cd "$work"
for mode in independent_segments single_file; do
    ffmpeg -y -v error -f lavfi -i testsrc2=size=240x320:rate=12 -t 3 -c:v libx264 -g 12 \
        -f hls -hls_time 1 -hls_segment_type fmp4 -hls_playlist_type vod -hls_flags "$mode" clip.m3u8
    ./verify
    for input in clip.m3u8 movie.mp4; do
        ffmpeg -v error -i "$input" -f framemd5 - | awk -F, '!/^#/ {print $NF}' > "$input.hash"
    done
    test "$(wc -l < movie.mp4.hash)" -eq 36
    cmp clip.m3u8.hash movie.mp4.hash
    echo "$mode passed"
done
