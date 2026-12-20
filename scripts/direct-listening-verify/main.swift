import Foundation

let room = DirectInvite()
precondition(DirectInvite(room.link) == room)
precondition(DirectInvite("  " + room.link + "\n") == room)
precondition(DirectInvite(room.link + "x") == nil)
precondition(DirectInvite(room.link.replacingOccurrences(of: "bitchord:", with: "https:")) == nil)
precondition(DirectInvite(String(room.link.split(separator:"#")[0])) == nil)
precondition(DirectInvite().link != room.link)

let track = DirectSong(id: "abcD012_-56", title: "Title", artist: "Artist")
precondition(track.valid)
precondition(!DirectSong(id: "a/path/file", title: "Title", artist: "Artist").valid)
let frame = DirectFrame(songs: [track], playing: true, position: 12)
precondition(frame.valid)
precondition(!DirectFrame(songs: [track], playing: true, position: .nan).valid)
precondition(!DirectFrame(songs: Array(repeating: track, count: 9), playing: true, position: 0).valid)
precondition(RoomCommand(action: .seek, seconds: 120).valid)
precondition(!RoomCommand(action: .seek, seconds: -.infinity).valid)
precondition(RoomCommand(action: .add, song: track).valid)
let local = DirectSong(id: "", title: "Music", artist: "Artist", kind: .library)
precondition(local.valid && !RoomCommand(action: .add, song: local).valid)
precondition(!DirectSong(id: "/path/to/a/file", title: "Song", artist: "Artist", kind: .library).valid)
precondition(RoomCommand(action: .add, song: DirectSong(id: "", title: "Song", artist: "Artist", kind: .addon)).valid)
print("Room state and command checks passed")
precondition(DirectFailure(code: "peer-unavailable", connected: false) == .missing)
precondition(DirectFailure(code: "closed", connected: false) == .refused)
precondition(DirectFailure(code: "closed", connected: true) == .lost)
precondition(DirectFailure(code: "socket-error", connected: false) == .signaling)
precondition(DirectFailure(code: room.link, connected: false).rawValue == "network")
precondition(DirectFailure(code: "timeout", connected: true) == .timeout)
print("Direct failure mapping checks passed")

