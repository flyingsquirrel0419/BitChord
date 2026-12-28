#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
{
cat AppleApp/Sources/PlaybackSession/ReplayGenres.swift
cat <<'SWIFT'
let brainz = ReplayGenres.Provider.musicBrainz
let lastFM = ReplayGenres.Provider.lastFM
precondition(ReplayGenres.Provider.allCases == [brainz, lastFM])
precondition(brainz.consentKey != lastFM.consentKey)
for source in ReplayGenres.Provider.allCases {
    precondition(!source.isAllowed(enabled: false, consent: true, hasKey: true))
    precondition(!source.isAllowed(enabled: true, consent: false, hasKey: true))
}
precondition(brainz.isAllowed(enabled: true, consent: true, hasKey: false))
precondition(!lastFM.isAllowed(enabled: true, consent: true, hasKey: false))
precondition(lastFM.isAllowed(enabled: true, consent: true, hasKey: true))
let artist = #"A+B & "C"\D"#
let url = brainz.query(artist: artist, apiKey: nil)!
let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
precondition(url.host == "musicbrainz.org" && url.absoluteString.contains("%2B"))
precondition(query.first { $0.name == "query" }?.value == #"artist:"A+B & \"C\"\\D""#)
precondition(!query.contains { $0.name == "api_key" })
precondition(lastFM.query(artist: artist, apiKey: nil) == nil)
precondition(lastFM.query(artist: artist, apiKey: "") == nil)
precondition(ReplayGenres.local(["R&B;Hip-hop", "rnb", "Jazz", "hiphop", "seen live"]) == ["Hip-Hop", "R&B"])
let data = Data(#"""
{"artists":[
 {"name":"Similar","tags":[{"name":"Pop","count":100}]},
 {"name":"Exact","aliases":[{"name":"Alternate"}],"sort-name":"Sorted","tags":[
  {"name":"Rock","count":1},{"name":"seen live","count":9},{"name":"Jazz","count":3},
  {"name":"hiphop","count":6},{"name":"hip-hop","count":4}]}
]}
"""#.utf8)
for name in [" exact ", "ALTERNATE", "Sorted"] {
    precondition(brainz.genres(in: data, artist: name) == ["Hip-Hop", "Jazz"])
}
precondition(brainz.genres(in: data, artist: "Sim") == [])
precondition(brainz.genres(in: Data("{}".utf8), artist: artist) == nil)
precondition(lastFM.genres(in: Data(#"{"error":33}"#.utf8), artist: artist) == nil)
precondition(lastFM.genres(in: Data(#"{"toptags":{"tag":{"name":"Kpop"}}}"#.utf8), artist: artist) == ["K-Pop"])
precondition(lastFM.genres(in: Data(#"{"toptags":{"tag":[{"name":"rnb"},{"name":"R&B"}]}}"#.utf8), artist: artist) == ["R&B"])
print("PASS local tags, provider order, keyless artist query, exact matches, vote order and Last.fm responses")
SWIFT
} | swift -
