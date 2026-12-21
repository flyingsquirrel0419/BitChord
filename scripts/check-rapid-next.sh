#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Exercise the actual transport method with a deliberately delayed mixer.
cat > "$work/main.swift" <<'SWIFT'
struct Transport {
    enum Mode { case off, all }
    var repeatMode = Mode.off
    var queue = [0,1,2], playingIndex = 0
    var playGeneration = 1, queueNextRevision = 1, resumeGeneration = 1
    var pendingManualSkip: (target: Int, generation: Int, revision: Int, resume: Int)?
    var loaded: Int?
    func noteLocalIntent() {}
    func nextPlayableIndex(after index: Int) -> Int? { queue.indices.first { $0 > index } }
    func maybeAutoplay(lowWaterRefill: Bool) {}
    mutating func trySkipToArmed(_ target: Int) -> Bool {
        guard pendingManualSkip == nil else { return false }
        pendingManualSkip = (target, playGeneration, queueNextRevision, resumeGeneration)
        return true
    }
    mutating func loadCurrent(_ target: Int, startAt: Double?, refreshAutoplay: Bool) {
        if target != playingIndex || startAt == 0 { loaded = target }
    }
SWIFT
sed -n '/^    func advanceToNext(/,/^    }/p' AppleApp/Sources/PlaybackSession/PlaybackController+Transport.swift | sed 's/func advanceToNext/mutating func advanceToNext/' >> "$work/main.swift"
cat >> "$work/main.swift" <<'SWIFT'
}
var first = Transport()
first.advanceToNext(userInitiated: true)
precondition(first.pendingManualSkip?.target == 1 && first.loaded == nil)
var second = first
second.advanceToNext(userInitiated: true)
precondition(second.loaded == 2)
var edited = first
edited.queueNextRevision += 1
edited.advanceToNext(userInitiated: true)
precondition(edited.loaded == 1)
first.queue = [0,1]
first.repeatMode = .all
first.advanceToNext(userInitiated: true)
precondition(first.loaded == 0)
SWIFT
swift "$work/main.swift"
