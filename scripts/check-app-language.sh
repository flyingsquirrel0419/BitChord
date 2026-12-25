#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/Fixture.bundle/pt-BR.lproj" "$work/Fixture.bundle/en.lproj"
printf '"Search" = "Pesquisar";\n' > "$work/Fixture.bundle/pt-BR.lproj/Localizable.strings"
printf '"Search" = "Search";\n' > "$work/Fixture.bundle/en.lproj/Localizable.strings"
cat > "$work/main.swift" <<'SWIFT'
import Foundation
precondition(AppLanguage.isRightToLeft("he") && !AppLanguage.isRightToLeft("en"))
for choice in AppLanguage.choices {
    precondition(!AppLanguage.name(choice).isEmpty && AppLanguage.name(choice) != choice)
}
for (saved, system, expected) in [("ko","en","ko"), ("","de-DE","de"), ("pt","ko","pt-BR"),
                                  ("zh-Hant","en","zh-TW"), ("zh-HK","fr","zh-HK"), ("zh-Hans","ko","zh-CN"),
                                  ("","xx","en")] {
    precondition(AppLanguage.catalogLanguage(saved, system: system) == expected)
}
let fixture = Bundle(path: CommandLine.arguments[1])!
precondition(AppLanguage.locale("") == .autoupdatingCurrent)
precondition(AppLanguage.identifier("pt") == "pt-BR")
precondition(AppLanguage.identifier("ko") == "ko")
for (lang, expected) in [("pt","Pesquisar"),("en","Search"),("pt-BR","Pesquisar"),("xx","Search")] {
    let bundle = AppLanguage.bundle(lang, in: fixture)
    precondition(AppLanguage.text("Search", bundle: bundle) == expected)
    precondition(AppLanguage.text("Missing", bundle: bundle) == "Missing")
}
print("PASS language switching, system locale, legacy Portuguese and English fallback")
SWIFT
swiftc AppleApp/Sources/App/AppLanguage.swift "$work/main.swift" -o "$work/test"
"$work/test" "$work/Fixture.bundle"
find AppleApp/Sources -name '*.swift' -print0 | xargs -0 swiftc -frontend -parse
