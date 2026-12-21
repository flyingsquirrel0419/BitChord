#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
file=AppleApp/Sources/UI/DetailView.swift
swiftc -frontend -parse "$file"
{
echo 'import Foundation'
sed -n '/^private struct ArtistHeaderPosition:/,/^}/p' "$file"
cat <<'SWIFT'
for height: CGFloat in [180, 400, 620] {
    func position(_ i: Int, _ moving: Bool = true) -> ArtistHeaderPosition {
        ArtistHeaderPosition(offset: height * CGFloat(i) / 100, threshold: height, moving: moving)
    }
    let forward = (-10...110).map { position($0) }
    let reverse = (0...120).map { position(110 - $0) }
    precondition(forward == Array(reverse.reversed()))
    precondition(position(-10).shrink == 0 && position(100).title == 1)
    precondition(position(101, false).past && position(101, false).shrink == 0)
    precondition(!position(100, false).past && position(100, false).title == 0)
    for (a,b) in zip(forward,forward.dropFirst()) {
        precondition(a.shrink <= b.shrink && a.title <= b.title)
    }
}
print("Artist collapse, reverse scroll, overscroll and reduced motion passed")
SWIFT
} > "$work/main.swift"
swift "$work/main.swift"
