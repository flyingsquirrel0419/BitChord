<div align="center">
  <a href="README.ko.md">한국어</a> · <strong>English</strong> · <a href="README.es.md">Español</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a>
</div>

<div align="center">

<img src="artwork/readme/icon.png" width="88" alt="">

# BitChord

**An independently maintained SwiftUI music player for iPhone and iPad**

Play YouTube Music, local files, and WebDAV libraries in one queue.<br>
Let AutoMix handle the transitions, or hear each album gaplessly.

[![Latest release](https://img.shields.io/github/v/release/flyingsquirrel0419/BitChord?label=Download&color=F52652&style=flat-square)](https://github.com/flyingsquirrel0419/BitChord/releases/latest)
[![iOS and iPadOS 18 or later](https://img.shields.io/badge/iOS_%26_iPadOS-18%2B-30363D?style=flat-square&logo=apple)](#install)
[![GPL v3](https://img.shields.io/badge/License-GPLv3-30363D?style=flat-square)](LICENSE)

[**Install**](#install)　·　[Listening modes](#listening-modes)　·　[Build from source](#build-from-source)

<a href="artwork/readme/iphone.webp"><img src="artwork/readme/iphone.webp" width="23%" alt="Listen Now on iPhone, showing recent albums and featured playlists"></a>&nbsp;&nbsp;<a href="artwork/readme/ipad.webp"><img src="artwork/readme/ipad.webp" width="71.3%" alt="Explore on iPad, with music by mood and genre above the mini player"></a>

</div>

<a id="download"></a>

## Install

<a href="https://github.com/flyingsquirrel0419/BitChord/releases/latest"><img src="artwork/readme/download-ios.svg" alt="Download BitChord for iPhone and iPad" width="210"></a>

1. On the [latest release](https://github.com/flyingsquirrel0419/BitChord/releases/latest), open **Assets** and download the file ending in `-ios-unsigned.ipa`. You need iOS or iPadOS 18 or later.
2. Sign and install the IPA with [AltStore](https://altstore.io), [SideStore](https://sidestore.io), or [Sideloadly](https://sideloadly.io). Trust the developer profile if your device prompts you.
3. Search for a song, start playback, and add a second track to the queue. Open **Now Playing** and tap **AutoMix** to hear the transition at the end of the first track.

<details>
<summary>Updating, signing, and iCloud</summary>

To keep local data, leave BitChord installed and sign the new IPA with the same identity before installing over it. Some signing methods require periodic renewal. iCloud features require a signing team with the appropriate capabilities. Otherwise, supported settings stay on the device.

</details>

<a id="features"></a>

## Listening modes

| When you want to… | Try this |
| --- | --- |
| Hear a live album without pauses | Turn off **AutoMix** and set **Crossfade** to **0s** in playback settings. |
| Fade songs together for a fixed time | Leave **AutoMix** off and choose a **Crossfade** duration. |
| Match each transition to the music | Enable **AutoMix**. It analyzes tempo, beats, and phrases to choose when and how to blend the tracks. |
| Find a smoother order for a long queue | Turn on **Smart Sequencing** with AutoMix. It takes priority over shuffle and keeps manually queued tracks in order. |

### Follow the audio path

Open **Audio Pipeline** during playback to compare the source codec and sample rate with the output device. For example, a 48 kHz recording playing through a 44.1 kHz route needs sample rate conversion. The panel shows where that happens.

When a configured source offers a lossless copy, BitChord can start playback immediately and switch once it verifies the recording. The source format and the audio your device outputs can differ.

### Library and lyrics

- **Offline listening** — Download tracks with their artwork, or play files from your device and WebDAV libraries.
- **Synced lyrics** — Follow the current line or individual words when a lyrics provider supplies timing.
- **Now Playing** — Control playback with widgets and system controls. On iOS 27, BitChord can supply animated Lock Screen artwork when the system requests it.
- **Listening history** — Scrobble to Last.fm or ListenBrainz, or share the current track through Discord Rich Presence.

<details>
<summary>Optional services and analysis models</summary>

- **Listen Together** needs a compatible server. Enter its address in the app or set `LISTEN_TOGETHER_SERVER` at build time.
- **AutoMix** works with built-in analysis. Additional models are available in the app.
- [Addon renewal](ADDON_REFRESH.md) uses a renewal link you supply. Availability depends on the provider.

</details>

## Build from source

Use an Apple Silicon Mac with Xcode 27 and its command line tools, XcodeGen, JDK 21, Rust via rustup, and CMake. The [iOS release workflow](.github/workflows/release.yml) documents the packaging environment.

```sh
git clone https://github.com/flyingsquirrel0419/BitChord.git
cd BitChord
rustup target add aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
./scripts/build-native-core.sh
./scripts/build-shared-framework.sh
(cd AppleApp && xcodegen generate --spec project.yml)
open AppleApp/BitChord.xcodeproj
```

In Xcode, select the **BitChord** scheme and your iPhone, iPad, or Apple Silicon simulator. For a device build, configure your Apple Developer Team and the required App Group for both the app and widget under **Signing & Capabilities**. The shared-framework script builds Debug by default; use `CONFIG=release ./scripts/build-shared-framework.sh` for Release. Rebuild the relevant framework after changing `shared/` or `native-core/`.

See the [release guide](APPLE_RELEASES.md) for packaging and publishing an iOS build.

## Contributing

[Report a bug or suggest a feature](https://github.com/flyingsquirrel0419/BitChord/issues) · [Open a pull request](https://github.com/flyingsquirrel0419/BitChord/compare)

For playback issues, include the steps to reproduce, device model, OS version, BitChord version and build, and audio output in use. **Diagnostic Reports** in Settings can help narrow down a playback problem. Review the report before sharing it.

## Credits

This project builds on the [Apple port by Martin BAGUMA](https://github.com/bagumamartin/BitChord). The [iPhone and iPad screenshots](artwork/Sources.md) come from the project’s Apple cover artwork.

Derived from [BitChord](https://github.com/kushagrasinghx/BitChord), Copyright © Kushagra Singh and BitChord contributors, licensed under GPLv3. The Apple-platform port and additions are Copyright © 2026 Martin BAGUMA, also under GPLv3. Thanks to everyone who has contributed to these projects and this edition.

The original Android reference revision is [`fe198ac`](https://github.com/kushagrasinghx/BitChord/tree/fe198ac0bde052f8b84cfd84b1d271f8f1fcc7b2); see its [maintainers and contributors](https://github.com/kushagrasinghx/BitChord/blob/fe198ac/MAINTAINERS.md). YouTube stream extraction uses [InnerTubeX](https://github.com/MetrolistGroup/innertubex), vendored at revision `a6ca8cb76e9c347d4f21824ca9f19b9db2e5aebd` with its license and notices. Some analyzer code was ported from [Orchard](https://github.com/SFG5453/Orchard) by SFG545 through BitChord's Android implementation, and retains its AGPLv3-or-later terms. The audio clarity contour credits [LastWave-native](https://github.com/Clash-Projects/LastWave-native); the Apple-like lyrics animation credits [binimum/am-lyrics](https://github.com/binimum/am-lyrics).

## License and legal notice

BitChord is an independent, unofficial client. It is not affiliated with or endorsed by YouTube or Google.

BitChord is licensed under the [GNU General Public License v3.0](LICENSE). Some files and dependencies have additional or separate terms; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), [LICENSES](LICENSES/), [audio licenses](AppleApp/Resources/AudioLicenses/), and source headers. Open-source licenses are also available in the app's Settings. Release source is available at each release's tagged commit.

BitChord does not operate a hosted music catalog or grant rights to content. You are responsible for complying with applicable copyright law and the terms of the services you choose to access. Service availability and advertising behavior may change. The software is provided without warranty; see the license for its full terms and limitations.
