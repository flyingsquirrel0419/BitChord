#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
{
    cat AppleApp/Sources/PlaybackSession/BluetoothResume.swift
    cat <<'SWIFT'
let now = ContinuousClock.now
let pending = BluetoothResume(entryID: "song", selection: 7, intent: 3, pausedAt: now)
precondition(pending.permits(entryID: "song", selection: 7, intent: 3, now: now + .seconds(299)))
precondition(!pending.permits(entryID: "song", selection: 7, intent: 3, now: now + .seconds(300)))
precondition(!pending.permits(entryID: "song", selection: 7, intent: 4, now: now)) // remote pause
precondition(!pending.permits(entryID: "song", selection: 8, intent: 3, now: now)) // reloaded
precondition(!pending.permits(entryID: "next", selection: 7, intent: 3, now: now))
precondition(!pending.permits(entryID: nil, selection: 7, intent: 3, now: now))
precondition(BluetoothResume.isFreshOutput("car", previous: ["speaker"]))
precondition(!BluetoothResume.isFreshOutput("car", previous: ["car"]))
precondition(!BluetoothResume.isFreshOutput("car", previous: []))
precondition(!BluetoothResume.isFreshOutput(nil, previous: ["speaker"]))
precondition(!BluetoothResume.isFreshOutput("", previous: ["speaker"]))
print("PASS Bluetooth resume window, playback intent, selection and route identity")
SWIFT
} | swift -
