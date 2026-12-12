<div align="center">
  <a href="README.ko.md">한국어</a> · <a href="README.md">English</a> · <a href="README.es.md">Español</a> · <a href="README.zh-CN.md">简体中文</a> · <strong>日本語</strong>
</div>

<div align="center">

<img src="artwork/readme/icon.png" width="88" alt="">

# BitChord

**SwiftUI で開発し、独立してメンテナンスしている iPhone・iPad 向け音楽プレーヤー**

YouTube Music、端末内のファイル、WebDAV ライブラリの曲をひとつの再生キューにまとめられます。<br>
AutoMix で曲を自然につないだり、ライブアルバムを曲間の空白なしで楽しんだりできます。

[![最新版](https://img.shields.io/github/v/release/flyingsquirrel0419/BitChord?label=Download&color=F52652&style=flat-square)](https://github.com/flyingsquirrel0419/BitChord/releases/latest)
[![iOS・iPadOS 18 以降](https://img.shields.io/badge/iOS_%26_iPadOS-18%2B-30363D?style=flat-square&logo=apple)](#インストール)
[![GPL v3](https://img.shields.io/badge/License-GPLv3-30363D?style=flat-square)](LICENSE)

[**インストール**](#インストール)　·　[再生モード](#再生モード)　·　[ソースからビルド](#ソースからビルド) · [ドキュメント](docs/README.md)

<a href="artwork/readme/iphone-listen-now.jpg"><img src="artwork/readme/iphone-listen-now.jpg" width="39%" alt="最近再生した曲とミニプレーヤーが表示された iPhone のホーム画面"></a>&nbsp;&nbsp;<a href="artwork/readme/iphone-explore.jpg"><img src="artwork/readme/iphone-explore.jpg" width="39%" alt="気分やジャンルのカードが並ぶ iPhone の探索画面"></a>

[iPad 版の画面を見る](artwork/readme/ipad.webp)

</div>

<a id="download"></a>

## インストール

<a href="https://github.com/flyingsquirrel0419/BitChord/releases/latest"><img src="artwork/readme/download-ios.svg" alt="iPhone・iPad 版 BitChord をダウンロード" width="210"></a>

1. [最新版](https://github.com/flyingsquirrel0419/BitChord/releases/latest)の **Assets** から、名前が `-ios-unsigned.ipa` で終わるファイルをダウンロードします。iOS または iPadOS 18 以降が必要です。
2. [AltStore](https://altstore.io)、[SideStore](https://sidestore.io)、[Sideloadly](https://sideloadly.io) のいずれかで IPA に署名してインストールします。端末に案内が表示されたら、開発元のプロファイルを信頼してください。
3. 曲を検索して再生し、もう 1 曲をキューに追加します。「再生中」画面で **AutoMix** をオンにすると、最初の曲の終わりにミックスを聴けます。

<details>
<summary>アップデート、署名、iCloud</summary>

データを残すには、アプリを削除せず、同じ署名 ID で新しい IPA に署名して上書きインストールします。署名方法によっては定期的な更新が必要です。開発チームに iCloud の権限がない場合、対応する設定は端末に保存されます。

</details>

<a id="features"></a>

## 再生モード

| 聴き方 | 設定方法 |
| --- | --- |
| アルバムを途切れずに聴く | 再生設定で **AutoMix** をオフにし、**Crossfade** を **0 秒**にします。 |
| 一定の長さで曲を重ねる | **AutoMix** をオフにして **Crossfade** の長さを選びます。 |
| 曲に合わせてつなぐ | **AutoMix** をオンにすると、テンポ、拍、フレーズを分析し、曲をつなぐタイミングと方法を決めます。 |
| 曲順を調整して自然につなぐ | AutoMix と **Smart Sequencing** を併用します。シャッフルより優先され、手動で追加した曲の順番は維持されます。 |

### 音源から出力までを確認する

再生中に **Audio Pipeline** を開くと、音源のコーデックと、音源・出力機器のサンプルレートを確認できます。たとえば 48 kHz の録音を 44.1 kHz で出力する場合、どこで変換されるかがわかります。

設定した配信元にロスレス版がある場合、まず再生を始め、同じ録音だと確認できた時点で切り替えられます。実際の出力形式は機器によって異なります。

### ライブラリと歌詞

- **オフライン再生** — 曲をジャケットと一緒にダウンロードできます。端末や WebDAV のファイルも再生できます。
- **同期歌詞** — 配信元のタイミング情報に応じて、行ごと、または単語ごとに歌詞を追えます。
- **再生中** — ウィジェットやシステムのコントロールで操作できます。iOS 27 ではシステムの要求に応じてロック画面用のアニメーションアートワークを提供します。
- **再生履歴** — Last.fm や ListenBrainz に記録したり、Discord Rich Presence で再生中の曲を共有したりできます。

<details>
<summary>オプションのサービスと分析モデル</summary>

- **Listen Together** には対応サーバーが必要です。アプリでアドレスを入力するか、ビルド時に `LISTEN_TOGETHER_SERVER` を設定します。
- **AutoMix** には解析機能が内蔵されています。追加モデルはアプリでダウンロードできます。
- [アドオンの更新](ADDON_REFRESH.md)には更新用リンクを入力します。利用可否は提供元によって異なります。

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

[不具合の報告・機能の提案](https://github.com/flyingsquirrel0419/BitChord/issues/new/choose) · [プルリクエストを作成](https://github.com/flyingsquirrel0419/BitChord/compare) · [コントリビューションガイド](CONTRIBUTING.md)

再生に関する不具合は、再現手順、機種、OS バージョン、BitChord のバージョンとビルド番号、出力機器をお知らせください。設定の **Diagnostic Reports** を共有する際は、事前に内容をご確認ください。

## クレジット

本プロジェクトは [Kushagra Singh と貢献者による BitChord](https://github.com/kushagrasinghx/BitChord) を [Martin BAGUMA が Apple 向けに移植した版](https://github.com/bagumamartin/BitChord)を基にしています。[著作権表示とクレジット](README.md#credits)および[スクリーンショットの出典](artwork/Sources.md)をご覧ください。

## ライセンスと免責事項

BitChord は独立した非公式クライアントです。YouTube や Google との提携関係はなく、両社の公認を受けていません。

本プロジェクトは [GNU GPL v3.0](LICENSE) で配布されます。一部の項目には別の条件が適用されます。[第三者に関する表示](THIRD_PARTY_NOTICES.md)、[ライセンス一覧](LICENSES/)、[音声関連のライセンス](AppleApp/Resources/AudioLicenses/)、各ソースの冒頭をご確認ください。ライセンスは設定から、各版のソースは対応する Git タグから確認できます。

BitChord は音楽カタログを運営せず、コンテンツの利用権を付与しません。適用される著作権法と各サービスの利用規約を守ってください。提供状況や広告の表示は変わる場合があります。本ソフトウェアは無保証です。
