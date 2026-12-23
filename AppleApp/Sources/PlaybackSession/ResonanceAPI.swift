import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Native Resonance v1 contract from kushagrasinghx/BitChord 99f43f42 (ResonanceManager).
struct ResonanceAccount: Codable {
    let id: UUID
    let server: String
    let username: String
    private let key: String

    init?(server: String, username: String, key: String) {
        var address = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.contains("://") { address = "https://" + address }
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.count <= 500, !address.contains("\\"), !address.contains("%"),
              let parts = URLComponents(string: address), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.path.allSatisfy({ $0 == "/" }), parts.query == nil, parts.fragment == nil,
              (1...65535).contains(parts.port ?? 443),
              !name.isEmpty, name != ".", name != "..",
              !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        while address.last == "/" { address.removeLast() }
        self.server = address
        self.username = name
        self.key = token
        id = UUID()
    }

    enum Endpoint: String { case profile, nowplaying, listens }

    func request(_ endpoint: Endpoint, body: Data? = nil) -> URLRequest? {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let segment = username.addingPercentEncoding(withAllowedCharacters: safe),
              let url = URL(string: "\(server)/api/v1/users/\(segment)/\(endpoint.rawValue)") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        if endpoint != .profile {
            guard let body else { return nil }
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }
}

struct ResonancePayload: Encodable {
    let artist: String
    let track: String
    let album: String?
    let duration_ms: Int?
    let listened_at: String?
    let expires_in: Int?

    init(artist: String, track: String, album: String?, duration: Double, position: Double, listenStart: Date?) {
        self.artist = artist
        self.track = track
        self.album = album?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? album : nil
        let known = duration.isFinite && duration > 0 && duration < Double(Int.max) / 1000
        duration_ms = known && listenStart != nil ? Int(duration * 1000) : nil
        listened_at = listenStart?.ISO8601Format()
        let remaining = duration - max(0, position)
        expires_in = listenStart == nil ? (known ? Int(min(86400, max(1, remaining))) : 60) : nil
    }
}

struct ResonancePlay {
    private(set) var started: Date?
    private var sent = false
    private var announced = false

    mutating func pause() { announced = false }

    mutating func shouldAnnounce(at date: Date) -> Bool {
        guard !announced else { return false }
        announced = true
        if started == nil { started = date }
        return true
    }

    mutating func shouldSubmit(position: Double, duration: Double, percent: @autoclosure () -> Int, ended: Bool) -> Bool {
        guard started != nil, !sent,
              ended || (duration > 0 && position >= duration * Double(min(100, max(10, percent()))) / 100)
        else { return false }
        sent = true
        return true
    }
}

// Never forward a key or listening history to a redirect target.
final class ResonanceHTTP: NSObject, URLSessionTaskDelegate {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config, delegate: ResonanceHTTP(), delegateQueue: nil)
    }()

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
