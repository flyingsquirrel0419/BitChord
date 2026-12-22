<div align="center">
  <a href="README.ko.md">한국어</a> · <a href="README.md">English</a> · <a href="README.es.md">Español</a> · <a href="README.zh-CN.md">简体中文</a> · <strong>日本語</strong>
</div>

<div align="center">

<img src="artwork/readme/icon.png" width="88" alt="">

# BitChord

**iPhone・iPad 向けのオープンソース YouTube Music クライアント**

YouTube Music の検索・探索・再生に対応。ダウンロードした曲、ローカルファイル、WebDAV ライブラリも同じアプリで聴けます。

[![iOS・iPadOS 18 以降](https://img.shields.io/badge/iOS_%26_iPadOS-18%2B-30363D?style=flat-square&logo=apple)](#インストール)
[![GPL v3](https://img.shields.io/badge/License-GPLv3-30363D?style=flat-square)](LICENSE)

<a href="https://github.com/flyingsquirrel0419/BitChord/releases/latest"><img src="artwork/readme/download-ios.svg" width="195" alt="iPhone・iPad 向け BitChord をダウンロード"></a>

[**主な機能**](#主な機能) · [インストール](#インストール) · [ソースからビルド](#ソースからビルド) · [ドキュメント](docs/README.md)

<a href="artwork/readme/iphone-listen-now.jpg"><img src="artwork/readme/iphone-listen-now.jpg" width="31%" alt="最近再生した曲とミニプレーヤーが表示された iPhone のホーム画面"></a>&nbsp;&nbsp;<a href="artwork/readme/iphone-explore.jpg"><img src="artwork/readme/iphone-explore.jpg" width="31%" alt="気分やジャンルのカードが並ぶ iPhone の探索画面"></a>

<sub>iPhone のホーム画面と探索画面</sub>

</div>

<a id="features"></a>
<a id="再生モード"></a>

## 主な機能

### 音楽とライブラリ

- **YouTube Music** の検索、探索、再生。Google へのログインは任意です。
- **オフラインダウンロード**、ローカルファイル、WebDAV ライブラリに対応。
- 提供元にタイミング情報がある場合は**同期歌詞**を表示。

### 再生と連携

- ギャップレス、クロスフェード、オプションの **AutoMix** に対応。[再生モード](docs/PLAYBACK.md)
- **Audio Pipeline** で音源形式と出力経路を確認できます。ロスレス再生には対応する音源が必要です。
- システムの再生コントロールと Last.fm・ListenBrainz への再生履歴の送信。

<a id="download"></a>


## インストール

1. [最新版](https://github.com/flyingsquirrel0419/BitChord/releases/latest)の **Assets** から、名前が `-ios-unsigned.ipa` で終わるファイルをダウンロードします。iOS または iPadOS 18 以降が必要です。
2. [AltStore](https://altstore.io)、[SideStore](https://sidestore.io)、[Sideloadly](https://sideloadly.io) のいずれかで IPA に署名してインストールします。端末に案内が表示されたら、開発元のプロファイルを信頼してください。
3. BitChord を開き、曲を検索して再生します。Google へのログインは任意です。

<details>
<summary>アップデート、署名、iCloud</summary>

データを残すには、アプリを削除せず、同じ署名 ID で新しい IPA に署名して上書きインストールします。署名方法によっては定期的な更新が必要です。開発チームに iCloud の権限がない場合、対応する設定は端末に保存されます。

</details>

## ソースからビルド

Apple シリコン搭載 Mac に Xcode 27 とコマンドラインツール、XcodeGen、JDK 21、Rust（rustup 経由）、CMake をインストールします。環境の詳細は [iOS リリースワークフロー](.github/workflows/release.yml)を参照してください。

```sh
git clone https://github.com/flyingsquirrel0419/BitChord.git
cd BitChord
rustup target add aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
./scripts/build-native-core.sh
./scripts/build-shared-framework.sh
(cd AppleApp && xcodegen generate --spec project.yml)
open AppleApp/BitChord.xcodeproj
```

Xcode で **BitChord** スキームと iPhone、iPad、または Apple シリコンのシミュレータを選びます。実機では、アプリとウィジェット両方の **Signing & Capabilities** で開発チームと App Group を設定します。

共有フレームワークの標準設定は Debug です。Release では `CONFIG=release ./scripts/build-shared-framework.sh` を実行します。`shared/` または `native-core/` を変更したら、該当するフレームワークを再ビルドしてください。詳しくは[リリースガイド](APPLE_RELEASES.md)をご覧ください。

## 開発への参加

[不具合の報告・機能の提案](https://github.com/flyingsquirrel0419/BitChord/issues/new/choose) · [プルリクエストを作成](https://github.com/flyingsquirrel0419/BitChord/compare) · [コントリビューションガイド](CONTRIBUTING.md) · [行動規範](CODE_OF_CONDUCT.md)

再生に関する不具合は、再現手順、機種、OS バージョン、BitChord のバージョンとビルド番号、出力機器をお知らせください。設定の **Diagnostic Reports** を共有する際は、事前に内容をご確認ください。

## クレジット

本プロジェクトは [Kushagra Singh と貢献者による BitChord](https://github.com/kushagrasinghx/BitChord) を [Martin BAGUMA が Apple 向けに移植した版](https://github.com/bagumamartin/BitChord)を基にしています。[著作権表示とクレジット](README.md#credits)および[スクリーンショットの出典](artwork/Sources.md)をご覧ください。

## ライセンスと免責事項

BitChord は独立した非公式クライアントです。YouTube や Google との提携関係はなく、両社の公認を受けていません。

本プロジェクトは [GNU GPL v3.0](LICENSE) で配布されます。一部の項目には別の条件が適用されます。[第三者に関する表示](THIRD_PARTY_NOTICES.md)、[ライセンス一覧](LICENSES/)、[音声関連のライセンス](AppleApp/Resources/AudioLicenses/)、各ソースの冒頭をご確認ください。ライセンスは設定から、各版のソースは対応する Git タグから確認できます。

BitChord は音楽カタログを運営せず、コンテンツの利用権を付与しません。適用される著作権法と各サービスの利用規約を守ってください。提供状況や広告の表示は変わる場合があります。本ソフトウェアは無保証です。
