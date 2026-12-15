import Foundation

func activity(_ time: Double, now: Double = 10000, title: String = "Track", local: Bool = false,
              art: String? = nil, speed: Double = 1) -> ListeningActivity? {
    ListeningActivity(id: "id", title: title, artist: "Artist", thumbnail: art,
                      local: local, position: time, duration: 100, speed: speed, now: now)
}

let first = activity(10)!
precondition(first.start == 9990000 && first.end == 10090000)
precondition(!activity(11, now: 10001)!.changed(from: first))
precondition(activity(40)!.changed(from: first))
precondition(activity(10, title: "Next")!.changed(from: first))
precondition(activity(10, local: true) == nil)
precondition(activity(10, title: "  ") == nil)
precondition(activity(10, title: String(repeating: "🎧", count: 50))!.title.utf8.count == 128)
precondition(activity(10, speed: 2)!.end == 10045000)
precondition(activity(.nan)!.start == 0 && activity(0, speed: 0)!.end == 0)
let publicArt = "https://i.ytimg.com/vi/abc/default.jpg"
precondition(activity(0, art: publicArt)!.art == publicArt)
for value in ["file:///private", "https://example.org/x", publicArt + "?auth=x",
              "https://user@i.ytimg.com/x", "https://i.ytimg.com.evil.example/x"] {
    precondition(activity(0, art: value)!.art.isEmpty)
}
print("Listening activity checks passed")

func track(_ id: String?, channel: String?) -> ListeningActivity {
    ListeningActivity(id: "item", title: "A&B", artist: "한 + B", thumbnail: "https://private.invalid/?token=demo",
                      local: false, videoID: id, artistID: channel,
                      position: 0, duration: 60, speed: 1, now: 10000)!
}
let direct = track("7CTJcHjkq0E", channel: nil)
precondition(direct.art == "https://i.ytimg.com/vi/7CTJcHjkq0E/hqdefault.jpg")
precondition(direct.artistURL == "https://music.youtube.com/search?q=%ED%95%9C%20%2B%20B")
precondition(track("7CTJcHjkq0E", channel: "UCCF_6PwrZf1u70yghKms3Mw").changed(from: direct))
let addon = track("src:provider::song", channel: "UCbad&url=example.com")
precondition(addon.songURL.hasPrefix("https://music.youtube.com/search?q=A%26B"))
precondition(addon.artistURL == direct.artistURL && addon.art.isEmpty)
print("Discord link checks passed")
