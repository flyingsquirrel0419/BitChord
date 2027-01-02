#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
{
cat AppleApp/Sources/UI/NowPlaying/LyricsFollowing.swift
cat <<'SWIFT'
var mode = LyricsFollowing.following
mode.becameIdle()
precondition(mode == .following)
mode.userScrolled()
precondition(!mode.canResume(synced: true, selecting: false))
mode.becameIdle()
precondition(mode.canResume(synced: true, selecting: false))
precondition(!mode.canResume(synced: false, selecting: false))
precondition(!mode.canResume(synced: true, selecting: true))
mode.userScrolled()
precondition(mode == .scrolling)
mode = .following
mode.becameIdle()
precondition(mode == .following)
print("PASS lyric following, idle, renewed interaction and selection")
SWIFT
} | swift -
