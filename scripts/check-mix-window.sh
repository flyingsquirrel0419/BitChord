#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
{
    echo 'import Foundation'
    echo 'let controller = (duration: 200.0, position: 75.0)'
    echo 'let window = (start: 0.8, end: 0.85)'
    sed -n '/let duration = max/,/let end = window.end/p' AppleApp/Sources/UI/NowPlaying/MixView.swift
    echo 'precondition(start == 160 && end == 170)'
} | swift -
