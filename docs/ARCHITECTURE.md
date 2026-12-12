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
