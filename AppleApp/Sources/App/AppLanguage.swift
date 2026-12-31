import Foundation

enum AppLanguage {
    // Use native names so a listener can recover from a mistaken selection.
    static let choices = ["en", "de", "es", "fr", "he", "hi", "id", "it", "ja", "ko",
                          "pl", "pt-BR", "ru", "th", "tr", "vi", "zh-Hans", "zh-Hant", "zh-HK"]

    static var selected: Locale {
        locale(UserDefaults.standard.string(forKey: "app_language") ?? "")
    }

    // Use the app's preferred localization for System, preserving regional variants.
    static func catalogLanguage(_ saved: String, system: String) -> String {
        let raw = identifier(saved.isEmpty ? system : saved).replacingOccurrences(of: "_", with: "-")
        let parts = raw.split(separator: "-")
        guard let first = parts.first else { return "en" }
        if first == "zh" {
            if parts.contains("HK") { return "zh-HK" }
            return parts.contains("Hant") || parts.contains("TW") || parts.contains("MO") ? "zh-TW" : "zh-CN"
        }
        if first == "pt" { return "pt-BR" }
        return choices.contains(String(first)) ? String(first) : "en"
    }

    static func name(_ code: String) -> String {
        let locale = Locale(identifier: code)
        return locale.localizedString(forIdentifier: code) ?? code
    }

    static func isRightToLeft(_ saved: String) -> Bool {
        locale(saved).language.characterDirection == .rightToLeft
    }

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

    static func stageName(_ name: String, language: String) -> String {
        guard name == "Karaoke" else { return name }
        return text("Karaoke", bundle: bundle(language))
    }

    static func text(_ key: String, bundle: Bundle?) -> String {
        bundle?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}
