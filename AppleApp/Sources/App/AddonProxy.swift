import Foundation

struct AddonProxy: Codable, Equatable {
    enum Kind: String, Codable { case off, http, socks5 }
    var kind = Kind.off
    var host = ""
    var port = ""
    var username = ""
    var password = ""

    var valid: Bool {
        guard kind != .off else { return true }
        guard let number = UInt16(port), number > 0, port.allSatisfy({ $0.isNumber }),
              !host.isEmpty, host.utf8.count <= 253,
              username.isEmpty == password.isEmpty,
              username.utf8.count <= 255, password.utf8.count <= 255,
              !username.contains(":"), !(username + password).unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return false }
        if host.contains(":") {
            var address = in6_addr()
            return !host.utf8.contains(0) && inet_pton(AF_INET6, host, &address) == 1
        }
        return host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            (1...63).contains(label.count) && label.first != "-" && label.last != "-" &&
            label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }
}

#if canImport(BitChordShared)
import BitChordShared
import Network

final class AddonProxyTransport: AddonProxyBridgeImpl {
    static let shared = AddonProxyTransport()
    private let lock = NSLock()
    private var probes: [String: AddonProxy] = [:]

    static func mediaKey(_ id: String?) throws -> String {
        guard let id else { return "" }
        guard let key = SourceResolverBridge.shared.mediaProxyKey(configId: id) else {
            throw URLError(.resourceUnavailable)
        }
        return key
    }

    func stage(_ proxy: AddonProxy, testing: Bool) -> String? {
        guard proxy.valid else { return nil }
        guard proxy.kind != .off else { return "" }
        let key = UUID().uuidString
        if testing {
            lock.withLock { probes[key] = proxy }
        } else {
            guard let data = try? JSONEncoder().encode(proxy),
                  Keychain.put("addon-proxy." + key, String(decoding: data, as: UTF8.self)) else { return nil }
        }
        return key
    }

    func endProbe(_ key: String) {
        lock.withLock { probes[key] = nil }
    }

    func load(_ key: String) -> AddonProxy? {
        guard !key.isEmpty else { return AddonProxy() }
        if let draft = lock.withLock({ probes[key] }) { return draft }
        guard let value = Keychain.get("addon-proxy." + key),
              let proxy = try? JSONDecoder().decode(AddonProxy.self, from: Data(value.utf8)),
              proxy.valid, proxy.kind != .off else { return nil }
        return proxy
    }

    func configure(key: String, session: Any) -> Bool {
        guard let configuration = session as? URLSessionConfiguration,
              let proxy = load(key), proxy.kind != .off,
              let number = UInt16(proxy.port), let port = NWEndpoint.Port(rawValue: number) else { return false }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(proxy.host), port: port)
        var route = proxy.kind == .http
            ? ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
            : ProxyConfiguration(socksv5Proxy: endpoint)
        route.allowFailover = false
        if !proxy.username.isEmpty {
            route.applyCredential(username: proxy.username, password: proxy.password)
        }
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.proxyConfigurations = [route]
        return true
    }
}
#endif
