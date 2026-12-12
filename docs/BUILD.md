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

## Verify a change

For focused test commands and the distinction between a build and an on-device check, see [Contributing](../CONTRIBUTING.md#verify-your-changes).
