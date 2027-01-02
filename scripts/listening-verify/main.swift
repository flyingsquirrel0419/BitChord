import Foundation

/// The genre lookup needs Last.fm and a cache folder; Replay only asks whether
/// it is on. Stubbed so this check is the store and nothing else.
enum ArtistFacts {
    static var genresEnabled = false
}

// What Replay's "This Week" is allowed to say, without a real library.
//
// Two failures this exists to catch, both silent:
//
// 1. **A day that starts with the month's totals.** The per-day row is built
//    from the track's running aggregate; copying it whole gave the second day of
//    a track every minute the first day had already accrued, so a week reported
//    more listening than happened.
// 2. **A week that only looks inside one month.** Month buckets are the storage
//    unit, and a calendar week begins mid-month, so a Thursday can belong to a
//    week whose Monday is in the previous month — and to a different file.
//
// Run: scripts/check-listening.sh

var failures = 0

func check(_ label: String, _ condition: Bool) {
    if condition {
        print("  ok   \(label)")
    } else {
        print("  FAIL \(label)")
        failures += 1
    }
}

/// Samples a track the way the playback tick does: one call every four seconds,
/// the first of which only notes the new track. Ten calls leave 36 seconds and
/// one counted play on that day.
func play(_ store: ListeningStore, id: String = "vid1", title: String = "Yellow",
          on day: Date) {
    for step in 0..<10 {
        store.onSample(
            id: id, title: title, artist: "Coldplay", album: "Parachutes",
            albumId: "album", artistId: "artist", art: nil, duration: 60,
            at: day.addingTimeInterval(Double(step) * 4)
        )
    }
    store.onStopped()
}

func day(_ year: Int, _ month: Int, _ dayOfMonth: Int, hour: Int = 20) -> Date {
    var components = DateComponents()
    components.year = year
    components.month = month
    components.day = dayOfMonth
    components.hour = hour
    return Calendar.current.date(from: components)!
}

func near(_ a: Double, _ b: Double, _ tolerance: Double = 1) -> Bool {
    abs(a - b) <= tolerance
}

ListeningStore.persistenceDisabled = true

/// A store with an empty library of its own. Each case gets one: they share a
/// disk folder otherwise, and a case that rolls a month over writes the month it
/// leaves behind, which the next case would read.
func withStore(_ body: (ListeningStore) -> Void) {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("bitchord-listening-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    ListeningStore.folderOverride = folder
    defer { try? FileManager.default.removeItem(at: folder) }
    body(ListeningStore())
}

func checkYearBoundarySummary(_ store: ListeningStore, _ phase: String,
                              _ period: ListeningPeriod, _ now: Date,
                              _ ms: Double, _ plays: Int, _ ids: Set<String>) {
    let s = store.summary(period: period, now: now)
    check("\(phase) \(period.rawValue) \(ListeningStore.monthKey(now)) time/plays",
          near(s.totalMs, ms) && s.totalPlays == plays)
    check("\(phase) \(period.rawValue) song IDs and count",
          Set(s.songs.map(\.id)) == ids && s.distinctSongs == ids.count)
    check("\(phase) \(period.rawValue) artist/album/hour totals",
          near(s.artists.reduce(0) { $0 + $1.ms }, ms)
          && near(s.albums.reduce(0) { $0 + $1.ms }, ms)
          && near(s.hourOfDay.reduce(0, +), ms))
}

func checkYearBoundaryPeriods(_ store: ListeningStore, _ phase: String) {
    let decQuery = day(2026, 12, 31, hour: 23).addingTimeInterval(59 * 60 + 59)
    let janQuery = day(2027, 1, 1, hour: 20)
    checkYearBoundarySummary(store, phase, .thisMonth, decQuery, 96_000, 2, ["shared", "dec-only"])
    checkYearBoundarySummary(store, phase, .thisMonth, janQuery, 72_000, 2, ["shared", "jan-only"])
    checkYearBoundarySummary(store, phase, .thisYear, decQuery, 168_000, 4,
                             ["jan-2026", "nov-only", "shared", "dec-only"])
    checkYearBoundarySummary(store, phase, .thisYear, janQuery, 72_000, 2, ["shared", "jan-only"])
    checkYearBoundarySummary(store, phase, .allTime, janQuery, 240_000, 6,
                             ["jan-2026", "nov-only", "shared", "dec-only", "jan-only"])
    let all = store.summary(period: .allTime, now: janQuery)
    let shared = all.songs.first { $0.id == "shared" }
    check("\(phase) shared track is merged once across years",
          near(shared?.ms ?? -1, 72_000) && shared?.plays == 2)
}

// A separate invocation verifies that the saved month files, not the parent
// process's in-memory bucket, are sufficient to restore Replay.
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--verify-year-boundary-reopen" {
    ListeningStore.folderOverride = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    ListeningStore.persistenceDisabled = true
    checkYearBoundaryPeriods(ListeningStore(), "fresh process")
    exit(failures == 0 ? 0 : 1)
}

