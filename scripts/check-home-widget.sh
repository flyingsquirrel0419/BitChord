#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation
typealias Snapshot = MediaWidgetSnapshot
let original = "app.bitchord.BitChord"
for host in [original, original + ".TEAMID1234", "custom.bundle.TEAMID1234"] {
    let app = Snapshot.groups(bundleID: host, extensionTarget: false)
    let widget = Snapshot.groups(bundleID: host + ".widget", extensionTarget: true)
    precondition(app == widget && app.first == "group." + host)
    precondition(app.last == "group." + original && Set(app).count == app.count)
}
let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: file) }
precondition(Snapshot.read(file) == nil)
let song = Snapshot(title: "Song", artist: "Artist", playing: true, canNext: true,
                    canPrevious: false, artwork: Data([1,2,3]), upcoming: ["Song", "Song", "Next"])
let next = Snapshot(title: "Next", artist: "Artist", playing: false, canNext: false,
                    canPrevious: true, artwork: nil)
for snapshot in [song, next] {
    try snapshot.write(file)
    precondition(Snapshot.read(file) == snapshot)
}
precondition(Snapshot.read(file)?.upcoming == nil)
try Data("invalid".utf8).write(to: file)
precondition(Snapshot.read(file) == nil)
print("PASS signed group resolution, metadata, controls, cover replacement and invalid snapshots")
SWIFT
swiftc AppleApp/Sources/Shared/MediaWidgetSnapshot.swift "$work/main.swift" -o "$work/test"
"$work/test"
grep -Fq 'Sources/Shared/MediaWidgetSnapshot.swift' AppleApp/project.yml
grep -Fq 'reloadTimelines(ofKind: MediaWidgetSnapshot.kind)' AppleApp/Sources/PlaybackSession/WidgetStatePublisher.swift
grep -Fq 'StaticConfiguration(kind: MediaWidgetSnapshot.kind' AppleApp/Sources/Widget/BitChordWidget.swift
find AppleApp/Sources -name '*.swift' -print0 | xargs -0 swiftc -frontend -parse
for variant in coverKind controlsKind lockKind; do
    grep -Fq "reloadTimelines(ofKind: MediaWidgetSnapshot.$variant)" AppleApp/Sources/PlaybackSession/WidgetStatePublisher.swift
    grep -Fq "StaticConfiguration(kind: MediaWidgetSnapshot.$variant" AppleApp/Sources/Widget/BitChordWidget.swift
done
