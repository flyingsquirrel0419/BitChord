#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
tmp=$(mktemp -d)
trap 'status=$?; rm -rf "$tmp"; exit "$status"' EXIT
archive=${1:-"$HOME/SDKs/Discord/DiscordSocialSdk-1.11.25595.zip"}
if [[ ! -f "$archive" ]]; then
    if [[ -z "${DISCORD_SDK_URL:-}" ]]; then
        echo "Supply a Discord Social SDK 1.11.25595 archive or a fresh download URL" >&2
        exit 1
    fi
    archive="$tmp/sdk.zip"
    # Do not expose signed URL parameters in command arguments or logs.
    printf 'url = "%s"\n' "$DISCORD_SDK_URL" | curl --proto '=https' -fsS --retry 2 -K - -o "$archive"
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