print("listening store")

withStore { _ in
    let folder = ListeningStore.folderOverride!
    var track = ListeningStore.Track(id: "cached", title: "Older title", artist: "Artist", album: nil,
        albumId: nil, artistId: nil, art: "https://art.invalid/old", ms: 1, plays: 1, last: 100)
    let older = ListeningStore.StoredBucket(month: "2026-01", tracks: [track])
    track.title = "Current title"; track.art = "https://art.invalid/current"; track.last = 200
    let newer = ListeningStore.StoredBucket(month: "2026-02", tracks: [track])
    let first = folder.appendingPathComponent("2026-01.json"), second = folder.appendingPathComponent("2026-02.json")
    let firstBytes = try! JSONEncoder().encode(older), secondBytes = try! JSONEncoder().encode(newer)
    try! firstBytes.write(to: first); try! secondBytes.write(to: second)
    let snapshot = ListeningStore.savedTrackMetadata()
    check("offline artwork migration reads the latest saved track metadata", snapshot["cached"]?.title == track.title && snapshot["cached"]?.art == track.art)
    check("background metadata snapshot leaves listening files unchanged", (try! Data(contentsOf: first)) == firstBytes && (try! Data(contentsOf: second)) == secondBytes)
}

// A week that begins in March and ends in April: Monday 30 March 2026 through
// Thursday 2 April 2026.
let thursday = day(2026, 4, 2)
let monday = day(2026, 3, 30)
let tuesday = day(2026, 3, 31)
let previousWeek = day(2026, 3, 20)

withStore { store in
    play(store, on: monday)
    play(store, on: tuesday)

    let week = store.summary(period: .thisWeek, now: thursday)

    // 36 seconds each day, and one play each day. The bug this guards against
    // starts Tuesday with Monday's total, which reads as 108 seconds.
    check("two days are 72 seconds, not three days' worth", near(week.totalMs, 72_000))
    check("two plays", week.totalPlays == 2)
    check("the song has both days", near(week.songs.first?.ms ?? 0, 72_000))
    check("the song has both plays", week.songs.first?.plays == 2)
    check("one song, not one per day", week.distinctSongs == 1)
    check("an artist from both days", near(week.artists.first?.ms ?? 0, 72_000))
}

withStore { store in
    func sample(_ seconds: Int) {
        store.onSample(id: "same", title: "Song", artist: "Artist", album: nil,
                       albumId: nil, artistId: nil, art: nil, duration: 60,
                       at: monday.addingTimeInterval(Double(seconds)))
    }
    for start in [0, 60] {
        store.beginPlayback()
        for second in 0...36 { sample(start + second) }
    }
    check("each qualified repeat counts", store.summary().totalPlays == 2)
    check("no elapsed time between laps", near(store.summary().totalMs, 72_000))
}

// The week reaches across the month boundary: Tuesday's listening is in March's
// file and Thursday's in April's.
withStore { store in
    play(store, on: tuesday)
    play(store, on: thursday)
    let week = store.summary(period: .thisWeek, now: thursday)
    check("a week crossing months counts both sides", near(week.totalMs, 72_000))
    check("and both plays", week.totalPlays == 2)
}

