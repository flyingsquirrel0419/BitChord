// swiftc AppleApp/Sources/PlaybackSession/LyricPreview.swift scripts/lyric-preview-verify/main.swift -o /tmp/check-preview && /tmp/check-preview
import Foundation

let preview = LyricPreview(
    starts: [0, 1_000, 2_000, 3_000, 4_000, 5_000, 6_000, 0],
    texts: ["[벌스]", "First", " [쵸러스] ", "Second", "", "[oh oh oh]", "[Verse] words", "[Chorus]"]
)
precondition(preview.row(at: 0, offsetMs: 0) == nil)
precondition(preview.row(at: 1, offsetMs: 0) == 1)
precondition(preview.row(at: 2, offsetMs: 0) == 1)
precondition(preview.row(at: 3, offsetMs: 0) == 3)
precondition(preview.row(at: 3, offsetMs: 200) == 1)
precondition(preview.row(at: 2.9, offsetMs: -200) == 3)
precondition(preview.row(at: 4, offsetMs: 0) == nil)
precondition(preview.row(at: 5, offsetMs: 0) == 5)
precondition(preview.row(at: 6, offsetMs: 0) == 6)
precondition(LyricPreview().row(at: 10, offsetMs: 0) == nil)

for label in ["[Verse 1: Singer]", "[PRE-CHORUS]", "[후렴구]", "[코러스]", "[Bridge]", "[브리지]"] {
    let tied = LyricPreview(starts: [0, 0], texts: ["Sung", label])
    precondition(tied.row(at: 1, offsetMs: 0) == 0, label)
}
print("Lyric preview checks passed")
