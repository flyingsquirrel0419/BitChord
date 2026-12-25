#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
cat >"$d/main.swift" <<'SWIFT'
let url = "https://example.invalid/path?x=1"
for raw in [url, "{\"url\":\"\(url)\"}", "{\"baseUrl\":\"\(url)\"}"] {
    let encoded = Data(raw.utf8).base64EncodedString()
    let code = encoded.replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
    for value in [raw, encoded, code, "bitchord-addon://" + code, "bitchord-addon://share?c=" + code, "bitchord-addon://share#" + code] {
        precondition(AddonShare.address(value) == url)
    }
}
for bad in ["file:///a", "{}", "broken", "https://a:b@example.invalid", "{\"url\":\"javascript:test\"}"] {
    precondition(AddonShare.address(bad) == nil)
}
SWIFT
cat AppleApp/Sources/UI/AddonShare.swift "$d/main.swift" | swift -
