#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
session=AppleApp/Sources/PlaybackSession
grep -q 'MusicHapticsSupported: true' AppleApp/project.yml
grep -q MPNowPlayingInfoPropertyInternationalStandardRecordingCode "$session/NowPlayingController.swift"
test "$(grep -c 'music.isrc = recordingCode' "$session/NowPlayingController.swift")" = 2
{
    cat "$session/MusicHapticsPolicy.swift"
    cat <<'SWIFT'
precondition(MusicHapticsPolicy.recordingCode(" us-abc-24-01234 ") == "USABC2401234")
precondition(MusicHapticsPolicy.recordingCode("GB1A22212345") == "GB1A22212345")
for invalid in ["", "video123456", "AB12X2Z12345", "123452412345", "USABC2401234X"] {
    precondition(MusicHapticsPolicy.recordingCode(invalid) == nil)
}
for mask in 0..<64 {
    let use = MusicHapticsPolicy.useBeats(systemActive: mask & 32 != 0, enabled: mask & 1 != 0, foreground: mask & 2 != 0,
        checking: mask & 4 != 0, available: mask & 8 != 0, applePlaying: mask & 16 != 0)
    precondition(use == (mask == 35))
}
precondition(PlaybackBeatGrid([]) == nil)
precondition(PlaybackBeatGrid([0, 0.5, 0.5, 1]) == nil)
precondition(PlaybackBeatGrid([0, 0.5, .nan, 1]) == nil)
let grid = PlaybackBeatGrid([0.25, 0.75, 1.25, 1.75, 2.5])!
precondition(grid.bpm == 120)
precondition(grid.next(after: 0.75, rate: 2)?.delay == 0.25)
precondition(grid.next(after: 2, rate: 0.5)?.delay == 1)
precondition(grid.next(after: 2.5, rate: 1) == nil)
precondition(grid.next(after: 0, rate: 0) == nil)
print("PASS Music Haptics metadata, eligibility and measured beat timing")
SWIFT
} | swift -
