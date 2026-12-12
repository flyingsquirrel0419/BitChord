import Foundation
@main struct Check {
    static func main() throws {
        let url = "https://i.ytimg.com/vi/fC3bOM8whxA/hqdefault.jpg"
        let payload = #"{"op":3,"d":{"activities":[{"application_id":"1411019391843172514","details":"High Forever","assets":{"large_image":"\#(url)","large_text":"Album"}}]}}"#
        let cover = DiscordArtwork(payload)!
        let path = "external/example/https/i.ytimg.com/vi/fC3bOM8whxA/hqdefault.jpg"
        let data = try JSONSerialization.data(withJSONObject: [["url":url,"external_asset_path":path]])
        precondition(cover.path(from: data) == path)
        let result = cover.replacingImage(path:path)!
        let json = try JSONSerialization.jsonObject(with: Data(result.utf8)) as! NSDictionary
        let expected = try JSONSerialization.jsonObject(with: Data(payload.replacingOccurrences(of:url,with:"mp:"+path).utf8)) as! NSDictionary
        precondition(json == expected)
        precondition(cover.path(from: Data("[]".utf8)) == nil)
        precondition(DiscordArtwork(payload.replacingOccurrences(of:url,with:"https://private.example/cover")) == nil)
        precondition(DiscordArtwork(payload.replacingOccurrences(of:url,with:url+"?other"))!.path(from:data) == nil)
        print("Discord artwork checks passed")
    }
}
