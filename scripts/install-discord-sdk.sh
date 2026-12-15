#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
tmp=$(mktemp -d)
trap 'status=$?; rm -rf "$tmp"; exit "$status"' EXIT
archive=${1:-"$HOME/SDKs/Discord/DiscordSocialSdk-1.11.25595.zip"}
if [[ ! -f "$archive" ]]; then
    if [[ -z "${DISCORD_SDK_1_11_25595_KEY:-}" ]]; then
        echo "Supply the Discord Social SDK 1.11.25595 archive or configure the build key" >&2
        exit 1
    fi
    archive="$tmp/sdk.zip"
    # Repository writers can read this draft. Pin the ciphertext before decrypting.
    gh api -H 'Accept: application/octet-stream' \
        repos/flyingsquirrel0419/BitChord/releases/assets/883699384 > "$tmp/sdk.enc"
    encrypted=d1e3f649d682a0f6da71d92cf75bd3c68094344482adc959e7c7d22b88cda72c
    [[ "$(shasum -a 256 "$tmp/sdk.enc" | cut -d ' ' -f1)" == "$encrypted" ]] || {
        echo "Discord SDK asset checksum mismatch" >&2
        exit 1
    }
    ssl=openssl
    if [[ "$(uname -s)" == Darwin ]]; then
        ssl="$(brew --prefix openssl@3)/bin/openssl"
    fi
    "$ssl" enc -d -aes-256-cbc -pbkdf2 -iter 200000 -md sha256 \
        -in "$tmp/sdk.enc" -out "$archive" -pass env:DISCORD_SDK_1_11_25595_KEY
    unset DISCORD_SDK_1_11_25595_KEY
fi
expected=812828ee2d213c5abe59c4ecf7b008a5c94995fc542392e1ae3249556020d5e2
[[ "$(shasum -a 256 "$archive" | cut -d ' ' -f1)" == "$expected" ]] || {
    echo 'Unexpected Discord SDK archive. Check version and checksum.' >&2
    exit 1
}
path=discord_social_sdk/lib/release/discord_partner_sdk.xcframework
unzip -q "$archive" "$path/*" -d "$tmp"
mkdir -p AppleApp/Frameworks
dest=AppleApp/Frameworks/discord_partner_sdk.xcframework
if [[ -e "$dest" ]]; then
    diff -qr "$tmp/$path" "$dest" >/dev/null || { echo "Please move the existing different SDK out of $dest" >&2; exit 1; }
else
    mv "$tmp/$path" "$dest"
fi
for arch in ios-arm64 ios-arm64-simulator; do
    framework="$dest/$arch/discord_partner_sdk.framework"
    test -s "$framework/Headers/discordpp.h"
    test -s "$framework/Headers/cdiscord.h"
    test -s "$framework/discord_partner_sdk"
done
echo "Verified Discord Social SDK 1.11.25595 for iOS"
