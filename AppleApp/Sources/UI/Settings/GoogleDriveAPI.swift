#if os(iOS)
import Foundation
import CryptoKit

/// One account-scoped iOS snapshot. Do not touch Android manifests or monthly files.
struct GoogleDriveAPI {
    struct File: Decodable, Equatable {
        let id: String
        let modifiedTime: String
        let size: String
        let sha256Checksum: String
        var date: Date? {
            let parser = ISO8601DateFormatter()
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return parser.date(from: modifiedTime) ?? ISO8601DateFormatter().date(from: modifiedTime)
        }
    }
    private struct Page: Decodable {
        let files: [File]
        let nextPageToken: String?
        let incompleteSearch: Bool?
    }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    let token: String
    private let name = "bitchord-ios-v1.json"
    private let fields = "id,modifiedTime,size,sha256Checksum"

    private func request(_ path: String = "", query: [String: String], method: String = "GET",
                         body: Data? = nil, type: String = "application/json") async throws -> Data {
        let prefix = body == nil ? "" : "/upload"
        var url = URLComponents(string: "https://www.googleapis.com\(prefix)/drive/v3/files\(path)")!
        url.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: url.url!)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(type, forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForResource = 120
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (file, response) = try await session.download(for: req)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let count = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              count <= DriveSnapshot.limit else { throw DriveSnapshot.Failure.service }
        return try Data(contentsOf: file)
    }

    func latest() async throws -> File? {
        var query = ["spaces": "appDataFolder", "q": "name = '\(name)' and trashed = false",
                     "orderBy": "modifiedTime desc", "pageSize": "1",
                     "fields": "nextPageToken,incompleteSearch,files(\(fields))"]
        for _ in 0..<10 {
            let data = try await request(query: query)
            let page = try JSONDecoder().decode(Page.self, from: data)
            guard page.incompleteSearch != true else { throw DriveSnapshot.Failure.service }
            if let file = page.files.first {
                guard file.id.range(of: #"^[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil,
                      file.date != nil else { throw DriveSnapshot.Failure.invalid }
                return file
            }
            guard let next = page.nextPageToken else { return nil }
            query["pageToken"] = next
        }
        throw DriveSnapshot.Failure.service
    }

    func save(_ snapshot: Data, replacing previous: File?) async throws -> File {
        guard try await latest() == previous else { throw DriveSnapshot.Failure.changed }
        let data: Data
        if let previous {
            data = try await request("/\(previous.id)", query: ["uploadType": "media", "fields": fields],
                                     method: "PATCH", body: snapshot)
        } else {
            let boundary = UUID().uuidString
            let metadata = #"{"name":"\#(name)","parents":["appDataFolder"],"mimeType":"application/json"}"#
            var body = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n\(metadata)\r\n".utf8)
            body.append(Data("--\(boundary)\r\nContent-Type: application/json\r\n\r\n".utf8))
            body.append(snapshot)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))
            data = try await request(query: ["uploadType": "multipart", "fields": fields],
                                     method: "POST", body: body, type: "multipart/related; boundary=\(boundary)")
        }
        let result = try JSONDecoder().decode(File.self, from: data)
        try verify(snapshot, result)
        return result
    }

    func restore(_ file: File) async throws -> DriveSnapshot {
        guard let size = Int(file.size), (1...DriveSnapshot.limit).contains(size),
              try await latest() == file else { throw DriveSnapshot.Failure.changed }
        let data = try await request("/\(file.id)", query: ["alt": "media"])
        try verify(data, file)
        return try DriveSnapshot.decode(data)
    }

    private func verify(_ data: Data, _ file: File) throws {
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == file.sha256Checksum, Int(file.size) == data.count else { throw DriveSnapshot.Failure.invalid }
    }
}
#endif