let jump = RoomCommand(action: .jump, song: local, offset: 1)
precondition(jump.selectedOffset(in: [track, local]) == 1)
precondition(jump.selectedOffset(in: [track, track]) == nil)
precondition(jump.selectedOffset(in: [track]) == nil)
for index in [-1, 0, 8, Int.max] {
    precondition(!RoomCommand(action: .jump, song: track, offset: index).valid)
}
precondition(RoomCommand(action: .playNow, song: track).valid)
precondition(!RoomCommand(action: .playNow, song: local).valid)
let legacy = Data(#"{"songs":[],"playing":false,"position":0,"duration":0}"#.utf8)
let decoded = try JSONDecoder().decode(DirectFrame.self, from: legacy)
precondition(decoded.valid && decoded.supportsSelection == nil)
let current = DirectFrame(songs: [track, local], playing: false, position: 10, duration: 100,
                          buffering: true, hasPrevious: false, hasNext: true, supportsSelection: true)
let updated = try JSONDecoder().decode(DirectFrame.self, from: JSONEncoder().encode(current))
precondition(updated.valid && updated.buffering == true && updated.hasNext == true && updated.hasPrevious == false)
print("Room queue selection and legacy snapshot checks passed")

let anchor = Date(timeIntervalSince1970: 100)
let clock = RoomLyricsClock(anchor: anchor, rate: 1.5)
precondition(clock.position(at: anchor + 0.5, seconds: 5, duration: 30, running: true) == 5.75)
precondition(clock.position(at: anchor + 0.5, seconds: 5, duration: 30, running: false) == 5)
precondition(clock.position(at: anchor + 10, seconds: 5, duration: 30, running: true) == 6.125)
precondition(clock.position(at: anchor - 1, seconds: 5, duration: 30, running: true) == 5)
precondition(clock.position(at: anchor + 0.5, seconds: 29.5, duration: 30, running: true) == 30)
let afterSeek = RoomLyricsClock(anchor: anchor + 1, rate: decoded.rate ?? 1)
precondition(afterSeek.position(at: anchor + 1.25, seconds: 2, duration: 0, running: true) == 2.25)
precondition(!DirectFrame(songs: [track], playing: true, position: 10, rate: .nan).valid)
precondition(!DirectFrame(songs: [track], playing: true, position: 10, rate: 3).valid)
print("Room lyric clock checks passed")

precondition(!room.isPublic)
let openRoom = DirectInvite(isPublic: true)
precondition(DirectInvite(openRoom.link) == openRoom && openRoom.isPublic)
func listing(_ invite: DirectInvite, count: Int, limit: Int) -> PublicRoom {
    PublicRoom(id: invite.room, name: "같이 듣기", link: invite.link, count: count, limit: limit)
}
precondition(listing(openRoom, count: 99, limit: 99).valid)
precondition(!listing(room, count: 1, limit: 99).valid)
precondition(!listing(openRoom, count: 1, limit: 100).valid)
precondition(!listing(openRoom, count: 3, limit: 2).valid)
precondition(!PublicRoom(id: room.room, name: "Test", link: openRoom.link, count: 1, limit: 2).valid)
precondition(!PublicRoom.validName(" \n"))
precondition(DirectFailure(code: "full", connected: false) == .full)
print("Party discovery and capacity checks passed")

for empty in ["", "   ", "\n\t", "\u{3000}"] {
    precondition(PublicRoom.nameError(empty) == "Enter a name for your public party.")
}
precondition(PublicRoom.nameError(String(repeating: "밤", count: 40)) == nil)
precondition(PublicRoom.nameError(String(repeating: "밤", count: 41)) != nil)
precondition(PublicRoom.nameError("two\nlines") != nil)
precondition(PublicRoom.nameError("밤 산책 🎧") == nil)
print("Party name feedback checks passed")

precondition(decoded.cover == nil)
let cover = RoomCover("https://lh3.googleusercontent.com/abC-de_123=w60-h60?extra=test")
precondition(cover?.url == "https://lh3.googleusercontent.com/abC-de_123=w1200-h1200-l90-rj")
var artworkFrame = current
artworkFrame.cover = cover
let restored = try JSONDecoder().decode(DirectFrame.self, from: JSONEncoder().encode(artworkFrame))
precondition(restored.cover == cover && restored.songs == current.songs)
precondition(RoomCover("file:///private/music.jpg") == nil)
precondition(RoomCover("https://lh3.googleusercontent.com.example.org/abcdefgh") == nil)
precondition(RoomCover("https://lh3.googleusercontent.com/abcdefgh/other") == nil)
for invalid in [#"{"host":"example.org","asset":"abcdefgh"}"#,
                #"{"host":"lh3.googleusercontent.com","asset":"abc?query"}"#] {
    let received = try JSONDecoder().decode(RoomCover.self, from: Data(invalid.utf8))
    precondition(received.url == nil)
}
precondition(RoomCover.squareSide(width: 480, height: 360) == 270)
precondition(RoomCover.squareSide(width: 1280, height: 720) == 720)
precondition(RoomCover.squareSide(width: 1200, height: 1200) == 1200)
print("Room cover, legacy thumbnail crop and metadata checks passed")

let revision = UUID()
let window = RoomQueueWindow(revision: revision, count: 5, autoplayStart: 3)
let repeated = DirectFrame(songs: [track, local, local, track, track], playing: true, position: 0, window: window)
let received = try JSONDecoder().decode(DirectFrame.self, from: JSONEncoder().encode(repeated))
precondition(received.valid && received.window == window && decoded.window == nil)
precondition(!DirectFrame(songs: [track], playing: true, position: 0, window: window).valid)
let removeCopy = RoomCommand(action: .remove, offset: 2, revision: revision)
let wire = try JSONEncoder().encode(removeCopy)
let removal = try JSONDecoder().decode(RoomCommand.self, from: wire)
precondition(removal.editOffset(in: window) == 2 && removal.song == nil)
let changed = RoomQueueWindow(revision: UUID(), count: 5, autoplayStart: 3)
precondition(removal.editOffset(in: changed) == nil)
precondition(!RoomCommand(action: .remove, offset: 1).valid)
precondition(!RoomCommand(action: .remove, offset: 1, destination: 2, revision: revision).valid)
for source in [-1, 0, 1, 2, 3, 4, 5, 8, Int.max] {
    let deletion = RoomCommand(action: .remove, offset: source, revision: revision)
    precondition((deletion.editOffset(in: window) != nil) == (1...4).contains(source))
    for target in -1...8 {
        let move = RoomCommand(action: .move, offset: source, destination: target, revision: revision)
        let allowed = [(1,2), (2,1), (3,4), (4,3)].contains { $0 == (source, target) }
        precondition((move.editOffset(in: window) != nil) == allowed)
        precondition(move.editOffset(in: changed) == nil)
    }
}
print("Room queue duplicate, stale revision, cursor and AutoPlay boundary checks passed")

// One request remains ordered even for collections larger than the relay's
// per-second single-command allowance. On an idle player the first entry
// delivered to the local batch insertion is the intended first track.
let ordered = (0..<20).map {
    DirectSong(id: "aaaaaaaaaaa", title: "Track \($0)", artist: "Artist")
}
let batchRequest = RoomCommand(action: .playNextBatch, batch: ordered)
precondition(batchRequest.valid)
let batchWire = try JSONEncoder().encode(batchRequest)
let batchRoundTrip = try JSONDecoder().decode(RoomCommand.self, from: batchWire)
let resolved = await batchRoundTrip.resolvePlayNextBatch { $0.title }
precondition(resolved == ordered.map(\.title) && resolved?.first == "Track 0")
precondition(!RoomCommand(action: .playNextBatch, batch: [track]).valid)
precondition(!RoomCommand(action: .playNextBatch, batch: [track, local]).valid)
precondition(!RoomCommand(action: .playNextBatch, batch: Array(repeating: track, count: 41)).valid)
let large = DirectSong(id: "aaaaaaaaaaa", title: String(repeating: "a", count: 180),
                       artist: String(repeating: "b", count: 180))
precondition(!RoomCommand(action: .playNextBatch, batch: Array(repeating: large, count: 40)).valid)
precondition(!RoomCommand(action: .playNext, song: track, batch: ordered).valid)
precondition(RoomCommand(action: .playNext, song: track).valid)
precondition(decoded.supportsPlayNextBatch == nil)
let advertised = DirectFrame(songs: [], playing: false, position: 0, supportsPlayNextBatch: true)
let advertisedRoundTrip = try JSONDecoder().decode(DirectFrame.self, from: JSONEncoder().encode(advertised))
precondition(advertisedRoundTrip.supportsPlayNextBatch == true)
let addonA = DirectSong(id: "", title: "Addon 1", artist: "Artist", kind: .addon)
let addonB = DirectSong(id: "", title: "Addon 2", artist: "Artist", kind: .addon)
let mixed = RoomCommand(action: .playNextBatch, batch: [addonA, track, addonB])
let mixedResolved = await mixed.resolvePlayNextBatch { item in
    if item.kind == .addon { await Task.yield() }
    return item.title
}
precondition(mixedResolved == [addonA.title, track.title, addonB.title])
let partial: [String]? = await mixed.resolvePlayNextBatch { item in
    item == addonB ? nil : item.title
}
precondition(partial == nil)
print("Direct Listen Together Play Next batch checks passed")
