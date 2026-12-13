import Foundation

/// A short, finite fragmented MP4 clip. AVPlayer plays the playlist directly,
/// while Now Playing requires the initialization box and fragments in one file.
enum CanvasPlaylist {
    enum Failure: Error { case unsupported, invalid, tooLarge }
    static let limit = 32 * 1024 * 1024
    typealias Fetch = (URL, Range<Int>?, Int) async throws -> (Data, URL)

    static func movie(_ url: URL, fetch: Fetch) async throws -> Data {
        var next = url
        for _ in 0..<3 {
            let (bytes, base) = try await fetch(next, nil, 256 * 1024)
            let lines = String(decoding: bytes, as: UTF8.self).split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard lines.first == "#EXTM3U" else { throw Failure.invalid }
            func resolve(_ value: String) throws -> URL {
                guard let result = URL(string: value, relativeTo: base)?.absoluteURL,
                      result.scheme == "https", result.user == nil, result.password == nil,
                      result.host != nil else { throw Failure.invalid }
                return result
            }
            var variants: [(Int, URL)] = []
            for (i, line) in lines.enumerated() where line.hasPrefix("#EXT-X-STREAM-INF:") {
                guard i + 1 < lines.count, !lines[i+1].hasPrefix("#"),
                      let value = line.components(separatedBy: "RESOLUTION=").dropFirst().first,
                      let width = Int(value.prefix(while: { $0.isNumber })), (1...8192).contains(width)
                else { continue }
                variants.append((width, try resolve(lines[i+1])))
            }
            if let best = variants.min(by: { abs($0.0 - 1080) < abs($1.0 - 1080) }) {
                next = best.1
                continue
            }
            guard lines.contains("#EXT-X-ENDLIST"),
                  !lines.contains(where: { $0.hasPrefix("#EXT-X-KEY:") || $0 == "#EXT-X-DISCONTINUITY" })
            else { throw Failure.unsupported }
            var parts: [(URL, Range<Int>?)] = []
            var pending: String?
            func add(_ location: String, _ spec: String?) throws {
                let resource = try resolve(location)
                var range: Range<Int>?
                if let spec {
                    let fields = spec.components(separatedBy: "@")
                    let previous = parts.last
                    let offset = fields.count == 2 ? Int(fields[1]) :
                        (previous?.0 == resource ? previous?.1?.upperBound : nil)
                    guard fields.count <= 2, let count = Int(fields[0]), (1...limit).contains(count),
                          let offset, offset >= 0, offset <= Int.max - count else { throw Failure.invalid }
                    range = offset..<(offset + count)
                }
                parts.append((resource, range))
            }
            for line in lines {
                if line.hasPrefix("#EXT-X-MAP:") {
                    let attrs = line.components(separatedBy: "\"")
                    guard parts.isEmpty, attrs.count >= 3, attrs[0].hasSuffix("URI=") else { throw Failure.unsupported }
                    try add(attrs[1], attrs.count >= 5 && attrs[2].hasSuffix("BYTERANGE=") ? attrs[3] : nil)
                } else if line.hasPrefix("#EXT-X-BYTERANGE:") {
                    pending = String(line.dropFirst("#EXT-X-BYTERANGE:".count))
                } else if !line.hasPrefix("#") {
                    guard !parts.isEmpty, parts.count <= 64 else { throw Failure.unsupported }
                    try add(line, pending)
                    pending = nil
                }
            }
            guard parts.count > 1, pending == nil else { throw Failure.invalid }
            var movie = Data()
            for (resource, range) in parts {
                try Task.checkCancellation()
                let left = limit - movie.count
                guard left > 0, (range?.count ?? 0) <= left else { throw Failure.tooLarge }
                let (data, _) = try await fetch(resource, range, left)
                guard !data.isEmpty, data.count <= left, range == nil || range?.count == data.count
                else { throw Failure.invalid }
                movie.append(data)
            }
            return movie
        }
        throw Failure.unsupported
    }
}
