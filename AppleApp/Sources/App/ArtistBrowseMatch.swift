import Foundation

enum ArtistBrowseMatch {
    static func accepts(name: String, title: String, browseId: String?, browseType: String?) -> Bool {
        guard let id = browseId?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty,
              browseType?.uppercased() == "ARTIST" || id.hasPrefix("UC") else { return false }
        func normalize(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        let expected = normalize(name)
        return !expected.isEmpty && normalize(title) == expected
    }
}
