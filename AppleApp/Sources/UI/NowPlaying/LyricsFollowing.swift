/// Programmatic scrolling never starts a browsing session.
enum LyricsFollowing: Equatable {
    case following, scrolling, waiting

    mutating func userScrolled() { self = .scrolling }

    mutating func becameIdle() {
        if self == .scrolling { self = .waiting }
    }

    func canResume(synced: Bool, selecting: Bool) -> Bool {
        self == .waiting && synced && !selecting
    }
}
