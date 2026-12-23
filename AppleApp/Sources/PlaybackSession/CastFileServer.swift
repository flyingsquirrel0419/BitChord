#if os(iOS)
import Darwin
import Foundation
import Network

enum CastHTTP {
    // Only one byte interval per request. End offsets are exclusive internally.
    static func range(_ header: String, size: Int64) -> Range<Int64>? {
        guard size > 0, header.lowercased().hasPrefix("bytes=") else { return nil }
        let parts = header.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        if parts[0].isEmpty {
            guard let count = Int64(parts[1]), count > 0 else { return nil }
            return max(0, size - count)..<size
        }
        guard let start = Int64(parts[0]), start >= 0, start < size else { return nil }
        if parts[1].isEmpty { return start..<size }
        guard let last = Int64(parts[1]), last >= start else { return nil }
        return start..<(min(last, size - 1) + 1)
    }
}

/// One open file, one Wi-Fi peer, one random path per load. All I/O is serialized
/// off the main actor. Never resolve a filename supplied by an HTTP request.
final class CastFileServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.bitchord.cast.file")
    private let route = "/" + UUID().uuidString
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var file: FileHandle?
    private var size: Int64 = 0
    private var mime = ""

    private static func wifiAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var next = list
        while let item = next?.pointee {
            next = item.ifa_next
            guard String(cString: item.ifa_name) == "en0", let address = item.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(NI_MAXHOST),
                           nil, 0, NI_NUMERICHOST) == 0 { return String(cString: host) }
        }
        return nil
    }

    func start(path: String, peer: String, ready: @escaping @Sendable (URL?, String) -> Void) {
        queue.async { [self] in
            let types = ["mp3": "audio/mpeg", "m4a": "audio/mp4", "aac": "audio/aac",
                         "flac": "audio/flac", "wav": "audio/wav", "ogg": "audio/ogg",
                         "opus": "audio/ogg", "webm": "audio/webm", "mp4": "audio/mp4"]
            let url = URL(fileURLWithPath: path)
            let params = NWParameters.tcp
            params.requiredInterfaceType = .wifi
            guard let type = types[url.pathExtension.lowercased()],
                  let host = Self.wifiAddress(), let receiver = IPv4Address(peer),
                  let server = try? NWListener(using: params),
                  path.utf8.allSatisfy({ $0 != 0 }) else { return ready(nil, "") }
            let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard descriptor >= 0 else { return ready(nil, "") }
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            var info = stat()
            guard fstat(handle.fileDescriptor, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
                  info.st_size > 0 else { return ready(nil, "") }
            file = handle
            size = info.st_size
            mime = type
            listener = server
            server.stateUpdateHandler = { [weak self] state in
                guard let self, let server = self.listener else { return }
                switch state {
                case .ready:
                    guard let port = server.port else { return ready(nil, "") }
                    ready(URL(string: "http://\(host):\(port.rawValue)\(self.route)"), type)
                case .failed: ready(nil, "")
                default: break
                }
            }
            server.newConnectionHandler = { [weak self] connection in
                guard let self, self.listener != nil, self.connections.count < 6,
                      case let .hostPort(.ipv4(ip), _) = connection.endpoint,
                      ip.rawValue == receiver.rawValue else { return connection.cancel() }
                self.connections[ObjectIdentifier(connection)] = connection
                connection.start(queue: self.queue)
                self.read(connection, Data())
            }
            server.start(queue: queue)
        }
    }

    func stop() {
        queue.async { [self] in
            listener?.cancel()
            listener = nil
            connections.values.forEach { $0.cancel() }
            connections.removeAll()
            file = nil
        }
    }

    private func close(_ connection: NWConnection) {
        connections.removeValue(forKey: ObjectIdentifier(connection))
        connection.cancel()
    }

    private func read(_ connection: NWConnection, _ prefix: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] chunk, _, done, error in
            guard let self else { return }
            guard let chunk, error == nil, prefix.count + chunk.count <= 16384 else { return self.close(connection) }
            let data = prefix + chunk
            guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
                return done ? self.close(connection) : self.read(connection, data)
            }
            let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let request = lines[0].split(separator: " ")
            guard request.count == 3, request[1] == self.route,
                  ["GET", "HEAD", "OPTIONS"].contains(String(request[0])) else { return self.close(connection) }
            let ranges = lines.filter { $0.lowercased().hasPrefix("range:") }
            var status = "200 OK"
            var span = Int64(0)..<self.size
            var extra = ""
            if request[0] == "OPTIONS" {
                span = 0..<0
            } else if let value = ranges.first {
                if ranges.count == 1, let bytes = CastHTTP.range(value.dropFirst(6).trimmingCharacters(in: .whitespaces), size: self.size) {
                    status = "206 Partial Content"
                    span = bytes
                    extra = "Content-Range: bytes \(span.lowerBound)-\(span.upperBound - 1)/\(self.size)\r\n"
                } else {
                    status = "416 Range Not Satisfiable"
                    span = 0..<0
                    extra = "Content-Range: bytes */\(self.size)\r\n"
                }
            }
            let header = "HTTP/1.1 \(status)\r\nContent-Type: \(self.mime)\r\nAccept-Ranges: bytes\r\n"
                + "Access-Control-Allow-Origin: *\r\nAccess-Control-Allow-Headers: Range\r\n"
                + "Access-Control-Allow-Methods: GET, HEAD, OPTIONS\r\nCache-Control: no-store\r\n"
                + extra + "Content-Length: \(span.count)\r\nConnection: close\r\n\r\n"
            self.send(connection, Data(header.utf8), remaining: request[0] == "GET" ? span : 0..<0)
        }
    }

    private func send(_ connection: NWConnection, _ data: Data, remaining: Range<Int64>) {
        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            guard error == nil, !remaining.isEmpty, let file = self.file else { return self.close(connection) }
            do {
                try file.seek(toOffset: UInt64(remaining.lowerBound))
                guard let bytes = try file.read(upToCount: min(65536, remaining.count)), !bytes.isEmpty else {
                    return self.close(connection)
                }
                self.send(connection, bytes, remaining: (remaining.lowerBound + Int64(bytes.count))..<remaining.upperBound)
            } catch { self.close(connection) }
        })
    }
}
#endif
