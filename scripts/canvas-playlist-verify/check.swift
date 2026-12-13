import Foundation

@main
struct Verify {
    static func main() async throws {
        let root = URL(string: "https://example.org/master.m3u8")!
        let master = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=600000,RESOLUTION=360x480
        skip.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=720x960
        skip720.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=1800000,RESOLUTION=1080x1440
        clip.m3u8
        """
        let movie = try await CanvasPlaylist.movie(root) { url, bytes, _ in
            if url == root { return (Data(master.utf8), root) }
            let file = URL(fileURLWithPath: url.lastPathComponent)
            let data = try Data(contentsOf: file)
            return (bytes.map { data.subdata(in: $0) } ?? data, url)
        }
        try movie.write(to: URL(fileURLWithPath: "movie.mp4"))
        for extra in ["", "#EXT-X-KEY:METHOD=AES-128\n#EXT-X-ENDLIST", "#EXT-X-DISCONTINUITY\n#EXT-X-ENDLIST"] {
            do {
                _ = try await CanvasPlaylist.movie(root) { url, _, _ in
                    precondition(url == root)
                    return (Data("#EXTM3U\n#EXT-X-MAP:URI=\"init.mp4\"\npart.m4s\n\(extra)".utf8), root)
                }
                fatalError("Accepted unsupported playlist")
            } catch CanvasPlaylist.Failure.unsupported {}
        }
    }
}
