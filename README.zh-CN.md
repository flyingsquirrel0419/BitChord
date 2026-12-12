<div align="center">
  <a href="README.ko.md">한국어</a> · <a href="README.md">English</a> · <a href="README.es.md">Español</a> · <strong>简体中文</strong> · <a href="README.ja.md">日本語</a>
</div>

<div align="center">

<img src="artwork/readme/icon.png" width="88" alt="">

# BitChord

**独立维护的 iPhone 和 iPad 音乐播放器，采用 SwiftUI 开发**

将 YouTube Music、本地文件和 WebDAV 音乐库中的歌曲加入同一个播放队列。<br>
用 AutoMix 自然衔接歌曲，或无缝播放整张现场专辑。

[![最新版本](https://img.shields.io/github/v/release/flyingsquirrel0419/BitChord?label=Download&color=F52652&style=flat-square)](https://github.com/flyingsquirrel0419/BitChord/releases/latest)
[![iOS 和 iPadOS 18 或更高版本](https://img.shields.io/badge/iOS_%26_iPadOS-18%2B-30363D?style=flat-square&logo=apple)](#安装)
[![GPL v3](https://img.shields.io/badge/License-GPLv3-30363D?style=flat-square)](LICENSE)

[**安装**](#安装)　·　[播放方式](#播放方式)　·　[从源码构建](#从源码构建) · [文档](docs/README.md)

<a href="artwork/readme/iphone-listen-now.jpg"><img src="artwork/readme/iphone-listen-now.jpg" width="39%" alt="iPhone 首页中的最近播放和迷你播放器"></a>&nbsp;&nbsp;<a href="artwork/readme/iphone-explore.jpg"><img src="artwork/readme/iphone-explore.jpg" width="39%" alt="iPhone 探索页面中的心情和流派卡片"></a>

[查看 iPad 界面](artwork/readme/ipad.webp)

</div>

<a id="download"></a>

## 安装

<a href="https://github.com/flyingsquirrel0419/BitChord/releases/latest"><img src="artwork/readme/download-ios.svg" alt="下载适用于 iPhone 和 iPad 的 BitChord" width="210"></a>

1. 在[最新版本](https://github.com/flyingsquirrel0419/BitChord/releases/latest)的 **Assets** 中下载以 `-ios-unsigned.ipa` 结尾的文件。需要 iOS 或 iPadOS 18 及以上版本。
2. 使用 [AltStore](https://altstore.io)、[SideStore](https://sidestore.io) 或 [Sideloadly](https://sideloadly.io) 签名并安装 IPA。如设备提示，请信任开发者描述文件。
3. 搜索并播放一首歌，再将另一首加入队列。在“正在播放”中开启 **AutoMix**，听听第一首歌接近结尾时的过渡效果。

<details>
<summary>更新、签名与 iCloud</summary>

为保留本地数据，请使用相同的签名身份覆盖安装新版 IPA。部分签名方式需要定期续签。iCloud 功能需要开发团队具备相应权限，否则支持本地存储的设置会保存在设备上。

</details>

<a id="features"></a>

## 播放方式

| 想要的效果 | 设置方法 |
| --- | --- |
| 无缝播放专辑 | 在播放设置中关闭 **AutoMix**，将 **Crossfade** 设为 **0 秒**。 |
| 固定淡入淡出时长 | 关闭 **AutoMix**，选择 **Crossfade** 的时长。 |
| 根据歌曲自动过渡 | 开启 **AutoMix**，根据速度、节拍和乐句选择过渡时机和方式。 |
| 优化播放顺序 | 同时开启 AutoMix 和 **Smart Sequencing**。智能排序优先于随机播放，并保留手动加入队列的歌曲顺序。 |

### 从音源到输出设备

播放时打开 **Audio Pipeline**，查看音源编码格式，并比较音源和输出设备的采样率。例如，播放 48 kHz 的录音而输出为 44.1 kHz 时，面板会显示在哪一步进行了转换。

如果配置的音源提供无损版本，BitChord 可以先播放现有版本，确认是同一录音后再切换。实际输出格式取决于设备。

### 音乐库与歌词

- **离线收听** — 下载歌曲及封面。也可以播放设备或 WebDAV 音乐库中的文件。
- **同步歌词** — 根据歌词提供方的时间信息，逐行或逐词跟唱。
- **正在播放** — 通过小组件和系统控件控制播放。在 iOS 27 上，BitChord 可应系统请求提供锁屏动态封面。
- **收听记录** — 将播放记录同步至 Last.fm 或 ListenBrainz，通过 Discord Rich Presence 分享正在听的歌曲。

<details>
<summary>可选服务与分析模型</summary>

- **Listen Together** 需要兼容的服务器。可在应用中输入地址，或在构建时设置 `LISTEN_TOGETHER_SERVER`。
- **AutoMix** 内置分析功能，也可在应用中下载额外模型。
- [续订插件](ADDON_REFRESH.md)需要自行提供续订链接。能否使用取决于提供方。

</details>

## 从源码构建

请在 Apple 芯片 Mac 上安装 Xcode 27 及其命令行工具、XcodeGen、JDK 21、Rust（通过 rustup 安装）和 CMake。打包环境见 [iOS 发布工作流](.github/workflows/release.yml)。

```sh
git clone https://github.com/flyingsquirrel0419/BitChord.git
cd BitChord
rustup target add aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
./scripts/build-native-core.sh
./scripts/build-shared-framework.sh
(cd AppleApp && xcodegen generate --spec project.yml)
open AppleApp/BitChord.xcodeproj
```

在 Xcode 中选择 **BitChord** 方案和 iPhone、iPad 或 Apple 芯片模拟器。使用真机时，请在应用和小组件的 **Signing & Capabilities** 中分别配置开发团队和 App Group。

共享框架默认使用 Debug 配置。构建 Release 版本时运行 `CONFIG=release ./scripts/build-shared-framework.sh`。修改 `shared/` 或 `native-core/` 后需重新构建对应框架。详见[发布指南](APPLE_RELEASES.md)。

## 参与贡献

[报告问题或提出建议](https://github.com/flyingsquirrel0419/BitChord/issues/new/choose) · [创建拉取请求](https://github.com/flyingsquirrel0419/BitChord/compare) · [贡献指南](CONTRIBUTING.md)

如遇播放问题，请提供复现步骤、设备型号、系统版本、BitChord 版本和构建号以及音频输出设备。分享设置中的 **Diagnostic Reports** 之前，请先检查报告内容。

## 致谢

本项目基于 [Martin BAGUMA 的 Apple 移植版](https://github.com/bagumamartin/BitChord)，原作为 [Kushagra Singh 及贡献者开发的 BitChord](https://github.com/kushagrasinghx/BitChord)。参见[完整署名与版权声明](README.md#credits)和[截图来源](artwork/Sources.md)。

## 许可与法律声明

BitChord 是独立开发的非官方客户端，与 YouTube 或 Google 没有关联，也未获其背书。

本项目采用 [GNU GPL v3.0](LICENSE)。部分组件另有条款，详见[第三方声明](THIRD_PARTY_NOTICES.md)、[许可证目录](LICENSES/)、[音频许可证](AppleApp/Resources/AudioLicenses/)及源文件头部。也可在设置中查看开源许可证，各版本源码见相应的 Git 标签。

BitChord 不托管音乐目录，也不授予内容使用权。请遵守适用的版权法和各服务条款。服务可用性和广告形式可能变化。本软件不提供担保。
