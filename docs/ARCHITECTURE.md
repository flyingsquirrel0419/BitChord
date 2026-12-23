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

## Addon proxies

The addon editor stores an opaque Keychain reference with each source. Test uses a temporary in-memory reference. The shared addon client scopes the Darwin session to the request, including renewal and redirects. Playback and downloads look up the route by source ID so two addons can use the same CDN through different proxies.

Apple's HTTP CONNECT and SOCKS5 routes disable direct failover. Use trusted networks and proxies because proxy authentication can cross the network in cleartext. Proxied downloads use a foreground session. Remote streams that require direct native playback, including the separate Dolby path, are rejected when proxied.

Run `bash scripts/check-addon-proxy.sh` for input validation. On device, compare two addons sharing a host with different routes, test credentials and renewal, then stop the proxy and verify that no direct request reaches the server during playback or download.