withStore { store in
    func sample(_ seconds: Int) {
        store.onSample(id: "same", title: "Song", artist: "Artist", album: nil,
                       albumId: nil, artistId: nil, art: nil, duration: 60,
                       at: monday.addingTimeInterval(Double(seconds)))
    }
    for second in 0...20 { sample(second) }
    store.suspendSampling()
    for second in 120...130 { sample(second) }
    check("resume excludes paused time", near(store.summary().totalMs, 30_000))
    check("resume preserves play progress", store.summary().totalPlays == 1)
    store.suspendSampling()
    for second in 200...236 { sample(second) }
    check("resume preserves counted play", store.summary().totalPlays == 1)
}

// Listening before the week started is not part of it.
withStore { store in
    play(store, on: previousWeek)
    play(store, on: monday)
    let week = store.summary(period: .thisWeek, now: thursday)
    let month = store.summary(period: .thisMonth, now: thursday)
    let year = store.summary(period: .thisYear, now: thursday)
    check("the week leaves out last week", near(week.totalMs, 36_000))
    check("the month is April only", near(month.totalMs, 0))
    check("the year has everything", near(year.totalMs, 72_000))
}

withStore { store in
    play(store, on: monday)
    var delayed: DispatchWorkItem?
    store.capturePersist = { delayed = $0 }
    ListeningStore.persistenceDisabled = false
    store.persist()
    ListeningStore.persistenceDisabled = true
    play(store, on: tuesday)
    play(store, on: thursday)
    delayed!.perform()
    let file = ListeningStore.folderOverride!.appendingPathComponent("2026-03.json")
    let saved = try! JSONDecoder().decode(ListeningStore.StoredBucket.self, from: Data(contentsOf: file))
    check("late writer cannot truncate March", near(saved.days.values.reduce(0, +), 72_000))
}

// A sample repeated on one day keeps adding to that day, not to the month's copy.
withStore { store in
    play(store, on: monday)
    play(store, on: monday.addingTimeInterval(3600))
    let week = store.summary(period: .thisWeek, now: thursday)
    check("two sessions in one day are 72 seconds", near(week.totalMs, 72_000))
}

withStore { store in
    var writer: DispatchWorkItem?
    store.capturePersist = { writer = $0 }
    ListeningStore.persistenceDisabled = false
    for tick in 0...240 {
        store.onSample(id: "sample", title: "Song", artist: "Artist", album: nil,
                       albumId: nil, artistId: nil, art: nil, duration: 60,
                       at: monday.addingTimeInterval(Double(tick) / 4))
    }
    ListeningStore.persistenceDisabled = true
    check("one snapshot while the writer is busy", writer != nil && store.persistSnapshotCount == 1)
    check("all quarter-second samples recorded", near(store.summary().totalMs, 60_000))
}

// The week has an hour histogram of its own, built from its days alone: last
// week's evening listening is not this week's peak.
withStore { store in
    play(store, on: previousWeek.addingTimeInterval(20 * 3600))
    play(store, on: tuesday.addingTimeInterval(9 * 3600))
    let week = store.summary(period: .thisWeek, now: thursday)
    let hour = Calendar.current.component(.hour, from: tuesday.addingTimeInterval(9 * 3600))
    check("the week's hours are its own", near(week.hourOfDay.reduce(0, +), 36_000))
    check("and peak where it was played", week.hourOfDay.indices.max(by: { week.hourOfDay[$0] < week.hourOfDay[$1] }) == hour)
}

