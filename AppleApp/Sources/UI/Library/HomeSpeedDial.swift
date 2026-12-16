import Foundation

/// YouTube Music supplies no stable shelf type for Listen Again. Match the
/// whole localized heading, following Android v1.11's SpeedDialShelf.kt.
enum HomeSpeedDial {
    private static let titles: Set<String> = [
        "speed dial", "panggilan cepat", "quay số nhanh", "スピードダイヤル", "스피드 다이얼",
        "listen again", "nghe lại", "もう一度聴く", "dengarkan lagi", "putar ulang", "다시 듣기"
    ]

    /// Keep the original indices so the Recents and hero treatments stay
    /// attached to the same shelves after promotion.
    static func layout(_ headings: [String?], enabled: Bool) -> (dial: Int?, order: [Int]) {
        var order = Array(headings.indices)
        guard enabled, let index = headings.firstIndex(where: { heading in
            guard let heading else { return false }
            return titles.contains(heading.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }) else { return (nil, order) }
        order.remove(at: index)
        order.insert(index, at: 0)
        return (index, order)
    }

    static func tileSide(width: CGFloat) -> CGFloat {
        min(136, max(76, ((width - 16) / 3).rounded(.down)))
    }
}
