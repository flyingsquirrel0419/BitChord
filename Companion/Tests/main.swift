import Foundation

let data = Data(#"{"items":[null,{"item":null},{"item":{"type":"track","id":"x","name":"A"}},{"track":{"type":"track","id":"y","name":"B"}},{"type":"playlist","id":"z","name":"C"},{"type":"track","id":"../","name":"D"}],"next":null}"#.utf8)
let page = try JSONDecoder().decode(Page.self, from: data)
precondition(page.entries.map(\.uri) == ["spotify:track:x","spotify:track:y","spotify:playlist:z"])
let url = Shelf.search("R&B").request(10)
precondition(url.absoluteString.contains("q=R%26B"))
precondition(Shelf.playlist("z").request(0).path == "/v1/playlists/z/items")
