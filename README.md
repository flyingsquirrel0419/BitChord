<div align="center">
  <a href="README.ko.md">한국어</a> · <strong>English</strong> · <a href="README.es.md">Español</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a>
</div>

<div align="center">

<img src="artwork/readme/icon.png" width="88" alt="">

# BitChord

**Make the next track part of the mix.**

An open-source player for iPhone and iPad. Queue YouTube Music, local files, and WebDAV together, then let AutoMix find the transition.

[![iOS and iPadOS 18 or later](https://img.shields.io/badge/iOS_%26_iPadOS-18%2B-30363D?style=flat-square&logo=apple)](#install)
[![GPL v3](https://img.shields.io/badge/License-GPLv3-30363D?style=flat-square)](LICENSE)

<a href="https://github.com/flyingsquirrel0419/BitChord/releases/latest"><img src="artwork/readme/download-ios.svg" width="195" alt="Download BitChord for iPhone and iPad"></a>

[**Install**](#install) · [Listening modes](#listening-modes) · [Documentation](docs/README.md) · [Contribute](CONTRIBUTING.md)

<a href="artwork/readme/iphone-listen-now.jpg"><img src="artwork/readme/iphone-listen-now.jpg" width="31%" alt="iPhone Listen Now with recent tracks and the mini player"></a>&nbsp;&nbsp;<a href="artwork/readme/iphone-explore.jpg"><img src="artwork/readme/iphone-explore.jpg" width="31%" alt="iPhone Explore with mood and genre cards"></a>

<sub>Listen Now · Explore on iPhone</sub>

</div>

<a id="download"></a>

## Install

**Requires iOS or iPadOS 18 or later.** GitHub releases contain an unsigned IPA; sign it with your sideloading tool before installing. This repository independently maintains the iPhone and iPad builds.

1. On the [latest release](https://github.com/flyingsquirrel0419/BitChord/releases/latest), open **Assets** and download the file ending in `-ios-unsigned.ipa`.
2. Sign and install the IPA with [AltStore](https://altstore.io), [SideStore](https://sidestore.io), or [Sideloadly](https://sideloadly.io). Trust the developer profile if your device prompts you.
3. Open BitChord and try a track. To hear AutoMix, add a second track to the queue and enable **AutoMix** in **Now Playing**.

For release candidates, use [All releases](https://github.com/flyingsquirrel0419/BitChord/releases). If signing, updating, or playback fails, see [Troubleshooting](docs/TROUBLESHOOTING.md).

<details>
<summary>Updating, signing, and iCloud</summary>

To keep local data, leave BitChord installed and use the same signing identity and installed bundle identifier when signing the new IPA, then install it over the previous build. Some signing methods require periodic renewal. iCloud features require a signing team with the appropriate capabilities. Otherwise, supported settings stay on the device.

</details>

<a id="features"></a>

## Listening modes

Same queue, three ways to play. Gapless keeps an album intact, Crossfade uses the time you choose, and AutoMix adapts the blend to the tracks.

![Illustration of back-to-back tracks, a fixed overlap, and a beat-aware overlap](artwork/readme/playback-modes.svg)

| When you want to… | Try this |
| --- | --- |
| Hear a live album without pauses | Turn off **AutoMix** and set **Crossfade** to **0s** in playback settings. |
| Fade songs together for a fixed time | Leave **AutoMix** off and choose a **Crossfade** duration. |
| Match each transition to the music | Enable **AutoMix**. It analyzes tempo, beats, and phrases to choose when and how to blend the tracks. |
| Find a smoother order for a long queue | Turn on **Smart Sequencing** with AutoMix. It takes priority over shuffle and keeps manually queued tracks in order. |

See the [playback guide](docs/PLAYBACK.md) for what to test when a transition, quality indicator, or Lock Screen control behaves unexpectedly.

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

See the [build guide](docs/BUILD.md) for toolchain setup, framework builds, and device signing. Use the [release guide](APPLE_RELEASES.md) to package an unsigned IPA.

## Contributing

[Report a bug or suggest an improvement](https://github.com/flyingsquirrel0419/BitChord/issues/new/choose) · [Contributing guide](CONTRIBUTING.md) · [Security reporting](SECURITY.md)

For playback reports, include the BitChord build number, source, output route, and the shortest sequence that reproduces it. Review diagnostic reports before sharing and remove private URLs or credentials.

## Credits

This project builds on the [Apple port by Martin BAGUMA](https://github.com/bagumamartin/BitChord). See [artwork sources](artwork/Sources.md) for the iPhone captures and the iPad mockup.

Derived from [BitChord](https://github.com/kushagrasinghx/BitChord), Copyright © Kushagra Singh and BitChord contributors, licensed under GPLv3. The Apple-platform port and additions are Copyright © 2026 Martin BAGUMA, also under GPLv3. Thanks to everyone who has contributed to these projects and this edition.

The original Android reference revision is [`fe198ac`](https://github.com/kushagrasinghx/BitChord/tree/fe198ac0bde052f8b84cfd84b1d271f8f1fcc7b2); see its [maintainers and contributors](https://github.com/kushagrasinghx/BitChord/blob/fe198ac/MAINTAINERS.md). YouTube stream extraction uses [InnerTubeX](https://github.com/MetrolistGroup/innertubex), vendored at revision `a6ca8cb76e9c347d4f21824ca9f19b9db2e5aebd` with its license and notices. Some analyzer code was ported from [Orchard](https://github.com/SFG5453/Orchard) by SFG545 through BitChord's Android implementation, and retains its AGPLv3-or-later terms. The audio clarity contour credits [LastWave-native](https://github.com/Clash-Projects/LastWave-native); the Apple-like lyrics animation credits [binimum/am-lyrics](https://github.com/binimum/am-lyrics).

## License and legal notice

BitChord is an independent, unofficial client. It is not affiliated with or endorsed by YouTube or Google.

BitChord is licensed under the [GNU General Public License v3.0](LICENSE). Some files and dependencies have additional or separate terms; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), [LICENSES](LICENSES/), [audio licenses](AppleApp/Resources/AudioLicenses/), and source headers. Open-source licenses are also available in the app's Settings. Release source is available at each release's tagged commit.

BitChord does not operate a hosted music catalog or grant rights to content. You are responsible for complying with applicable copyright law and the terms of the services you choose to access. Service availability and advertising behavior may change. The software is provided without warranty; see the license for its full terms and limitations.
