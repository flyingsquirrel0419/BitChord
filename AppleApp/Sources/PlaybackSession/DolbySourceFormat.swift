// This describes the source, never the route's spatial output.
enum DolbySourceFormat: String {
    case ac3 = "AC3", enhanced = "EAC3", atmos = "EAC3-JOC"

    var caption: String { self == .atmos ? "Dolby Atmos" : "Dolby Audio" }

    static func classify(measured: String, declared: String?) -> Self? {
        switch measured {
        case "AC3": return .ac3
        case "EAC3":
            switch declared?.lowercased() {
            case "eac3-joc", "ec3-joc", "dolby-atmos": return .atmos
            default: return .enhanced
            }
        default: return nil
        }
    }
}
