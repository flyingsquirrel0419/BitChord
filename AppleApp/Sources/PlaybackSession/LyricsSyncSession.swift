#if os(iOS)
import BackgroundTasks
import Observation
import UIKit

/// A finite, explicitly requested job alongside the ordinary lyrics card.
/// Each request has a unique ID so a late launch or cancellation cannot
/// affect a subsequent session.
@Observable @MainActor
final class LyricsSyncSession {
    private var identifier: String?
    private var job: BGTask?
    @ObservationIgnored private var window: LyricsSyncWindow?
    private(set) var message: String?
    private(set) var endDate: Date?
    var requested: Bool { identifier != nil }
    var running: Bool { job != nil }

    @available(iOS 26.0, *)
    func start(ready: Bool) {
        guard !requested, UserDefaults.standard.bool(forKey: LiveLyricsController.extendedKey) else { return }
        guard ready, UIApplication.shared.applicationState == .active else {
            message = "Play a song with synced lyrics and wait for the lyrics card to appear."
            return
        }
        let patterns = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        guard let pattern = patterns?.first(where: { $0.hasSuffix(".lyrics-sync.*") }) else {
            message = "This installation is missing the background sync configuration."
            return
        }
        let id = String(pattern.dropLast()) + UUID().uuidString
        let scheduler = BGTaskScheduler.shared
        guard scheduler.register(forTaskWithIdentifier: id, using: .main, launchHandler: { [weak self] task in
            Task { @MainActor in
                guard let self, self.identifier == id, self.job == nil,
                      let sync = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.job = sync
                sync.expirationHandler = { [weak self] in
                    Task { @MainActor in
                        guard let self, self.identifier == id else { return }
                        self.stop("iOS ended the sync session.")
                    }
                }
                sync.progress.totalUnitCount = Int64(LyricsSyncWindow.duration)
                self.message = "Syncing Lock Screen lyrics."
                PlaybackDebugLog.shared.record("Live Lyrics extended sync started")
            }
        }) else {
            message = "iOS couldn’t register the sync session."
            PlaybackDebugLog.shared.record("Live Lyrics extended sync registration failed")
            return
        }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: "BitChord",
                                                       subtitle: "Syncing Lock Screen lyrics")
        request.strategy = .fail
        identifier = id
        endDate = Date().addingTimeInterval(Double(LyricsSyncWindow.duration))
        window = LyricsSyncWindow(start: ProcessInfo.processInfo.systemUptime)
        message = "Starting sync…"
        do {
            try scheduler.submit(request)
            PlaybackDebugLog.shared.record("Live Lyrics extended sync requested")
        } catch {
            identifier = nil
            endDate = nil
            window = nil
            message = "iOS couldn’t start sync. Try again while playing music."
            PlaybackDebugLog.shared.record("Live Lyrics extended sync rejected errorNumber=\((error as NSError).code)")
        }
    }

    func tick(playing: Bool) {
        guard #available(iOS 26.0, *), requested,
              let step = window?.step(at: ProcessInfo.processInfo.systemUptime,
                                      playing: playing, launched: running) else { return }
        switch step {
        case .syncing(let seconds):
            if let task = job as? BGContinuedProcessingTask, task.progress.completedUnitCount != Int64(seconds) {
                task.progress.completedUnitCount = Int64(seconds)
            }
        case .paused: stop("Sync ended after 30 seconds without playback.")
        case .launchTimeout: stop("iOS didn’t start sync in time. Try again.")
        case .finished:
            (job as? BGContinuedProcessingTask)?.progress.completedUnitCount = Int64(LyricsSyncWindow.duration)
            stop("Sync finished. Tap Play or restart from Lyrics options.", success: true)
        }
    }

    func stop(_ reason: String = "Sync session stopped.", success: Bool = false) {
        guard let id = identifier else { return }
        identifier = nil
        window = nil
        endDate = nil
        message = reason
        if let task = job {
            job = nil
            task.expirationHandler = nil
            task.setTaskCompleted(success: success)
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id)
        }
        PlaybackDebugLog.shared.record("Live Lyrics extended sync ended success=\(success) reason=\(reason)")
    }
}
#endif
