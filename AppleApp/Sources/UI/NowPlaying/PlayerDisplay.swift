import Foundation

/// Read-only presentation. Keep the listener's paused queue and playback
/// clock out of the room, and never persist a remote row as a local song.
extension PlaybackController {
    var followsRoom: Bool {
        #if os(iOS)
        DirectListening.shared.following
        #else
        false
        #endif
    }

    var playerTrack: QueueEntry? {
        #if os(iOS)
        if followsRoom {
            let room = DirectListening.shared
            guard var entry = room.songs.first?.displayEntry else { return nil }
            entry.thumbnailUrl = nil
            entry.artworkData = room.coverData
            return entry
        }
        #endif
        return current
    }

    func playerLyricPosition(at now: Date) -> Double {
        #if os(iOS)
        if followsRoom { return DirectListening.shared.lyricPosition(at: now) }
        #endif
        return livePosition(at: now)
    }

    var playerLiked: Bool {
        guard followsRoom else { return isLiked }
        _ = LikeStore.shared.epoch
        guard let id = playerTrack?.videoId else { return false }
        return LibraryActions.cachedLike(id) == "LIKE"
    }

    func togglePlayerLike() {
        guard let id = playerTrack?.videoId else { return }
        toggleLike(videoId: id)
    }

    var playerPlaying: Bool {
        #if os(iOS)
        if followsRoom { return DirectListening.shared.playing }
        #endif
        return isPlaying
    }

    var playerBuffering: Bool {
        #if os(iOS)
        if followsRoom { return DirectListening.shared.buffering }
        #endif
        return isBuffering
    }

    var playerPosition: Double {
        #if os(iOS)
        if followsRoom { return DirectListening.shared.position }
        #endif
        return position
    }

    var playerDuration: Double {
        #if os(iOS)
        if followsRoom { return DirectListening.shared.duration }
        #endif
        return duration
    }

    var playerLocked: Bool {
        #if os(iOS)
        followsRoom && !DirectListening.shared.canControl
        #else
        false
        #endif
    }

    var playerCanSkip: Bool {
        #if os(iOS)
        if followsRoom { return !playerLocked && DirectListening.shared.hasNext }
        #endif
        return canPlayNext
    }

    var playerCanGoBack: Bool {
        #if os(iOS)
        if followsRoom { return !playerLocked && DirectListening.shared.hasPrevious }
        #endif
        return canPlayPrevious
    }
}

#if os(iOS)
extension DirectSong {
    var displayEntry: QueueEntry {
        if kind == .youtube {
            return .youtube(videoId: id, title: title, artist: artist,
                            thumbnailUrl: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")
        }
        return QueueEntry(id: "room:\(kind.rawValue):\(artist):\(title)", title: title,
                          artist: artist, source: "", thumbnailUrl: nil, durationText: nil,
                          albumName: nil, artworkData: nil, isLocal: true)
    }
}
#endif
