#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
{
    cat AppleApp/Sources/App/AddonProxy.swift
    cat <<'SWIFT'
precondition(AddonProxy().valid)
for kind in [AddonProxy.Kind.http, .socks5] {
    var p = AddonProxy(kind: kind, host: "proxy.example", port: "1080")
    precondition(p.valid)
    p.username = "sample"
    precondition(!p.valid)
    p.password = "example"
    precondition(p.valid)
    let decoded = try JSONDecoder().decode(AddonProxy.self, from: JSONEncoder().encode(p))
    precondition(decoded == p)
    for host in ["", "http://proxy.example", "user@proxy.example", "host:1234", "a b", "bad/host", "::bad::"] {
        p.host = host
        precondition(!p.valid)
    }
    p.host = "2001:db8::1"
    precondition(p.valid)
    for port in ["", "0", "65536", "-1", "80x"] {
        p.port = port
        precondition(!p.valid)
    }
}
print("Addon proxy input and serialization checks passed")
SWIFT
} | swift -
