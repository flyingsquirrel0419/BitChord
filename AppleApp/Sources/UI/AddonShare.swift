import Foundation

/// Compatible with TeamBitChord/BitChord AddonUrlCodec (7709344). No network access.
enum AddonShare {
    static func address(_ input: String) -> String? {
        guard input.utf8.count <= 32768 else { return nil }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = web(trimmed) { return url }
        var text = trimmed
        if !text.hasPrefix("{") {
            if text.lowercased().hasPrefix("bitchord"), let sep = text.range(of: "://") {
                text = String(text[sep.upperBound...])
                if let hash = text.lastIndex(of: "#") { text = String(text[text.index(after: hash)...]) }
                if let query = text.firstIndex(of: "?") {
                    var parts = URLComponents()
                    parts.percentEncodedQuery = String(text[text.index(after: query)...]).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
                    guard let code = parts.queryItems?.first(where: { $0.name == "c" })?.value else { return nil }
                    text = code.removingPercentEncoding ?? code
                }
            }
            var code = text.filter { !$0.isWhitespace }.replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            code += String(repeating: "=", count: (4 - code.utf8.count % 4) % 4)
            guard let data = Data(base64Encoded: code), let decoded = String(data: data, encoding: .utf8) else { return nil }
            text = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = web(text) { return url }
        }
        guard let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return nil }
        for key in ["url", "baseUrl"] {
            if let raw = obj[key] as? String, let result = web(raw.trimmingCharacters(in: .whitespacesAndNewlines)) { return result }
        }
        return nil
    }

    private static func web(_ text: String) -> String? {
        guard let parts = URLComponents(string: text),
              ["https","http"].contains(parts.scheme?.lowercased() ?? ""),
              parts.host?.isEmpty == false, parts.user == nil, parts.password == nil,
              !text.contains(where: { $0.isWhitespace }) else { return nil }
        return text
    }
}
