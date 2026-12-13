#!/usr/bin/env bash
# Exercise the app's translator and all configured targets without sending lyrics.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sed '/^import BitChordShared$/d' AppleApp/Sources/PlaybackSession/LyricsTranslator.swift >"$work/LyricsTranslator.swift"
sed -n '/^val TRANSLATION_LANGUAGES:/,/^)/s/.*TranslationLanguage("\([^"]*\)".*/\1/p' \
  shared/src/commonMain/kotlin/com/music/bitchord/data/lyrics/TranslationLanguages.kt >"$work/codes"
swiftc -parse-as-library "$work/LyricsTranslator.swift" scripts/lyrics-translation-verify/*.swift -o "$work/check"
"$work/check" "$work/codes"
