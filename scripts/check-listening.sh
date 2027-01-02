#!/usr/bin/env bash
# Compile the production store in isolation, using a temporary library.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
args=()
if [[ $(uname) == Linux ]]; then
    # Linux equivalent of Darwin's atomic directory exchange.
    cat > "$tmp/swap.h" <<'HEADER'
#include <stdio.h>
#include <fcntl.h>
#define RENAME_SWAP 2
extern int renameat2(int, const char *, int, const char *, unsigned);
static inline int renamex_np(const char *a, const char *b, unsigned flags) {
    return renameat2(AT_FDCWD, a, AT_FDCWD, b, flags);
}
HEADER
    args+=(-import-objc-header "$tmp/swap.h")
fi
swiftc -parse-as-library -D DEBUG -swift-version 5 ${args[@]+"${args[@]}"} \
    AppleApp/Sources/PlaybackSession/ListeningStore.swift scripts/listening-verify/backup.swift -o "$tmp/backup"
"$tmp/backup"
swiftc -D DEBUG -swift-version 5 ${args[@]+"${args[@]}"} \
    AppleApp/Sources/PlaybackSession/ListeningStore.swift scripts/listening-verify/main.swift -o "$tmp/check"
"$tmp/check"
swiftc -parse-as-library -D DEBUG -swift-version 5 "${args[@]}" \
    AppleApp/Sources/PlaybackSession/ListeningStore.swift scripts/listening-verify/taste.swift -o "$tmp/taste"
"$tmp/taste"
python3 - <<'PY'
from pathlib import Path
import re
for path in Path("AppleApp/Sources/PlaybackSession").glob("PlaybackController*.swift"):
    for call in re.findall(r"\btasteScores\(([^)]*)\)", path.read_text()):
        assert "taste:" in call, f"{path}: missing explicit taste snapshot in {call}"
print("PASS explicit Replay snapshots for queue scoring")
PY
