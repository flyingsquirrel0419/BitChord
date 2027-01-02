#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat >"$work/main.swift" <<'SWIFT'
import Foundation
func date(_ day: String) -> Date { try! Date(day + "T00:00:00Z", strategy: .iso8601) }
precondition(UsagePeriods.buildNumber("112") == 112)
for invalid in [nil, "0", "1000000", "1.2.2", "preview"] {
    precondition(UsagePeriods.buildNumber(invalid) == nil)
}
var choice = UsagePeriods()
choice.advance(date("2026-12-31"))
precondition(choice.day.isEmpty && !choice.enabled)
choice.enabled = true
choice.advance(date("2026-12-31"))
let first = choice
choice.seconds = 3600
choice.lastWeek = choice.weekStart
choice.sent = choice.date
choice.first = false
choice = try JSONDecoder().decode(UsagePeriods.self, from: JSONEncoder().encode(choice))
choice.advance(date("2026-12-31"))
precondition(choice.day == first.day && choice.sent == choice.date && choice.day.count == 32)
choice.advance(date("2027-01-01"))
precondition(choice.sent != choice.date && choice.day != first.day && choice.week == first.week)
precondition(choice.month != first.month && choice.minutes == "60-119")
choice.advance(date("2027-01-04"))
precondition(choice.week != first.week && choice.returning && choice.minutes == "unknown")
choice.advance(date("2027-01-18"))
precondition(!choice.returning)
choice.advance(date("2027-03-01"))
precondition(choice.day != first.day && choice.week != first.week && choice.month != first.month)
precondition(!choice.first)
choice = UsagePeriods(enabled: true)
precondition(choice.first)
choice = UsagePeriods()
precondition(!choice.enabled && choice.day.isEmpty && choice.month.isEmpty && choice.week.isEmpty)
print("PASS default off, persistence, daily, ISO week, month, return and reset")
SWIFT
swiftc AppleApp/Sources/App/UsagePeriods.swift "$work/main.swift" -o "$work/test"
"$work/test"