// Exercise both a legacy month array and the envelope used by encrypted backups.
withStore { store in
    typealias Month = ListeningStore.StoredBucket
    let folder = ListeningStore.folderOverride!
    let key = ListeningStore.monthKey()
    let old = folder.appendingPathComponent("2001-01.json")
    let current = folder.appendingPathComponent("\(key).json")
    let first = folder.appendingPathComponent("2002-01.json")
    let original = try! JSONEncoder().encode(Month(month: "2001-01", days: [1: 4000]))
    try! original.write(to: old)
    play(store, id: "original", on: Date().addingTimeInterval(-60))
    let songs = store.summary().songs.map(\.id)
    let replacement = [Month(month: "2002-01", days: [1: 5000]), Month(month: key, days: [1: 6000])]
    let raw = try! JSONEncoder().encode(replacement)
    let envelope = try! JSONSerialization.data(withJSONObject: [
        "version": 2, "months": JSONSerialization.jsonObject(with: raw)
    ])
    func intact() -> Bool {
        (try? Data(contentsOf: old)) == original && !FileManager.default.fileExists(atPath: first.path)
            && store.summary().songs.map(\.id) == songs
    }
    for (data, legacy) in [(raw, true), (envelope, false)] {
        var attempts = 0
        var applied = false
        store.beforeRestoreWrite = { _ in
            attempts += 1
            if attempts == 2 { throw POSIXError(.ENOSPC) }
        }
        do {
            try store.importJSON(data, allowLegacy: legacy) { applied = true; return true }
            check("disk full must fail", false)
        } catch ListeningStore.RestoreFailure.storage {
            check("second write failed before source changes, legacy=\(legacy)", attempts == 2 && !applied)
            check("disk and in-memory history survive ENOSPC", intact())
        } catch { check("storage error reported", false) }
    }
    // Also exercise a real Foundation write failure by blocking the second destination.
    var blocked: URL?
    store.beforeRestoreWrite = { file in
        if file.lastPathComponent == "\(key).json" {
            blocked = file
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        }
    }
    check("failed atomic write aborts restore", (try? store.importJSON(envelope)) == nil && intact())
    check("failed staging folder removed", blocked.map {
        !FileManager.default.fileExists(atPath: $0.deletingLastPathComponent().path)
    } == true)
    store.beforeRestoreWrite = nil
    do {
        try store.importJSON(envelope, allowLegacy: false) { false }
        check("source failure must fail", false)
    } catch ListeningStore.RestoreFailure.sources {
        check("source failure rolls back the entire folder", intact())
    } catch { check("source error reported", false) }
    for bad in [[replacement[0], replacement[0]], [Month(month: "2002-13")], []] {
        let data = try! JSONEncoder().encode(bad)
        check("reject invalid months without changes", (try? store.importJSON(data)) == nil && intact())
    }
    var delayed: DispatchWorkItem?
    store.capturePersist = { delayed = $0 }
    ListeningStore.persistenceDisabled = false
    store.persist()
    ListeningStore.persistenceDisabled = true
    try! store.importJSON(envelope, allowLegacy: false)
    delayed!.perform()
    let saved = try! JSONDecoder().decode(Month.self, from: Data(contentsOf: current))
    check("delayed autosave cannot overwrite the restored month", saved.days == replacement[1].days && saved.tracks.isEmpty)
    check("successful retry replaces all months", !FileManager.default.fileExists(atPath: old.path)
          && FileManager.default.fileExists(atPath: first.path) && FileManager.default.fileExists(atPath: current.path))
    check("successful retry updates memory", store.summary().songs.isEmpty)
}

