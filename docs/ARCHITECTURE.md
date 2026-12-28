# Architecture

[Documentation](README.md) · [Build from source](BUILD.md)

| Area | Where to look |
| --- | --- |
| App lifecycle, sign-in, and platform integration | [AppleApp/Sources/App](../AppleApp/Sources/App) |
| SwiftUI screens and settings | [AppleApp/Sources/UI](../AppleApp/Sources/UI) |
| Queue, source resolution, and playback session | [AppleApp/Sources/PlaybackSession](../AppleApp/Sources/PlaybackSession) |
| Widgets | [AppleApp/Sources/Widget](../AppleApp/Sources/Widget) |
| Kotlin shared logic and Apple-specific bindings | [shared/src/commonMain](../shared/src/commonMain) · [shared/src/appleMain](../shared/src/appleMain) |
| Rust audio engine, analysis, mixing, and decoding | [native-core/src](../native-core/src) |
| App project and packaging | [AppleApp/project.yml](../AppleApp/project.yml) · [iOS release workflow](../.github/workflows/release.yml) |

For a playback issue, narrow down the boundary first: source lookup, stream resolution, decode/mix, or system output. Start with the component that owns that step. Use a small local or synthetic fixture when possible; a live provider check answers a different question from a deterministic test.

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
