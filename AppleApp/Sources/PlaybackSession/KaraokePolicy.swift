// A thermal hold suspends inference without discarding the per-song request.
enum KaraokePolicy {
    enum State { case unavailable, off, cooling, prepare }

    static func state(enabled: Bool, available: Bool, hot: Bool) -> State {
        guard available else { return .unavailable }
        guard enabled else { return .off }
        return hot ? .cooling : .prepare
    }

    static func initialReduction(_ saved: Double, four: Bool, backing: [Double]) -> Double {
        if saved == 0 && (!four || backing.allSatisfy({ $0 == 1 })) { return 0.8 }
        return saved
    }
}
