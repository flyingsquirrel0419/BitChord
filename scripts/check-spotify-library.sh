#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation

let list = SpotifyPlaylistsPayload.decode(#"{"playlists":[{"id":"p","name":"List","trackCount":6}]}"#)!
let playlist = SpotifyPlaylistPayload.decode(#"{"id":"p","name":"List","tracks":[{"title":"Song","artists":"Artist","durationMs":90000,"album":"Album"}]}"#)!
precondition(list.playlists.first?.id == playlist.id)
let track = playlist.tracks[0]
let hit = SpotifyMatchPayload.decode(#"{"status":"MATCHED","videoId":"one","title":"Recording","durationText":"1:30","confidence":1}"#)!
let uncertain = SpotifyMatchPayload.decode(#"{"status":"AMBIGUOUS","videoId":"two","confidence":0.5}"#)!
let blank = SpotifyMatchPayload.decode(#"{"status":"MATCHED","videoId":" ","confidence":1}"#)!
let missing = SpotifyMatchPayload.decode(#"{"status":"MISSING","confidence":0}"#)!
var queue = SpotifyPlayback()
for result in [SpotifyMatchResult.success(uncertain), .success(hit), .failure("offline"),
               .success(blank), .success(missing), .success(hit)] {
    queue.append(result, for: track)
}
precondition(queue.completed == 6 && queue.failures == 1)
precondition(queue.positions == [1: 0, 5: 1])
precondition(queue.entries.map(\.source) == ["yt:one", "yt:one"])
precondition(queue.entries[0].title == "Recording" && queue.entries[0].artist == "Artist")
precondition(queue.entries[0].durationSeconds == 90 && !queue.entries[0].isLocal)
print("PASS Spotify payloads, match filtering, duplicate positions and playback metadata")
SWIFT
swiftc AppleApp/Sources/PlaybackSession/QueueEntry.swift AppleApp/Sources/UI/Library/SpotifyPlayback.swift \
  "$work/main.swift" -o "$work/test"
"$work/test"
python3 - <<'PY'
import json, pathlib, re
app = pathlib.Path("AppleApp")
strings = json.loads((app / "Resources/Localization/Localizable.xcstrings").read_text())["strings"]
regions = set(re.search(r"knownRegions: \[(.+?)\]", (app / "project.yml").read_text())[1].split(", "))
for key in [
    "Spotify Library", "Check Spotify Canvas in Settings to load your playlists.",
    "No playlists found", "Couldn’t load tracks", "No tracks", "Unavailable",
    "Play current YouTube Music matches (%lld)", "Retry", "Play", "Shuffle",
    "Spotify Canvas and playlist access are optional. Leave blank to skip both.",
]:
    assert regions == set(strings[key]["localizations"]), key
print("PASS Spotify Library language coverage")
PY