// Exercise #140 and #142 together at the calendar-year boundary. Keep the
// actual wall clock unchanged; every recorded sample and Replay query uses
// explicit dates. The captured work item stands in for a blocked disk writer.
do {
    let defaults = UserDefaults.standard
    let mirrorKey = "listening_stats_v1"
    let savedDefault = defaults.object(forKey: mirrorKey)
    let savedDisabled = ListeningStore.persistenceDisabled
    let savedFolder = ListeningStore.folderOverride
    defaults.removeObject(forKey: mirrorKey)
    ListeningStore.persistenceDisabled = true
    defer {
        if let savedDefault { defaults.set(savedDefault, forKey: mirrorKey) }
        else { defaults.removeObject(forKey: mirrorKey) }
        ListeningStore.persistenceDisabled = savedDisabled
        ListeningStore.folderOverride = savedFolder
    }

    // Drive the real main-queue completion and two-second cooldown. A bounded
    // wait makes a lost callback a test failure, rather than hanging CI.
    func waitForMain(_ condition: () -> Bool) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        while !condition(), ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        return condition()
    }

    let jan26 = day(2026, 1, 1)
    let nov26 = day(2026, 11, 30)
    let dec30 = day(2026, 12, 30)
    let dec31 = day(2026, 12, 31, hour: 23).addingTimeInterval(58 * 60)
    let jan1 = day(2027, 1, 1, hour: 0)
    let janQuery = day(2027, 1, 1, hour: 20)
    let decQuery = day(2026, 12, 31, hour: 23).addingTimeInterval(59 * 60 + 59)

    withStore { store in
        let folder = ListeningStore.folderOverride!
        let decFile = folder.appendingPathComponent("2026-12.json")
        let janFile = folder.appendingPathComponent("2027-01.json")
        func readMonth(_ file: URL) -> ListeningStore.StoredBucket? {
            guard let data = try? Data(contentsOf: file) else { return nil }
            return try? JSONDecoder().decode(ListeningStore.StoredBucket.self, from: data)
        }

        // January 2026 distinguishes calendar years even when the month
        // number is identical. November distinguishes a year from one month.
        play(store, id: "jan-2026", on: jan26)
        play(store, id: "nov-only", on: nov26)
        play(store, id: "shared", on: dec30)
        var writers: [DispatchWorkItem] = []
        store.capturePersist = { writers.append($0) }
        ListeningStore.persistenceDisabled = false
        store.persist() // old December snapshot: only 36 seconds

        // 240 quarter-second updates, exactly like the #142 stress fixture.
        for tick in 0...240 {
            store.onSample(id: "dec-only", title: "December", artist: "Artist",
                           album: "Album", albumId: "dec-album", artistId: "dec-artist",
                           art: nil, duration: 60,
                           at: dec31.addingTimeInterval(Double(tick) / 4))
        }
        store.onStopped()
        play(store, id: "shared", on: jan1)
        check("year boundary: one snapshot while December writer is held",
              writers.count == 1 && store.persistSnapshotCount == 1)
        guard let oldWriter = writers.first else {
            ListeningStore.persistenceDisabled = true
            return
        }
        let sealed = try? Data(contentsOf: decFile)
        let december = readMonth(decFile)
        check("year boundary: December sealed with both sessions",
              december?.month == "2026-12"
              && december?.days == [30: 36_000, 31: 60_000]
              && near(december?.tracks.reduce(0) { $0 + $1.ms } ?? -1, 96_000)
              && december?.tracks.reduce(0) { $0 + $1.plays } == 2)
        check("year boundary: December day tracks and hours persisted",
              near(december?.dayTracks?["2026-12-31"]?.reduce(0) { $0 + $1.ms } ?? -1, 60_000)
              && near(december?.dayHours?["2026-12-31"]?.reduce(0, +) ?? -1, 60_000))

        // On a host whose actual date is January 2027, the initial rollover
        // may already have sealed an empty January file. Compare bytes rather
        // than assuming it did not exist before the simulated date change.
        let januaryBefore = try? Data(contentsOf: janFile)
        oldWriter.perform() // #140 must invalidate the old generation/mirror
        check("year boundary: late December writer cannot change sealed JSON",
              sealed != nil && (try? Data(contentsOf: decFile)) == sealed)
        check("year boundary: obsolete writer cannot write legacy mirror",
              defaults.data(forKey: mirrorKey) == nil)
        check("year boundary: January has not been written by stale writer",
              (try? Data(contentsOf: janFile)) == januaryBefore)

        // The writer's completion runs first (FIFO on the main queue), starts
        // the cooldown, then this session arrives before the next snapshot.
        var cooldownPlayed = false
        DispatchQueue.main.async {
            play(store, id: "jan-only", on: jan1.addingTimeInterval(3600))
            check("year boundary: no eager snapshot during cooldown",
                  writers.count == 1 && store.persistSnapshotCount == 1)
            cooldownPlayed = true
        }
        check("year boundary: main queue processed cooldown session", waitForMain { cooldownPlayed })
        check("year boundary: dirty January coalesces into a second snapshot",
              waitForMain { writers.count >= 2 })
        check("year boundary: exactly two snapshots through cooldown",
              writers.count == 2 && store.persistSnapshotCount == 2)

        // No further samples. Disable persistence before checking summaries
        // (summary itself calls persist), so they cannot queue a third write.
        ListeningStore.persistenceDisabled = true
        checkYearBoundaryPeriods(store, "live")
        guard writers.count == 2 else { return }
        writers[1].perform()
        var drained = false
        DispatchQueue.main.async { drained = true }
        check("year boundary: follow-up writer completion drained", waitForMain { drained })
        let january = readMonth(janFile)
        check("year boundary: January writer saves both sessions",
              january?.month == "2027-01" && january?.days == [1: 72_000]
              && near(january?.tracks.reduce(0) { $0 + $1.ms } ?? -1, 72_000)
              && january?.tracks.reduce(0) { $0 + $1.plays } == 2
              && Set(january?.tracks.map(\.id) ?? []) == ["shared", "jan-only"])
        check("year boundary: January day tracks and hours persisted",
              near(january?.dayTracks?["2027-01-01"]?.reduce(0) { $0 + $1.ms } ?? -1, 72_000)
              && near(january?.dayHours?["2027-01-01"]?.reduce(0, +) ?? -1, 72_000))
        check("year boundary: December remains unchanged after January save",
              sealed != nil && (try? Data(contentsOf: decFile)) == sealed)
        let mirror = defaults.data(forKey: mirrorKey).flatMap {
            try? JSONDecoder().decode(ListeningStore.Bucket.self, from: $0)
        }
        check("year boundary: legacy mirror contains both years exactly once",
              mirror?.days == ["2026-01-01": 36_000, "2026-11-30": 36_000,
                               "2026-12-30": 36_000, "2026-12-31": 60_000,
                               "2027-01-01": 72_000]
              && near(mirror?.tracks.values.reduce(0) { $0 + $1.ms } ?? -1, 240_000)
              && mirror?.tracks.values.reduce(0) { $0 + $1.plays } == 6)

        // Simulate an app relaunch by opening a fresh store from the same
        // folder; no playback or persistence from the original store follows.
        let reopened = ListeningStore()
        checkYearBoundaryPeriods(reopened, "reopened")
        // Also relaunch the check executable as a separate process. Its
        // read-only mode bypasses the rest of the tests and exits nonzero on
        // any incorrect monthly/annual/all-time result.
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        child.arguments = ["--verify-year-boundary-reopen", folder.path]
        child.standardOutput = FileHandle.standardOutput
        child.standardError = FileHandle.standardError
        do {
            try child.run()
            child.waitUntilExit()
            check("year boundary: fresh process recovers all Replay periods",
                  child.terminationReason == .exit && child.terminationStatus == 0)
        } catch {
            check("year boundary: launch recovery subprocess (\(error))", false)
        }
    }

    // The fixture wrote a legacy mirror; do not let it migrate into another
    // test folder. Also cover a single uninterrupted track through midnight:
    // by the store's existing policy each delta belongs to its ending sample.
    defaults.removeObject(forKey: mirrorKey)
    withStore { store in
        let start = jan1.addingTimeInterval(-16)
        for step in 0...9 {
            store.onSample(id: "midnight", title: "Midnight", artist: "Artist",
                           album: "Album", albumId: "album", artistId: "artist",
                           art: nil, duration: 60, at: start.addingTimeInterval(Double(step) * 4))
        }
        store.onStopped()
        checkYearBoundarySummary(store, "midnight", .thisYear, decQuery, 12_000, 0, ["midnight"])
        checkYearBoundarySummary(store, "midnight", .thisYear, janQuery, 24_000, 1, ["midnight"])
        checkYearBoundarySummary(store, "midnight", .allTime, janQuery, 36_000, 1, ["midnight"])
    }
}

print("")
if failures == 0 {
    print("all listening checks passed")
} else {
    print("\(failures) listening checks failed")
    exit(1)
}
