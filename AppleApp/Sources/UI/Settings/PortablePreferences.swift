import Foundation

/// Android BackupFile v1 stores typed entries. Only migrate known preferences,
/// never replace the iOS history with an Android settings import.
enum PortablePreferences {
    static func android(_ object: [String: Any], allowed: Set<String>) -> String? {
        guard object["app"] as? String == "bitchord", object["version"] as? Int == 1,
              let settings = object["settings"] as? [String: Any] else { return nil }
        var values = [String: String]()
        for (key, entry) in settings where allowed.contains(key) {
            guard let item = entry as? [String: Any], let value = item["value"] as? String,
                  let type = item["type"] as? String else { continue }
            switch type {
            case "bool": guard Bool(value) != nil else { continue }
            case "int": guard Int32(value) != nil else { continue }
            case "long": guard Int64(value) != nil else { continue }
            case "float": guard Float(value)?.isFinite == true else { continue }
            case "string": break
            default: continue
            }
            values[key] = value
        }
        guard !values.isEmpty, let data = try? JSONEncoder().encode(values) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
