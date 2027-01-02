import Foundation

/// Local opt-in state. Only the current period tokens leave the device.
struct UsagePeriods: Codable {
    var enabled = false
    var first = true
    var day = "", week = "", month = ""
    var date = "", weekStart = "", monthStart = ""
    var lastWeek = "", sent = ""
    var returning = false
    var seconds = 0.0
    var minutes = "unknown"

    static func buildNumber(_ raw: String?) -> UInt32? {
        guard let raw, let number = UInt32(raw), (1...999999).contains(number) else { return nil }
        return number
    }

    static func token() -> String {
        UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
    }

    static func utc(_ now: Date) -> String {
        String(now.ISO8601Format().prefix(10))
    }

    mutating func advance(_ now: Date) {
        let today = Self.utc(now)
        guard enabled, today != date else { return }
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = cal.dateInterval(of: .weekOfYear, for: now)!.start
        let thisWeek = Self.utc(start)
        if thisWeek != weekStart {
            returning = lastWeek == Self.utc(start.addingTimeInterval(-7 * 86400))
            weekStart = thisWeek
            week = Self.token()
        }
        let thisMonth = String(today.prefix(7))
        if thisMonth != monthStart {
            monthStart = thisMonth
            month = Self.token()
        }
        if date == Self.utc(now.addingTimeInterval(-86400)) {
            switch seconds {
            case ...0: minutes = "0"
            case ..<1800: minutes = "1-29"
            case ..<3600: minutes = "30-59"
            case ..<7200: minutes = "60-119"
            default: minutes = "120+"
            }
        } else {
            minutes = "unknown"
        }
        seconds = 0
        date = today
        day = Self.token()
    }
}
