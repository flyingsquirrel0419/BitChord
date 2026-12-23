# Architecture

[Documentation](README.md) · [Build from source](BUILD.md)

| Area | Where to look |
| --- | --- |
| App lifecycle, sign-in, and platform integration | [AppleApp/Sources/App](../AppleApp/Sources/App) |
| SwiftUI screens and settings | [AppleApp/Sources/UI](../AppleApp/Sources/UI) |
| Queue, source resolution, and playback session | [AppleApp/Sources/PlaybackSession](../AppleApp/Sources/PlaybackSession) |
| BitChord Connect on iOS | [AppleApp/Sources/Connect](../AppleApp/Sources/Connect) |
| Widgets | [AppleApp/Sources/Widget](../AppleApp/Sources/Widget) |
| Kotlin shared logic and Apple-specific bindings | [shared/src/commonMain](../shared/src/commonMain) · [shared/src/appleMain](../shared/src/appleMain) |
| Rust audio engine, analysis, mixing, and decoding | [native-core/src](../native-core/src) |
| App project and packaging | [AppleApp/project.yml](../AppleApp/project.yml) · [iOS release workflow](../.github/workflows/release.yml) |

For a playback issue, narrow down the boundary first: source lookup, stream resolution, decode/mix, or system output. Start with the component that owns that step. Use a small local or synthetic fixture when possible; a live provider check answers a different question from a deterministic test.

## BitChord Connect on iOS

Open Settings → BitChord Connect on the same Wi-Fi network as the PC. The screen advertises
`_bitchord._tcp` on port 47231. The desktop opens a WebSocket at `/connect`. Confirm only
matching codes. Pairing another computer replaces the previous Keychain entry. Leaving the
screen disconnects the remote and leaves desktop playback running.

Play on PC sends a window of YouTube tracks and the current playhead. The PC resolves its
own audio. Local files, stream URLs and account credentials stay on the phone. A matching
active desktop state confirms the transfer before local playback pauses.

The wire reference is [BitChord Android v1.11.1](https://github.com/kushagrasinghx/BitChord/tree/99f43f42ae37dedf3f5f021b1ede437662198f7b/app/src/main/java/com/music/bitchord/connect).
Run `bash scripts/check-connect.sh` on macOS for queue and CryptoKit compatibility checks.

## Addon proxies

The addon editor stores an opaque Keychain reference with each source. Test uses a temporary in-memory reference. The shared addon client scopes the Darwin session to the request, including renewal and redirects. Playback and downloads look up the route by source ID so two addons can use the same CDN through different proxies.

Apple's HTTP CONNECT and SOCKS5 routes disable direct failover. Use trusted networks and proxies because proxy authentication can cross the network in cleartext. Proxied downloads use a foreground session. Remote streams that require direct native playback, including the separate Dolby path, are rejected when proxied.

Run `bash scripts/check-addon-proxy.sh` for input validation. On device, compare two addons sharing a host with different routes, test credentials and renewal, then stop the proxy and verify that no direct request reaches the server during playback or download.

## Replay genre sources

Under Settings → Your Data & Backup → Work Out Genres, Replay uses genre tags
from the selected local music folder first. The existing off switch hides the
chart and clears both online permissions. Neither permission is included in
BitChord settings exports. Opening Replay can send unresolved artist names to
MusicBrainz and then Last.fm, each only if enabled. Last.fm uses the API key
from Account & Integrations. Scrobbling is independent.

The [Android ArtistFacts reference](https://github.com/kushagrasinghx/BitChord/blob/99f43f42ae37dedf3f5f021b1ede437662198f7b/app/src/main/java/com/music/bitchord/data/stats/ArtistFacts.kt)
informs the exact artist matching and tag ranking. Run `bash scripts/check-replay-genres.sh`
for offline fixtures. Regenerate the native-core bindings with the framework
when integrating the new `TrackMetadata.genre` field.
