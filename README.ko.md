<div align="center">
  <strong>한국어</strong> · <a href="README.md">English</a> · <a href="README.es.md">Español</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a>
</div>

<div align="center">

<img src="artwork/readme/icon.png" width="88" alt="">

# BitChord

**독립 프로젝트로 개발하는 iPhone·iPad용 SwiftUI 음악 플레이어**

YouTube Music, 기기 안의 음악 파일, WebDAV 보관함을 하나의 재생 대기열에 담으세요.<br>
AutoMix로 곡을 자연스럽게 잇거나 라이브 앨범을 끊김 없이 들을 수 있습니다.

[![최신 버전](https://img.shields.io/github/v/release/flyingsquirrel0419/BitChord?label=Download&color=F52652&style=flat-square)](https://github.com/flyingsquirrel0419/BitChord/releases/latest)
[![iOS 및 iPadOS 18 이상](https://img.shields.io/badge/iOS_%26_iPadOS-18%2B-30363D?style=flat-square&logo=apple)](#설치)
[![GPL v3](https://img.shields.io/badge/License-GPLv3-30363D?style=flat-square)](LICENSE)

[**설치**](#설치)　·　[재생 방식](#재생-방식)　·　[직접 빌드하기](#직접-빌드하기) · [문서](docs/README.md)

<a href="artwork/readme/iphone-listen-now.jpg"><img src="artwork/readme/iphone-listen-now.jpg" width="39%" alt="최근 재생 목록과 미니 플레이어가 보이는 iPhone 홈 화면"></a>&nbsp;&nbsp;<a href="artwork/readme/iphone-explore.jpg"><img src="artwork/readme/iphone-explore.jpg" width="39%" alt="분위기와 장르 카드가 보이는 iPhone 탐색 화면"></a>

[iPad 화면 보기](artwork/readme/ipad.webp)

</div>

## 설치

<a href="https://github.com/flyingsquirrel0419/BitChord/releases/latest"><img src="artwork/readme/download-ios.svg" alt="iPhone·iPad용 BitChord 다운로드" width="210"></a>

1. [최신 릴리스](https://github.com/flyingsquirrel0419/BitChord/releases/latest)의 **Assets**에서 이름이 `-ios-unsigned.ipa`로 끝나는 파일을 받으세요. iOS 또는 iPadOS 18 이상이 필요합니다.
2. [AltStore](https://altstore.io), [SideStore](https://sidestore.io), [Sideloadly](https://sideloadly.io) 중 하나로 IPA에 서명하고 설치하세요. 기기에서 요청하면 개발자 프로필을 신뢰하도록 설정하세요.
3. 곡을 검색해 재생하고 대기열에 한 곡을 더 추가하세요. **지금 재생 중** 화면에서 **AutoMix**를 켜면 첫 곡이 끝날 무렵 두 곡이 어떻게 이어지는지 들을 수 있습니다.

<details>
<summary>업데이트와 서명, iCloud 사용 안내</summary>

기기에 저장된 데이터를 유지하려면 기존 앱을 삭제하지 말고, 처음 설치할 때와 같은 서명 ID와 번들 ID로 새 IPA에 서명해 덮어 설치하세요. 서명 방식에 따라 주기적으로 갱신해야 할 수 있습니다. iCloud 기능을 사용하려면 서명 팀에 해당 권한이 있어야 합니다. 권한이 없으면 지원되는 설정을 기기에 저장합니다.

</details>

[재생 모드 가이드](docs/PLAYBACK.md) · [설치·재생 문제 해결](docs/TROUBLESHOOTING.md)

## 재생 방식

| 이렇게 듣고 싶다면 | 이렇게 설정하세요 |
| --- | --- |
| 라이브 앨범을 곡 사이 공백 없이 듣기 | 재생 설정에서 **AutoMix**를 끄고 **Crossfade**를 **0초**로 맞추세요. |
| 매번 같은 시간 동안 두 곡 겹치기 | **AutoMix**를 끈 상태에서 **Crossfade** 시간을 정하세요. |
| 곡마다 다른 타이밍에 전환하기 | **AutoMix**를 켜세요. 템포와 박자, 악구를 분석해 전환 시점과 방식을 정합니다. |
| 곡이 자연스럽게 이어지도록 순서 조정하기 | AutoMix와 **Smart Sequencing**을 함께 켜세요. 셔플보다 우선하며 직접 대기열에 추가한 곡의 순서는 유지합니다. |

### 음원부터 출력까지 확인하기

재생 중 **Audio Pipeline**을 열면 음원의 코덱과 샘플레이트, 출력 기기의 샘플레이트를 확인할 수 있습니다. 예를 들어 48kHz 음원을 44.1kHz로 출력할 때 어느 단계에서 변환하는지 보여줍니다.

설정한 음원 서비스에서 무손실 버전을 찾으면 먼저 재생을 시작한 뒤 같은 녹음인지 확인하고 전환할 수 있습니다. 실제 출력 형식은 연결한 기기에 따라 달라집니다.

### 보관함과 가사

- **오프라인 재생** — 앨범 커버와 함께 곡을 내려받거나 기기와 WebDAV에 있는 파일을 재생하세요.
- **동기화 가사** — 가사 제공처의 시간 정보에 따라 현재 줄이나 단어를 따라갈 수 있습니다.
- **시스템 연동** — 위젯과 시스템 제어기로 재생을 조작하세요. iOS 27에서는 시스템 요청에 따라 움직이는 잠금화면 커버도 제공합니다.
- **감상 기록과 공유** — Last.fm이나 ListenBrainz에 재생 기록을 남기고 Discord Rich Presence로 듣고 있는 곡을 공유할 수 있습니다.

<details>
<summary>선택 기능과 분석 모델</summary>

- **Listen Together**를 사용하려면 호환 서버 주소를 앱에서 입력하거나 빌드할 때 `LISTEN_TOGETHER_SERVER`로 지정하세요.
- **AutoMix**는 내장 분석 기능으로 작동합니다. 앱에서 추가 모델을 받을 수 있습니다.
- [애드온 갱신](ADDON_REFRESH.md)에는 직접 입력한 갱신 링크를 사용합니다. 이용 가능 여부는 제공처에 따라 달라집니다.

</details>

## 직접 빌드하기

Apple Silicon Mac에서 Xcode 27과 명령줄 도구, XcodeGen, JDK 21, rustup으로 설치한 Rust, CMake를 준비하세요. 배포 환경은 [iOS 릴리스 워크플로](.github/workflows/release.yml)에서 확인할 수 있습니다.

```sh
git clone https://github.com/flyingsquirrel0419/BitChord.git
cd BitChord
rustup target add aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
./scripts/build-native-core.sh
./scripts/build-shared-framework.sh
(cd AppleApp && xcodegen generate --spec project.yml)
open AppleApp/BitChord.xcodeproj
```

Xcode에서 **BitChord** 스킴과 iPhone, iPad 또는 Apple Silicon 시뮬레이터를 선택하세요. 실기기에 설치하려면 앱과 위젯 양쪽의 **Signing & Capabilities**에서 개발 팀과 App Group을 설정하세요.

공유 프레임워크는 기본적으로 Debug로 빌드합니다. Release 빌드에는 `CONFIG=release ./scripts/build-shared-framework.sh`를 사용하세요. `shared/`나 `native-core/`를 수정했다면 해당 프레임워크를 다시 빌드하세요.

이 프로젝트는 iOS 빌드와 배포를 독립적으로 관리합니다. 패키징과 배포 절차는 [릴리스 가이드](APPLE_RELEASES.md)를 참고하세요.

## 기여하기

[버그 신고와 기능 제안](https://github.com/flyingsquirrel0419/BitChord/issues/new/choose) · [풀 리퀘스트 만들기](https://github.com/flyingsquirrel0419/BitChord/compare) · [기여 가이드](CONTRIBUTING.md)

재생 문제를 신고할 때는 재현 방법, 기기 모델, OS 버전, BitChord 버전과 빌드 번호, 사용한 오디오 출력 기기를 알려주세요. 설정의 **Diagnostic Reports**에서 진단 기록을 확인할 수 있습니다. 공유 전에는 보고서 내용을 검토해 주세요.

## 만든 사람들

이 저장소는 [Kushagra Singh과 기여자들의 BitChord](https://github.com/kushagrasinghx/BitChord)를 Apple 플랫폼으로 이식한 [Martin BAGUMA의 프로젝트](https://github.com/bagumamartin/BitChord)를 기반으로 합니다. iPhone 실기기 캡처와 iPad 목업은 [이미지 출처](artwork/Sources.md)를 참고하세요.

원본의 [고정 리비전](https://github.com/kushagrasinghx/BitChord/tree/fe198ac0bde052f8b84cfd84b1d271f8f1fcc7b2)과 [기여자 목록](https://github.com/kushagrasinghx/BitChord/blob/fe198ac/MAINTAINERS.md), InnerTubeX, Orchard, LastWave-native, am-lyrics의 기여 내용과 저작권 표기는 [영문 크레딧](README.md#credits)에서 확인할 수 있습니다.

## 라이선스와 이용 안내

BitChord는 YouTube 또는 Google과 제휴하거나 이들로부터 승인을 받지 않은 독립적인 비공식 클라이언트입니다.

[GNU GPL v3.0](LICENSE)을 따르며, 일부 파일과 의존성에는 별도 조건이 적용됩니다. [제3자 고지](THIRD_PARTY_NOTICES.md), [라이선스 모음](LICENSES/), [오디오 라이선스](AppleApp/Resources/AudioLicenses/), 각 소스 파일의 헤더를 확인하세요. 앱 설정에서도 오픈소스 라이선스를 볼 수 있습니다. 각 릴리스의 소스는 해당 태그에서 확인할 수 있습니다.

BitChord는 음악 카탈로그를 직접 운영하지 않으며 콘텐츠 사용 권한을 부여하지 않습니다. 이용자는 관련 저작권법과 사용하는 서비스의 약관을 준수해야 합니다. 서비스 제공 여부와 광고 동작은 달라질 수 있습니다. 소프트웨어는 보증 없이 제공되며 자세한 조건은 라이선스를 참조하세요.
