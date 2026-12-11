import Foundation

enum ArtistCreditName {
    static func cleaned(_ credit: String) -> String {
        let pieces = credit.components(separatedBy: " • ").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let types: Set<String> = ["song", "video", "album", "single", "ep", "artist", "playlist"]
        let names = pieces.filter { !$0.isEmpty && !types.contains($0.lowercased()) }
        return names.first ?? ""
    }
}
