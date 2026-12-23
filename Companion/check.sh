set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -frontend -parse Sources/*.swift
swiftc Sources/Shelf.swift Tests/main.swift -o "$tmp/check"
"$tmp/check"
python3 - <<'PY'
import json
locales=set("en de es fr he hi id it ja ko pl pt-BR ru th tr vi zh-Hans zh-Hant zh-HK".split())
for k,v in json.load(open("Resources/Localizable.xcstrings"))["strings"].items():
    assert set(v["localizations"]) == locales,k
    for val in v["localizations"].values():
        assert val["stringUnit"]["value"].strip(), k
PY
