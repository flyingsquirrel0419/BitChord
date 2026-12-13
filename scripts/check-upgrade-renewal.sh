#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
# Exercise the real Swift bookkeeping without a device or network.
sed '/^import BitChordShared$/d' AppleApp/Sources/PlaybackSession/QualityUpgrade.swift > "$scratch/QualityUpgrade.swift"
cat > "$scratch/check.swift" <<'SWIFT'
import Foundation
struct KotlinInt { let value: Int32 }
struct SourceResolverBridge {
    static let shared = Self()
    func isPreferredSource(configId: String) -> Bool { configId == "remaining" }
    func canSubstituteForYouTube() -> Bool { true }
    func worthSwappingFrom(candidateJson: String, playingJson: String?, configId: String?) -> Bool { true }
    func sameRecordingAs(candidateSec: KotlinInt?, playingSec: KotlinInt?) -> Bool { true }
}
@main struct Verify {
    static func main() async {
        typealias Q = QualityUpgrade
        let target = Q.Target(title: "Song", artist: "Artist", durationSec: 120)
        let floor = Q.Format(codec: "Opus", kbps: 140, lossless: false)
        let stale = Q.Candidate(url: "old", headers: [:], format: .init(codec: "AAC", kbps: 320, lossless: false),
                                durationSec: 120, sourceConfigId: "disabled")
        for id in ["shelved", "alreadyAsked"] {
            if id == "shelved" {
                Q.shelve(id, stream: stale)
            } else {
                precondition(Q.settledForLess(mediaId: id, target: target, playing: floor, canSubstitute: true))
                _ = await Q.lookAgain(mediaId: id, playingDurationSec: 120) { _ in stale }
                precondition(!Q.couldStillUpgrade(mediaId: id, canSubstitute: true))
            }
            precondition(Q.renewLookup(id, target: target, playing: floor, canSubstitute: true))
            precondition(Q.shelvedFor(id) == nil && Q.isPending(id))
            let replacement = await Q.lookAgain(mediaId: id, playingDurationSec: 120) { playing in
                precondition(playing == floor)
                var candidate = stale
                candidate.sourceConfigId = "remaining"
                return candidate
            }
            precondition(replacement?.stillEligible == true && !Q.isPending(id))
        }
        Q.refuseUpgrades("refused")
        Q.unshelve("accepted")
        for id in ["refused", "accepted"] {
            precondition(!Q.renewLookup(id, target: target, playing: floor, canSubstitute: true))
        }
        Q.shelve("none", stream: stale)
        precondition(!Q.renewLookup("none", target: target, playing: floor, canSubstitute: false))
        precondition(Q.shelvedFor("none") == nil)
        print("PASS stale shelf, consumed lookup, quality floor, refused, accepted and disabled sources")
    }
}
SWIFT
swiftc -parse-as-library "$scratch"/*.swift -o "$scratch/check"
"$scratch/check"
