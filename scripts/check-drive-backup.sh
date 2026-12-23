#!/usr/bin/env bash
# Exercise the shipped snapshot codec and listening store without an Apple SDK or account.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PYTHON'
from pathlib import Path
import json, re
app = Path('AppleApp')
source = (app / 'Sources/UI/Settings/DriveBackup.swift').read_text()
strings = json.loads((app / 'Resources/Localization/Localizable.xcstrings').read_text())['strings']
project = (app / 'project.yml').read_text()
regions = set(re.search(r'knownRegions: \[(.+?)\]', project)[1].split(', '))
keys = set(re.findall(r'(?:Text|Label|Button|confirmationDialog|navigationTitle)\("([^"]+)"', source))
for key in keys:
    values = strings[key]['localizations']
    assert set(values) == regions and all(v['stringUnit']['value'].strip() for v in values.values()), key
assert 'GIDClientID: "$(GOOGLE_IOS_CLIENT_PREFIX).apps.googleusercontent.com"' in project
assert 'com.googleusercontent.apps.$(GOOGLE_IOS_CLIENT_PREFIX)' in project
print(f'PASS Drive configuration and {len(keys)} labels across {len(regions)} locales')
PYTHON
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sed -e 's/import BitChordShared/enum ArtistFacts { static let genresEnabled = false }/' \
    -e 's/UserDefaults.standard/testDefaults/g' \
    AppleApp/Sources/PlaybackSession/ListeningStore.swift > "$work/Store.swift"
cat > "$work/main.swift" <<'SWIFT'
import Foundation

let suite = UUID().uuidString
let testDefaults = UserDefaults(suiteName: suite)!
defer { testDefaults.removePersistentDomain(forName: suite) }
let folder = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("months")
ListeningStore.folderOverride = folder
ListeningStore.persistenceDisabled = true
testDefaults.set(true, forKey: "autoplay")
testDefaults.set("private", forKey: "webdav_username")
let track = ListeningStore.Track(id: "sample", title: "Example", artist: "Artist",
    art: "https://example.org/private", ms: 4000, plays: 1)
let month = ListeningStore.StoredBucket(month: ListeningStore.monthKey(), tracks: [track])
let history = try JSONEncoder().encode(ListeningStore.ExportEnvelope(months: [month]))
let data = try DriveSnapshot.encode(settings: #"{"autoplay":"true","webdav_username":"private","playback_speed":"0"}"#,
                                    history: history, defaults: testDefaults)
precondition(!String(decoding: data, as: UTF8.self).contains("private"))
let snapshot = try DriveSnapshot.decode(data)
precondition(snapshot.prefs == ["autoplay": "true", "replay_genres": "true"])
let store = ListeningStore()
try MainActor.assumeIsolated { try store.restoreValidatedMonths(snapshot.listening.months) }
let target = folder.appendingPathComponent(month.month + ".json")
let original = try Data(contentsOf: target)
let saved = try JSONDecoder().decode(ListeningStore.StoredBucket.self, from: original)
precondition(saved.tracks.first?.id == "sample")
func reject(_ candidate: DriveSnapshot) throws {
    let bytes = try JSONEncoder().encode(candidate)
    precondition((try? DriveSnapshot.decode(bytes)) == nil)
}
func invalid(_ months: [ListeningStore.StoredBucket]) throws {
    try reject(DriveSnapshot(app: snapshot.app, version: 1, prefs: snapshot.prefs, listening: .init(months: months)))
}
var bad = saved
bad.tracks.append(saved.tracks[0])
try invalid([bad])
try invalid([saved, saved])
try invalid([])
bad = saved
bad.month = "../data"
try invalid([bad])
bad = saved
bad.dayHours = [saved.month + "-01": [1]]
try invalid([bad])
bad = saved
bad.tracks[0].plays = Int.max
try invalid([bad])
try reject(DriveSnapshot(app: "other", version: 1, prefs: snapshot.prefs, listening: snapshot.listening))
try reject(DriveSnapshot(app: snapshot.app, version: 2, prefs: snapshot.prefs, listening: snapshot.listening))
try reject(DriveSnapshot(app: snapshot.app, version: 1, prefs: ["replay_genres":"true","webdav_url":"x"], listening: snapshot.listening))
precondition((try? DriveSnapshot.decode(data.dropLast())) == nil)
let unchanged = try Data(contentsOf: target)
precondition(unchanged == original)
print("PASS Drive snapshot round trip, privacy filtering, staged import and malformed snapshot rejection")
SWIFT
swiftc -D DEBUG -swift-version 5 "$work/Store.swift" AppleApp/Sources/UI/Settings/DriveSnapshot.swift "$work/main.swift" -o "$work/check"
"$work/check" "$work"
