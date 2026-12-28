#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../AppleApp/Sources/UI"
test "$(grep -c 'scrollsTitle: true' SearchView.swift)" = 3
test "$(grep -c 'ScrollingTitle {' SearchView.swift)" -ge 3
grep -q 'ScrollingTitle {' TopResultSection.swift
grep -q 'reduceMotion || reduceAnimation || dynamicTypeSize.isAccessibilitySize' Common.swift
grep -q 'enabled && overflowing' NowPlaying/MarqueeText.swift
{
echo 'import Foundation'
echo 'enum TimelineScheduleMode { case normal }'
sed -n '/^private struct MarqueeSchedule:/,/^}/p' NowPlaying/MarqueeText.swift | sed 's/private struct MarqueeSchedule: TimelineSchedule/struct MarqueeSchedule/'
cat <<'SWIFT'
let start = Date(timeIntervalSinceReferenceDate: 0)
var schedule = MarqueeSchedule(anchor: start, startDelay: 1.5, pass: 2, rest: 5, paused: true)
let idle = schedule.entries(from: start, mode: .normal)
precondition(idle.next() == start && idle.next() == nil)
schedule.paused = false
let active = schedule.entries(from: start, mode: .normal)
for seconds in [0.0, 1.5, 3.501, 5.501, 10.501] {
    precondition(abs(active.next()!.timeIntervalSince(start) - seconds) < 0.0001)
}
SWIFT
} | swift -
