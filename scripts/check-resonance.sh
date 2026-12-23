#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "$PWD/.resonance.XXXXXX")
trap 'rm -rf "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation
for server in ["", "http://host", "https://user@host", "host/path", "host?query", "host#fragment", "host:99999", "host\\other"] {
    precondition(ResonanceAccount(server: server, username: "test", key: "test") == nil)
}
precondition(ResonanceAccount(server: "host", username: "..", key: "test") == nil)
precondition(ResonanceAccount(server: "host", username: "test", key: "a\nb") == nil)
let account = ResonanceAccount(server: " example.invalid:8443/ ", username: " A/B + ", key: "test")!
let request = account.request(.profile)!
precondition(request.url?.absoluteString == "https://example.invalid:8443/api/v1/users/A%2FB%20%2B/profile")
precondition(request.httpMethod == "GET" && request.value(forHTTPHeaderField: "Authorization") == "Bearer test")
let date = Date(timeIntervalSince1970: 1704067200)
var play = ResonancePlay()
precondition(play.shouldAnnounce(at: date))
precondition(!play.shouldAnnounce(at: Date()))
precondition(!play.shouldSubmit(position: 89, duration: 200, percent: 45, ended: false))
precondition(play.shouldSubmit(position: 90, duration: 200, percent: 45, ended: false))
play.pause()
precondition(play.shouldAnnounce(at: Date()) && play.started == date)
precondition(!play.shouldSubmit(position: 200, duration: 200, percent: 45, ended: true))
var repeatPlay = ResonancePlay()
precondition(repeatPlay.shouldAnnounce(at: date))
precondition(!repeatPlay.shouldSubmit(position: 90, duration: 0, percent: 45, ended: false))
precondition(repeatPlay.shouldSubmit(position: 90, duration: 0, percent: 45, ended: true))
func payload(_ start: Date?, _ duration: Double) throws -> [String: Any] {
    let value = ResonancePayload(artist: "Artist", track: "Track", album: " ", duration: duration, position: 30, listenStart: start)
    let body = try JSONEncoder().encode(value)
    let post = account.request(start == nil ? .nowplaying : .listens, body: body)!
    precondition(post.httpMethod == "POST" && post.httpBody == body)
    precondition(post.url?.lastPathComponent == (start == nil ? "nowplaying" : "listens"))
    return try JSONSerialization.jsonObject(with: body) as! [String: Any]
}
let now = try payload(nil, 200)
let unknown = try payload(nil, 0)
let listen = try payload(play.started, 200)
precondition(now["expires_in"] as? Int == 170 && unknown["expires_in"] as? Int == 60)
precondition(now["listened_at"] == nil && now["duration_ms"] == nil)
precondition(listen["duration_ms"] as? Int == 200000 && listen["listened_at"] as? String == "2024-01-01T00:00:00Z")
precondition(listen["expires_in"] == nil && listen["album"] == nil)
print("PASS Resonance account validation, requests, threshold, end fallback and deduplication")
SWIFT
swiftc AppleApp/Sources/PlaybackSession/ResonanceAPI.swift "$work/main.swift" -o "$work/test"
"$work/test"
python3 - <<'PY'
import json
from pathlib import Path
catalog = json.loads(Path("AppleApp/Resources/Localization/Localizable.xcstrings").read_text())["strings"]
languages = "en de es fr he hi id it ja ko pl pt-BR ru th tr vi zh-Hans zh-Hant zh-HK".split()
for key in ["Username", "HTTPS server", "API key", "Disconnect", "Lead artist only", "Scrobble threshold",
            "Share now playing and listens", "Resonance error. Check the server, username and API key."]:
    for language in languages:
        unit = catalog[key]["localizations"][language]["stringUnit"]
        assert unit["state"] == "translated" and unit["value"].strip(), (key, language)
print("PASS Resonance settings in all 19 locales")
PY
