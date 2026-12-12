import Foundation

enum ArtistBrowseMatch {
    static func accepts(name: String, title: String, browseId: String?, browseType: String?) -> Bool {
        // DetailView routes UC ids to browseArtist. Accepting an ARTIST hit
        // with another id opened the generic browse endpoint instead.
        guard let id = browseId?.trimmingCharacters(in: .whitespacesAndNewlines),
              id.hasPrefix("UC"),
              browseType == nil || browseType?.uppercased() == "ARTIST" else { return false }
        func normalize(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        let expected = normalize(name)
        return !expected.isEmpty && normalize(title) == expected
    }
}
