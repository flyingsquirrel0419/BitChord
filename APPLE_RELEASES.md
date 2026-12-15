# BitChord releases for iPhone and iPad

[Latest stable build](https://github.com/flyingsquirrel0419/BitChord/releases/latest) · [Release iOS workflow](https://github.com/flyingsquirrel0419/BitChord/actions/workflows/release.yml) · [Issue tracker](https://github.com/flyingsquirrel0419/BitChord/issues)

This project maintains its own version history, releases, and support channels in `flyingsquirrel0419/BitChord`. The [original projects](README.md#credits) are credited for their work. Optional AutoMix models still download from the Apple port’s release assets and are checked against [pinned hashes](AppleApp/Sources/PlaybackSession/AutomixModelStore.swift).

Build tools and signing setup are covered in [Build from source](docs/BUILD.md). Return to the [documentation index](docs/README.md) for user guides.

## Prepare a build

1. Set `MARKETING_VERSION` and increment `CURRENT_PROJECT_VERSION` in [AppleApp/project.yml](AppleApp/project.yml). Keep the app and widget on the same build number.
2. Write the user-facing changes in `release-notes/VERSION.md`, replacing VERSION with the marketing version. Commit the changes to the branch you intend to release.
3. Run [Release iOS](.github/workflows/release.yml) on that branch. Enter the marketing version without a leading `v`. The runner builds the native engine, shared framework and app with Xcode 27.

| Mode | Result |
| --- | --- |
| `build` | Workflow artifact only |
| `draft` | Unpublished GitHub release for review |
| `prerelease` | Public preview. Supply a preview number to reserve the stable tag for later, for example `v1.0.16-rc.5`. |
| `publish` | Public stable release tagged `vVERSION` |

## Verify the release

The [manifest generator](scripts/prepare-ios-release.py) reads the packaged IPA and checks its identifier, version, build and revision. Check that the release points to the intended commit and contains the unsigned IPA, `release.json`, `SHA256.txt` and `INSTALL.md`. In the download directory, run `shasum -a 256 -c SHA256.txt` before signing.

For a stable release, confirm that the latest release link resolves to the new tag. The [in-app updater](AppleApp/Sources/UI/UpdateChecker.swift) uses this repository’s release metadata. To test an upgrade, follow the [installation instructions](README.md#install) with the same signing identity and check that local data survives.

## Sideloading sources

The `publish` and `draft` modes attach [source.json](https://github.com/flyingsquirrel0419/BitChord/releases/latest/download/source.json) for AltStore-compatible readers and [flarestore.json](https://github.com/flyingsquirrel0419/BitChord/releases/latest/download/flarestore.json) for FlareStore. Both URLs follow GitHub’s latest stable release. Keep previews separate.

When manually promoting a build-only artifact, run the following in a checkout with the verified IPA in `build/release`. Set `VERSION` to the marketing version and `RELEASE_DATE` to the UTC publication date (YYYY-MM-DD). Attach both generated JSON files alongside the other four files.

```sh
python3 scripts/prepare-ios-release.py --version "$VERSION" --output-dir build/release \
  --stable-repository flyingsquirrel0419/BitChord --release-date "$RELEASE_DATE"
```

Verify that each subscription URL returns the new version and that the IPA size and SHA-256 match the version entry.

## Discord Social SDK builds

The base project works without the proprietary SDK. Its Discord login stays disabled. For an SDK-enabled iOS build, configure the public client for app `1582260861999906929` with the mobile redirect `discord-1582260861999906929:/authorize/callback` and enable Social SDK in the Discord developer portal. No client secret is used.

1. Download Discord Social SDK for C++ version 1.11.25595 from the portal. Keep the archive outside the checkout.
2. Run `scripts/install-discord-sdk.sh /path/to/DiscordSocialSdk-1.11.25595.zip`. The installer checks the pinned SHA-256 and copies only the release XCFramework into the ignored Frameworks directory.
3. Run `scripts/check-discord-cleanup.sh` and `scripts/check-discord-social.sh`. Generate the project with `(cd AppleApp && xcodegen generate --spec project-discord.yml)` after preparing the normal shared and native frameworks.
4. After packaging, run `python3 scripts/verify-discord-ipa.py path/to/file.ipa` to check the original BitChord scheme, Discord callback scheme and embedded SDK.

For GitHub Actions select `discord_sdk=true`. The installer reads the encrypted archive from draft release `internal-discord-sdk-1.11.25595` using the workflow token. Keep this draft unpublished. The installer verifies the encrypted asset, decrypts it with the Actions secret `DISCORD_SDK_1_11_25595_KEY`, verifies the original archive, and removes temporary files on exit. For an SDK upgrade, use a new draft asset, versioned key and both updated SHA-256 hashes. Never commit an SDK binary, signed URL or decryption key. Test OAuth on device before promoting a preview.
