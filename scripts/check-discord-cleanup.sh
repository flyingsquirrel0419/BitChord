#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sources=(AppleApp/Sources/App/LegacyDiscordCleanup.swift)
if [[ "$(uname -s)" == Darwin ]]; then
    sources+=(AppleApp/Sources/App/Keychain.swift)
fi
swiftc -parse-as-library "${sources[@]}" scripts/discord-cleanup-verify/main.swift -o "$tmp/check"
"$tmp/check"
if git grep -nE 'DiscordGateway|DiscordLoginView|DiscordTokenHarvester|DiscordBridge|discord.com/login|gateway.discord.gg' -- AppleApp/Sources shared/src; then
    echo "Legacy Discord integration found" >&2
    exit 1
fi
