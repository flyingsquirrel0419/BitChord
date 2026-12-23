import SwiftUI
import AuthenticationServices
import CryptoKit
import Security

@MainActor final class Spotify: ObservableObject {
    struct Credentials: Codable {
        let client: String
        let refresh: String
    }
    struct Token: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int
    }
    enum Failure: Error { case login, request }
    static let redirect = "pocketshelf://callback"
    private let key: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "org.bitchord.pocketshelf",
        kSecAttrAccount as String: "library"
    ]
    private let session = URLSession(configuration: .ephemeral)
    private var access = ""
    private var expiry = Date.distantPast
    private var generation = UUID()
    @Published private(set) var credentials: Credentials?
    @Published var pins = Set<String>()

    init() {
        var query = key
        query[kSecReturnData as String] = true
        var output: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &output) == errSecSuccess, let data = output as? Data {
            credentials = try? JSONDecoder().decode(Credentials.self, from: data)
            pins = Set(UserDefaults.standard.stringArray(forKey: "pins") ?? [])
        }
    }

    func toggle(_ id: String) {
        if !pins.insert(id).inserted { pins.remove(id) }
        UserDefaults.standard.set(Array(pins), forKey: "pins")
    }

    func disconnect() {
        generation = UUID()
        SecItemDelete(key as CFDictionary)
        credentials = nil
        access = ""
        expiry = .distantPast
        pins.removeAll()
        UserDefaults.standard.removeObject(forKey: "pins")
    }

    func login(_ client: String, using browser: WebAuthenticationSession) async throws {
        let nonce = UUID().uuidString
        let verifier = UUID().uuidString + UUID().uuidString
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let params = ["client_id": client, "response_type": "code", "redirect_uri": Self.redirect,
                      "code_challenge_method": "S256", "code_challenge": challenge, "state": nonce,
                      "scope": "playlist-read-private user-library-read user-modify-playback-state"]
        let url = URL(string: "https://accounts.spotify.com/authorize")!
            .appending(queryItems: params.map { URLQueryItem(name: $0.key, value: $0.value) })
        let result = try await browser.authenticate(using: url, callbackURLScheme: "pocketshelf")
        let query = URLComponents(url: result, resolvingAgainstBaseURL: false)?.queryItems
        guard result.host == "callback", result.path.isEmpty,
              query?.first(where: { $0.name == "state" })?.value == nonce,
              let code = query?.first(where: { $0.name == "code" })?.value else { throw Failure.login }
        try await exchange(client, ["code": code, "code_verifier": verifier, "redirect_uri": Self.redirect,
                                    "grant_type": "authorization_code"])
    }

    private func exchange(_ client: String, _ fields: [String: String]) async throws {
        let current = generation
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = (fields.merging(["client_id": client]) { _, new in new })
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, response) = try await session.data(for: request)
        guard current == generation, (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.login }
        let token = try JSONDecoder().decode(Token.self, from: data)
        guard let refresh = token.refresh_token ?? credentials?.refresh else { throw Failure.login }
        let saved = Credentials(client: client, refresh: refresh)
        let values: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(saved),
                                     kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(key as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(key.merging(values) { _, new in new } as CFDictionary, nil) == errSecSuccess
            else { throw Failure.login }
        } else if status != errSecSuccess { throw Failure.login }
        access = token.access_token
        expiry = Date().addingTimeInterval(Double(token.expires_in) - 60)
        credentials = saved
    }

    private func send(_ url: URL, body: Data? = nil) async throws -> Data {
        guard let credentials else { throw Failure.login }
        let current = generation
        if expiry <= Date() {
            try await exchange(credentials.client, ["refresh_token": credentials.refresh, "grant_type": "refresh_token"])
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = "PUT"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard current == generation, let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { throw Failure.request }
        return data
    }

    func page(_ shelf: Shelf, offset: Int) async throws -> Page {
        let data = try await send(shelf.request(offset))
        if case .search = shelf { return try JSONDecoder().decode(Page.Search.self, from: data).tracks }
        return try JSONDecoder().decode(Page.self, from: data)
    }

    func play(_ item: Entry) async throws {
        let body = try JSONEncoder().encode(["uris": [item.uri]])
        _ = try await send(URL(string: "https://api.spotify.com/v1/me/player/play")!, body: body)
    }
}
