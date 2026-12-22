<div align="center">
  <strong>한국어</strong> · <a href="README.md">English</a> · <a href="README.es.md">Español</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a>
</div>

<div align="center">

<img src="artwork/readme/icon.png" width="88" alt="">

# BitChord

**iPhone·iPad용 오픈소스 YouTube Music 클라이언트**

YouTube Music을 검색하고 둘러보고 재생하세요. 다운로드한 곡, 로컬 파일, WebDAV 보관함도 한 앱에서 들을 수 있어요.

[![iOS 및 iPadOS 18 이상](https://img.shields.io/badge/iOS_%26_iPadOS-18%2B-30363D?style=flat-square&logo=apple)](#설치)
[![GPL v3](https://img.shields.io/badge/License-GPLv3-30363D?style=flat-square)](LICENSE)

<a href="https://github.com/flyingsquirrel0419/BitChord/releases/latest"><img src="artwork/readme/download-ios.svg" width="195" alt="iPhone·iPad용 BitChord 다운로드"></a>

[**주요 기능**](#주요-기능) · [설치](#설치) · [직접 빌드하기](#직접-빌드하기) · [문서](docs/README.md)

<a href="artwork/readme/iphone-listen-now.jpg"><img src="artwork/readme/iphone-listen-now.jpg" width="31%" alt="최근 재생 목록과 미니 플레이어가 보이는 iPhone 홈 화면"></a>&nbsp;&nbsp;<a href="artwork/readme/iphone-explore.jpg"><img src="artwork/readme/iphone-explore.jpg" width="31%" alt="분위기와 장르 카드가 보이는 iPhone 탐색 화면"></a>

<sub>iPhone 실기기 화면 · 홈과 탐색</sub>

</div>

<a id="features"></a>
<a id="재생-방식"></a>

## 주요 기능

### 음악과 보관함

- **YouTube Music** 검색·탐색·재생. Google 계정은 선택적으로 연결할 수 있어요.
- **오프라인 다운로드**, 로컬 음악 파일, WebDAV 보관함을 지원해요.
- 가사 제공처의 시간 정보가 있으면 **동기화 가사**를 볼 수 있어요.

### 재생과 연동

- Gapless, Crossfade, 선택 기능인 **AutoMix**를 지원해요. [재생 모드 가이드](docs/PLAYBACK.md)
- **Audio Pipeline**에서 음원 형식과 출력 경로를 확인하세요. 무손실 재생에는 호환 음원이 필요해요.
- 시스템 재생 제어와 Last.fm·ListenBrainz 감상 기록 연동을 지원해요.

<a id="download"></a>


## 설치

사이드로더에서 **소스 → 소스 추가**를 열고 아래 주소 중 하나만 등록하세요. 두 주소 모두 정식 버전을 제공해요. 업데이트할 때는 기존 서명 ID를 유지하세요.

| 앱 | 소스 주소 |
| --- | --- |
| AltStore Classic · SideStore | `https://github.com/flyingsquirrel0419/BitChord/releases/latest/download/source.json` |
| FlareStore | `https://github.com/flyingsquirrel0419/BitChord/releases/latest/download/flarestore.json` |

1. [최신 릴리스](https://github.com/flyingsquirrel0419/BitChord/releases/latest)의 **Assets**에서 이름이 `-ios-unsigned.ipa`로 끝나는 파일을 받으세요. iOS 또는 iPadOS 18 이상이 필요합니다.
2. [AltStore](https://altstore.io), [SideStore](https://sidestore.io), [Sideloadly](https://sideloadly.io) 중 하나로 IPA에 서명하고 설치하세요. 기기에서 요청하면 개발자 프로필을 신뢰하도록 설정하세요.
3. BitChord를 열고 곡을 검색해 재생하세요. Google 로그인은 선택 사항이에요.

<details>
<summary>업데이트와 서명, iCloud 사용 안내</summary>

기기에 저장된 데이터를 유지하려면 기존 앱을 삭제하지 말고, 처음 설치할 때와 같은 서명 ID와 번들 ID로 새 IPA에 서명해 덮어 설치하세요. 서명 방식에 따라 주기적으로 갱신해야 할 수 있습니다. iCloud 기능을 사용하려면 서명 팀에 해당 권한이 있어야 합니다. 권한이 없으면 지원되는 설정을 기기에 저장합니다.

</details>

[재생 모드 가이드](docs/PLAYBACK.md) · [설치·재생 문제 해결](docs/TROUBLESHOOTING.md)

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

[버그 신고와 기능 제안](https://github.com/flyingsquirrel0419/BitChord/issues/new/choose) · [풀 리퀘스트 만들기](https://github.com/flyingsquirrel0419/BitChord/compare) · [기여 가이드](CONTRIBUTING.md) · [행동 강령](CODE_OF_CONDUCT.md)

재생 문제를 신고할 때는 재현 방법, 기기 모델, OS 버전, BitChord 버전과 빌드 번호, 사용한 오디오 출력 기기를 알려주세요. 설정의 **Diagnostic Reports**에서 진단 기록을 확인할 수 있습니다. 공유 전에는 보고서 내용을 검토해 주세요.

## 만든 사람들

이 저장소는 [Kushagra Singh과 기여자들의 BitChord](https://github.com/kushagrasinghx/BitChord)를 Apple 플랫폼으로 이식한 [Martin BAGUMA의 프로젝트](https://github.com/bagumamartin/BitChord)를 기반으로 합니다. iPhone 실기기 캡처와 iPad 목업은 [이미지 출처](artwork/Sources.md)를 참고하세요.

원본의 [고정 리비전](https://github.com/kushagrasinghx/BitChord/tree/fe198ac0bde052f8b84cfd84b1d271f8f1fcc7b2)과 [기여자 목록](https://github.com/kushagrasinghx/BitChord/blob/fe198ac/MAINTAINERS.md), InnerTubeX, Orchard, LastWave-native, am-lyrics의 기여 내용과 저작권 표기는 [영문 크레딧](README.md#credits)에서 확인할 수 있습니다.

## 라이선스와 이용 안내

BitChord는 YouTube 또는 Google과 제휴하거나 이들로부터 승인을 받지 않은 독립적인 비공식 클라이언트입니다.

[GNU GPL v3.0](LICENSE)을 따르며, 일부 파일과 의존성에는 별도 조건이 적용됩니다. [제3자 고지](THIRD_PARTY_NOTICES.md), [라이선스 모음](LICENSES/), [오디오 라이선스](AppleApp/Resources/AudioLicenses/), 각 소스 파일의 헤더를 확인하세요. 앱 설정에서도 오픈소스 라이선스를 볼 수 있습니다. 각 릴리스의 소스는 해당 태그에서 확인할 수 있습니다.

BitChord는 음악 카탈로그를 직접 운영하지 않으며 콘텐츠 사용 권한을 부여하지 않습니다. 이용자는 관련 저작권법과 사용하는 서비스의 약관을 준수해야 합니다. 서비스 제공 여부와 광고 동작은 달라질 수 있습니다. 소프트웨어는 보증 없이 제공되며 자세한 조건은 라이선스를 참조하세요.
