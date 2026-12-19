import Foundation

enum AppLanguage {
    static func identifier(_ saved: String) -> String {
        saved == "pt" ? "pt-BR" : saved
    }

    static func locale(_ saved: String) -> Locale {
        saved.isEmpty ? .autoupdatingCurrent : Locale(identifier: identifier(saved))
    }

    /// UIKit and search don't inherit SwiftUI's locale. Resolve their strings
    /// from the same catalog without changing the device language.
    static func bundle(_ saved: String, in resources: Bundle = .main) -> Bundle? {
        guard !saved.isEmpty else { return resources }
        guard let path = resources.path(forResource: identifier(saved), ofType: "lproj") else { return nil }
        return Bundle(path: path)
    }

    static func text(_ key: String, bundle: Bundle?) -> String {
        bundle?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}
