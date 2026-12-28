#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
{
    echo 'import Foundation'
    sed -n '/private struct HomeSections: Codable/,/^}/p' AppleApp/Sources/UI/Library/HomeView.swift
    cat <<'SWIFT'
func checkLayout() throws {
    let original = HomeSections(order: ["Mixes", "Old", "Recents"], hidden: ["Mixes"])
    let data = try JSONEncoder().encode(original)
    let restored = try JSONDecoder().decode(HomeSections.self, from: data)
    let titles = ["Recents", "Mixes", "Recents", "Charts"]
    let sorted = restored.sorted(titles)
    precondition(sorted == ["Mixes", "Recents", "Charts"])
    precondition(sorted.filter { !restored.hidden.contains($0) } == ["Recents", "Charts"])
    precondition(HomeSections().sorted(titles) == ["Recents", "Mixes", "Charts"])
    precondition(restored.sorted([]).isEmpty)
}
try checkLayout()
SWIFT
} | swift -
