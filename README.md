<div align="center">

<img src="artwork/readme/icon.png" alt="BitChord icon" width="120">

# BitChord

**Your music, on your iPhone.**

An open-source music client for iPhone and iPad, built with SwiftUI.
Browse YouTube Music, play your own library, and make every track yours.

[![Latest release](https://img.shields.io/github/v/release/flyingsquirrel0419/BitChord?style=for-the-badge&color=E8743B)](https://github.com/flyingsquirrel0419/BitChord/releases/latest)
[![iOS 18+](https://img.shields.io/badge/iOS-18%2B-111111?style=for-the-badge&logo=apple&logoColor=white)](#download)
[![License](https://img.shields.io/badge/license-GPL--3.0-2F81F7?style=for-the-badge)](LICENSE)

**[Download](#download)** · **[Features](#features)** · **[Install](#install)** · **[Build](#build-from-source)** · **[Contributing](#contributing)**

<a href="https://github.com/flyingsquirrel0419/BitChord/releases/latest"><img src="artwork/readme/download-ios.svg" alt="Download for iPhone and iPad" height="68"></a>

</div>

> BitChord is an independent, unofficial client. It is not affiliated with or endorsed by YouTube or Google.

## Features

- **Your music in one place** — browse and play YouTube Music, local files, WebDAV libraries, and configured music sources.
- **Make it sound yours** — equalizer, gapless playback, crossfade, and lossless playback when a configured source provides it.
- **Automix** — DJ-style transitions with tempo and beat analysis; optional models can enhance analysis.
- **Lyrics that follow along** — lyrics from multiple providers, with synced or word-synced display when available.
- **Listen offline** — download tracks and keep their artwork on your device.
- **Stay connected** — Last.fm and ListenBrainz scrobbling, and Listen Together with a compatible server you provide.
- **Made for iOS** — a SwiftUI interface with widgets and an adaptive layout for iPad.

Availability depends on the source, external service, audio route, and optional models you use.

## Download

Get the latest **unsigned IPA** from [GitHub Releases](https://github.com/flyingsquirrel0419/BitChord/releases/latest). BitChord requires **iOS or iPadOS 18 or later**.

## Install

1. Download the IPA from the [latest release](https://github.com/flyingsquirrel0419/BitChord/releases/latest).
2. Sign and install it with [AltStore](https://altstore.io), [SideStore](https://sidestore.io), or [Sideloadly](https://sideloadly.io), using your Apple account or developer team.
3. Trust the developer profile if iOS asks you to.

For updates, sign and install the new IPA over the existing app with the same identity. Keep the existing app installed to preserve its local data. Some signing setups require periodic renewal. iCloud features require a signing team with the appropriate capabilities; otherwise, supported settings use device storage.

## Build from source

The iOS build requires an Apple Silicon Mac with Xcode and Apple SDKs, XcodeGen, JDK 21, Rust and CMake. The release workflow selects Xcode 27. Install the command-line tools, then:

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

The pinned upstream submodule is for source comparison and attribution, not a build dependency. To inspect it locally, run `git submodule update --init --recursive`.

<details>
<summary>Optional services and models</summary>

- Listen Together requires a compatible server supplied in the app, or configured with `LISTEN_TOGETHER_SERVER`.
- Automix has built-in fallbacks; additional analysis models can be downloaded in the app.
- [Addon renewal](ADDON_REFRESH.md) uses a renewal link supplied by the listener. Addon availability depends on the provider.

</details>

## Contributing

Bug reports, ideas, and pull requests are welcome. Open an [issue](https://github.com/flyingsquirrel0419/BitChord/issues) or [pull request](https://github.com/flyingsquirrel0419/BitChord/pulls). For a bug report, include your device, iOS version, and BitChord version and build from Settings.

## Credits

Derived from [BitChord](https://github.com/kushagrasinghx/BitChord), Copyright © Kushagra Singh and BitChord contributors, licensed under GPLv3. The Apple-platform port and additions are Copyright © 2026 Martin BAGUMA, also under GPLv3. Thanks to everyone who has contributed to these projects and this fork.

The upstream source is pinned at [`fe198ac`](https://github.com/kushagrasinghx/BitChord/tree/fe198ac); see its [maintainers and contributors](https://github.com/kushagrasinghx/BitChord/blob/fe198ac/MAINTAINERS.md). YouTube stream extraction uses [InnerTubeX](https://github.com/MetrolistGroup/innertubex), vendored at revision `a6ca8cb76e9c347d4f21824ca9f19b9db2e5aebd` with its license and notices. Some analyzer code was ported from [Orchard](https://github.com/SFG5453/Orchard) by SFG545 through BitChord's Android implementation, and retains its AGPLv3-or-later terms. The audio clarity contour credits [LastWave-native](https://github.com/Clash-Projects/LastWave-native); the Apple-like lyrics animation credits [binimum/am-lyrics](https://github.com/binimum/am-lyrics).

## License and legal notice

BitChord is licensed under the [GNU General Public License v3.0](LICENSE). Some files and dependencies have additional or separate terms; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), `LICENSES/`, `AppleApp/Resources/AudioLicenses/`, and source headers. Open-source licenses are also available in the app's Settings. Release source is available at each release's tagged commit.

BitChord does not operate a hosted music catalog or grant rights to content. You are responsible for complying with applicable copyright law and the terms of the services you choose to access. Service availability and advertising behavior may change. The software is provided without warranty; see the license for its full terms and limitations.
