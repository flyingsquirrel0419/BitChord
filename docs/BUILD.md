# Build BitChord for iPhone and iPad

[Documentation](README.md) · [Contributing](../CONTRIBUTING.md)

## Requirements and first build

Use an Apple Silicon Mac with Xcode 27 and its command line tools, XcodeGen, JDK 21, Rust via rustup, and CMake. The [iOS release workflow](../.github/workflows/release.yml) documents the packaging environment.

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

See the [release guide](../APPLE_RELEASES.md) for packaging and publishing an iOS build.

## Optional Google Drive backups on iOS

Enable the [Drive API](https://developers.google.com/workspace/drive/api/guides/appdata) in your own Google Cloud project. Configure the consent screen and test users, then create an [iOS OAuth client](https://developers.google.com/identity/sign-in/ios/start-integrating) for the bundle ID you sign. In the BitChord app target set `GOOGLE_IOS_CLIENT_PREFIX` to the part of your public client ID before `.apps.googleusercontent.com`. You can also pass this setting to xcodebuild. The project derives both `GIDClientID` and the reversed callback scheme. Leave the placeholder unchanged to disable Drive. Never add a client secret or a service account.

In **Settings → Your Data & Backup → Google Drive**, sign in and check the displayed account. Google Sign-In requests only `drive.appdata` for Drive. Back Up writes one private iOS snapshot of supported preferences and listening history. Restore verifies its size, checksum and format before replacing local history and applying included settings. Sign Out leaves the remote backup intact. Files keeps its separate daily folder schedule and uses Import Data for recovery.

Run `bash scripts/check-drive-backup.sh` for the offline checks. On device, also test cancellation, declined access, a second backup, account switching, restore after relaunch and the existing Files bookmark.

## Verify a change

For focused test commands and the distinction between a build and an on-device check, see [Contributing](../CONTRIBUTING.md#verify-your-changes).
