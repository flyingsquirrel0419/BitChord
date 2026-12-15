#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
src=AppleApp/DiscordSocial
sdk=AppleApp/Frameworks/discord_partner_sdk.xcframework/ios-arm64
clang++ -std=c++17 -F "$sdk" -fsyntax-only "$src/Presence.cpp"
swiftc "$src/ListeningActivity.swift" scripts/discord-social-verify/main.swift -o "$tmp/activity"
"$tmp/activity"
tests=scripts/discord-social-verify
clang -I "$src" -c "$tests/Fake.c" -o "$tmp/Fake.o"
swiftc -swift-version 5 -D DISCORD_TEST -Xcc "-I$src" -import-objc-header "$tests/Fake.h" \
    "$src/ListeningActivity.swift" "$src/DiscordPresence.swift" "$tests/Session.swift" \
    "$tmp/Fake.o" -o "$tmp/session"
"$tmp/session"
