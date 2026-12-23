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

typealias Mode = BluetoothPlaybackMode
precondition(Mode.restore(saved: "", legacyEnabled: false) == .off)
precondition(Mode.restore(saved: "", legacyEnabled: true) == .reconnect)
precondition(Mode.restore(saved: "off", legacyEnabled: true) == .off)
precondition(Mode.restore(saved: "connection", legacyEnabled: false) == .connection)
precondition(Mode.restore(saved: "unknown", legacyEnabled: true) == .off)
for recent in [true, false] {
    precondition(!Mode.off.allowsPlayback(recentDisconnect: recent))
    precondition(Mode.reconnect.allowsPlayback(recentDisconnect: recent) == recent)
    precondition(Mode.connection.allowsPlayback(recentDisconnect: recent))
}

let speaker = BluetoothRoute(ids: ["speaker"])
let empty = BluetoothRoute(ids: [])
let car = BluetoothRoute(ids: ["car"], mediaID: "car", headphones: true)
let buds = BluetoothRoute(ids: ["buds"], mediaID: "buds", headphones: true)
let wired = BluetoothRoute(ids: ["wired"], headphones: true)
let mixed = BluetoothRoute(ids: ["car", "speaker"])
precondition(buds.prior(nil).lostHeadphones(to: speaker))
precondition(buds.prior(empty).lostHeadphones(to: empty))
precondition(speaker.prior(wired).lostHeadphones(to: speaker))
precondition(!buds.lostHeadphones(to: buds))
precondition(!speaker.lostHeadphones(to: empty))
precondition(!empty.isFresh("car"))
precondition(!speaker.isFresh(nil))
precondition(!speaker.isFresh(""))
precondition(BluetoothRoute(ids: [], confirmedLoss: true).isFresh("buds"))
precondition(!car.prior(nil).isFresh("car"))

let repeated = buds.baseline(for: buds, reported: speaker)
precondition(!repeated.isFresh("buds"))
var switching = BluetoothRouteSettlement(previous: repeated, initial: buds)
precondition(switching.sample(buds, otherAudio: false) == .waiting)
precondition(switching.sample(car, otherAudio: false) == .waiting)
precondition(switching.sample(car, otherAudio: false) == .ready("car"))

var delayed = BluetoothRouteSettlement(previous: speaker.prior(nil), initial: speaker)
for route in [speaker, empty, wired, mixed, car] {
    precondition(delayed.sample(route, otherAudio: false) == .waiting)
}
precondition(delayed.sample(car, otherAudio: false) == .ready("car"))
var duplicate = BluetoothRouteSettlement(previous: buds, initial: buds)
for _ in 1...12 { precondition(duplicate.sample(buds, otherAudio: false) == .waiting) }
for changed in [speaker, empty, mixed, wired, buds] {
    var drift = BluetoothRouteSettlement(previous: speaker, initial: car)
    precondition(drift.sample(car, otherAudio: false) == .waiting)
    precondition(drift.sample(changed, otherAudio: false) == .rejected)
}
var competing = BluetoothRouteSettlement(previous: speaker, initial: buds)
precondition(competing.sample(buds, otherAudio: false) == .waiting)
precondition(competing.sample(buds, otherAudio: true) == .rejected)
print("PASS Bluetooth preferences, intent, expiry, route history, settling, drift and competing audio")
SWIFT
} | swift -
