import Foundation
import BitChordShared
import os
#if os(iOS)
import UIKit
#if DEBUG
import AVFoundation
#endif
#else
import AppKit
#endif

// Transport: play/pause, next and previous, repeat, shuffle and seeking.
extension PlaybackController {
    func audioInterruptionBegan() {
        #if os(iOS)
        cancelBluetoothRequest()
        #endif
        debugLog.health(.interruptionBegan)
        guard isPlaying || isBuffering else { return }
        // Interruptions cancel an in-flight load. Carry its requested seek
        // point forward; the initial attempt already consumed the bookmark.
        if state == .buffering,
           let bookmark = InterruptedLoadBookmark.capture(
               entryID: current?.id, position: position,
               loadingGeneration: loadingGeneration, playbackGeneration: playGeneration
           ) {
            restoredStart = bookmark
        }
        pausePlayback(releaseAudioSession: true)
        wasInterrupted = true
    }

    func audioInterruptionEnded(shouldResume: Bool) {
        debugLog.health(.interruptionEnded)
        let resumePending = wasInterrupted
        wasInterrupted = false
        guard resumePending, shouldResume, state == .paused else { return }
        togglePlayPause(recoveringInterruption: true)
    }

    func togglePlayPause() {
        togglePlayPause(recoveringInterruption: false)
    }

    func togglePlayPause(recoveringInterruption: Bool, automaticOutput: String? = nil) {
        #if os(iOS)
        let room = DirectListening.shared
        if room.following && intentSuppression == 0 {
            room.command(room.playing || room.buffering ? .pause : .play)
            return
        }
        #endif
        // A manual Play supersedes interruption recovery. Otherwise the later
        // interruption-ended event can toggle already resumed audio back off.
        wasInterrupted = false
        noteLocalIntent()
        startEngineIfNeeded()
        if state == .buffering {
            // Pausing a track that is still loading keeps the load: the bytes
            // and the resolved URL are the expensive part, and throwing them
            // away made the next tap start from nothing.
            holdAfterLoad = true
            state = .paused
            nowPlaying.updateRate(0, position: position)
            VideoPlayback.shared.transportClockChanged()
            return
        }
        if holdAfterLoad, loadingGeneration == playGeneration {
            holdAfterLoad = false
            state = .buffering
            return
        }
        if current == nil {
            if !queue.isEmpty { loadCurrent(min(playingIndex, queue.count - 1), refreshAutoplay: false) }
            return
        }
        if engineLoadedId != current?.id {
            // Only when it is still the track the position was saved for.
            let start = restoredStart.flatMap { $0.entryId == current?.id ? $0.position : nil }
            restoredStart = nil
            let fresh = recoveryNeedsFreshResolution
            if fresh, let current { streamRecovery.select(current.id, resetAttempts: true) }
            loadCurrent(playingIndex, startAt: start, refreshAutoplay: false, freshResolution: fresh)
            return
        }
        if isPlaying {
            pausePlayback()
        } else {
            // The session may have been interrupted or deactivated while this
            // loaded track was paused. Reactivate it off the main thread before
            // releasing the output callback; a cold restored track takes the
            // load path above, which already waits for activation before open.
            resumeGeneration &+= 1
            let generation = resumeGeneration
            let selection = playGeneration
            let gate = loadSubmissionGate
            let usesDolby = dolbyRenderer != nil
            // Reflect intent immediately so a second tap cancels this resume.
            #if os(iOS)
            pendingBluetoothOutput = automaticOutput
            #endif
            state = .playing
            let engine = self.engine
            let retainedActiveSession = AudioSessionManager.isActive
            let task = Task.detached(priority: .userInitiated) { [weak self] in
                // The engine still owns the loaded source here. Its current
                // format snapshot is enough to prepare the output after the
                // audio session has been reactivated.
                let sourceFormat = engine.nerdStats()
                let matchRate = AudioSessionManager.matchesSourceRate
                let sessionFormat: AudioSessionManager.Format?
                do {
                    sessionFormat = try await InterruptionActivation.run(
                        recovering: recoveringInterruption,
                        stillCurrent: { [weak self] in
                            await MainActor.run { [weak self] in
                                guard let self else { return false }
                                return self.resumeGeneration == generation && self.playGeneration == selection
                                    && self.isPlaying && !self.wasInterrupted
                                    && self.current?.id == self.engineLoadedId
                            }
                        },
                        wait: { delay in
                            PlaybackDebugLog.shared.record("Audio interruption activation retry delayMs=\(delay)")
                            try await Task.sleep(for: .milliseconds(delay))
                        },
                        activate: {
                            #if os(iOS)
                            if let automaticOutput {
                                guard let format = AudioSessionManager.automaticFormat(on: automaticOutput) else {
                                    throw CancellationError()
                                }
                                return format
                            }
                            #endif
                            return try await AudioSessionManager.activate(
                                preferredSampleRate: !usesDolby && matchRate && sourceFormat.sampleRate > 0
                                    ? Double(sourceFormat.sampleRate) : nil,
                                restartRouting: false
                            )
                        }
                    )
                } catch is CancellationError {
                    #if os(iOS)
                    if automaticOutput != nil {
                        await MainActor.run { [weak self] in
                            guard let self, self.resumeGeneration == generation,
                                  self.playGeneration == selection else { return }
                            self.debugLog.record("Bluetooth playback lost the active output")
                            self.pausePlayback()
                        }
                    }
                    #endif
                    return
                } catch {
                    await MainActor.run { [weak self] in
                        guard let self, self.resumeGeneration == generation,
                              self.playGeneration == selection else { return }
                        if automaticOutput != nil { self.debugLog.record("Bluetooth resume activation failed") }
                        self.audioActivationFailed(error)
                    }
                    return
                }
                do {
                    _ = try gate.performIfCurrent(generation: selection) {
                        if usesDolby { return }
                        // Keep the output's buffered audio and decoder history
                        // when the hardware format still agrees; rebuilding
                        // would discard that ring and re-seek AAC.
                        let output = engine.outputDevice()
#if os(iOS)
                        let formatAgrees = sessionFormat.map {
                            Double(output.sampleRate) == $0.rate && output.channels == $0.channels
                        } ?? false
#else
                        // macOS has no session format; the output opened for
                        // this track's rate is still right for it.
                        let formatAgrees = !matchRate || sourceFormat.sampleRate == 0
                            || output.sampleRate == sourceFormat.sampleRate
#endif
                        if retainedActiveSession, AudioSessionManager.isActive,
                           output.started, formatAgrees {
                            let message = "resume retained output \(output.sampleRate) Hz / \(output.channels) ch"
                            PlaybackDebugLog.shared.record(message)
                            NSLog("[BitChord] %@", message)
                            return
                        }
                        try engine.prepareTrackOutput(
                            sourceRate: sourceFormat.sampleRate,
                            sourceChannels: sourceFormat.channels,
                            sourceBitDepth: sourceFormat.bitDepth,
                            codec: sourceFormat.codec,
                            losslessPcm: ["FLAC", "ALAC", "PCM", "PCM Float"].contains(sourceFormat.codec),
                            matchSourceRate: matchRate,
                            sessionRate: sessionFormat?.rate,
                            sessionChannels: sessionFormat?.channels
                        )
                    }
                } catch {
                    NSLog("[BitChord] resume output preparation failed; continuing with current output: \(error)")
                }
                await MainActor.run { [weak self] in
                    guard let self,
                          self.resumeGeneration == generation,
                          self.playGeneration == selection, self.isPlaying,
                          self.current?.id == self.engineLoadedId,
                          let entry = self.current
                    else { return }
                    do {
                        #if os(iOS)
                        if let automaticOutput,
                           self.pendingBluetoothOutput != automaticOutput || !self.validateAutomaticResume(on: automaticOutput) {
                            self.debugLog.record("Bluetooth resume cancelled during activation")
                            self.pausePlayback()
                            return
                        }
                        if self.transparentUSB || self.appliedUSB { self.refreshOutputRoute() }
                        #endif
                        self.prepareNowPlayingForPlayback(entry: entry, duration: self.duration, position: self.position)
                        if let renderer = self.dolbyRenderer { renderer.play() } else { try engine.play() }
                        #if os(iOS)
                        self.autoStartedBluetoothOutput = automaticOutput
                        self.pendingBluetoothOutput = nil
                        #endif
                        if automaticOutput != nil { self.debugLog.record("Bluetooth resume succeeded") }
                        self.state = .playing
                        let speed = Double(PlatformSettings.shared.getFloat(key: "playback_speed", default: 1))
                        self.playbackRate = speed.isFinite ? min(max(speed, 0.5), 2.0) : 1.0
                        self.positionSampledAt = Date()
                        self.nowPlaying.updateRate(speed, position: self.position)
                        self.nowPlaying.playbackDidStart()
                        VideoPlayback.shared.transportClockChanged()
                    } catch {
                        self.nowPlaying.updateRate(0, position: self.position)
                        self.state = .paused
                        VideoPlayback.shared.transportClockChanged()
                        if automaticOutput != nil { self.debugLog.record("Bluetooth resume failed") }
                        self.lastError = "Audio output could not resume: \(error)"
                    }
                }
            }
#if os(iOS)
            playbackStartTask = task
#else
            _ = task
#endif
        }
    }

    /// A load that finished after the listener paused it: loaded, not audible.
    func settleHeldLoad() {
        holdAfterLoad = false
        try? engine.pause()
        VideoPlayback.shared.transportClockChanged()
        dolbyRenderer?.pause()
        state = .paused
        positionSampledAt = Date()
        nowPlaying.updateRate(0, position: position)
        persistSession()
    }

    func pausePlayback(releaseAudioSession: Bool = false) {
        autoplayEndTask?.cancel()
        autoplayEndTask = nil
        deferredNetworkRecovery = nil
        resumeGeneration &+= 1
        wasInterrupted = false
        let loading = state == .buffering
        if !loading { position = playbackPosition }
        dolbyRenderer?.pause()
        positionSampledAt = Date()
        state = .paused
        VideoPlayback.shared.transportClockChanged()
        #if os(macOS)
        Task { await HeadphoneRouting.shared.releaseWhenIdle() }
        #endif
        try? engine.pause()
        if loading {
#if os(iOS)
            playbackStartTask?.cancel()
#endif
            playGeneration &+= 1
            dolbyRenderer?.stop()
            dolbyRenderer = nil
            engineLoadedId = nil
            let engine = self.engine
            loadSubmissionGate.advance(to: playGeneration) { try? engine.stop() }
        }
        nowPlaying.updateRate(0, position: position)
        persistSession()
        // Ordinary pause is a resumable media session. On iOS deactivation
        // drops native eligibility and invalidates RemoteIO; on macOS it gives
        // up the route, which resume then has to win back. Keep it until
        // playback is abandoned (macOS lets go after 30 idle seconds anyway).
        if releaseAudioSession || loading {
            deactivateAudioSessionIfIdle()
        } else {
            debugLog.record("paused playback retains audio session active=\(AudioSessionManager.isActive)")
        }
    }

    func deactivateAudioSessionIfIdle() {
        let intent = resumeGeneration
        Task { [weak self] in
            guard let self, self.resumeGeneration == intent,
                  !self.isPlaying, !self.isBuffering else { return }
            await AudioSessionManager.deactivate()
            // A play/pause/load that landed *during* the deactivation wins:
            // the guard above ran before the await, so without this the call
            // pulls the session out from under a playing engine and strands
            // it on a dead unit — "paused, never reengages". Come back up
            // whenever the intent moved on or anything is audible.
            if self.isPlaying || self.isBuffering {
                let recoveryIntent = self.resumeGeneration
                let selection = self.playGeneration
                do {
                    _ = try await AudioSessionManager.activate()
                    if self.resumeGeneration == recoveryIntent, self.playGeneration == selection, self.isPlaying {
                        self.nowPlaying.requestPrimaryIfPossible(reason: "deactivation recovery")
                    }
                } catch {
                    guard self.resumeGeneration == recoveryIntent, self.playGeneration == selection else { return }
                    self.audioActivationFailed(error)
                }
            }
        }
    }

    func next() {
        #if os(iOS)
        let room = DirectListening.shared
        if room.following && intentSuppression == 0 {
            room.command(.next)
            return
        }
        #endif
        advanceToNext(userInitiated: true)
        #if os(iOS)
        LiveLyricsController.shared.playbackRequested(self)
        #endif
    }

    func advanceToNext(userInitiated: Bool) {
        if userInitiated { noteLocalIntent() }
        guard !queue.isEmpty else { return }
        // Count another Next from the requested slot while promotion is in flight.
        var cursor = playingIndex
        if userInitiated, let pending = pendingManualSkip,
           pending.generation == playGeneration, pending.revision == queueNextRevision,
           pending.resume == resumeGeneration, queue.indices.contains(pending.target) {
            cursor = pending.target
        }
        let target: Int
        if let next = nextPlayableIndex(after: cursor) {
            target = next
        } else if userInitiated, cursor + 1 < queue.count {
            // Asked for by name: a stepped-over track still gets its ask.
            target = cursor + 1
        } else if repeatMode == .all {
            target = 0
        } else {
            return
        }
        // The upcoming track is armed while its predecessor plays
        // (syncEngineQueueNext), so a skip promotes it instantly instead of
        // re-resolving it over the network. Falls through to a full load
        // when nothing is armed.
        if trySkipToArmed(target) {
            maybeAutoplay(lowWaterRefill: true)
            return
        }
        loadCurrent(target, startAt: cursor != playingIndex && target == playingIndex ? 0 : nil, refreshAutoplay: false)
    }

    /// Request the fast skip on the playback submission lane, never from
    /// the UI thread. The mixer validates the exact outgoing and successor
    /// paths in the same command that promotes the successor.
    func trySkipToArmed(_ target: Int) -> Bool {
        guard queue.indices.contains(target), isPlaying, pendingManualSkip == nil,
              let outgoingPath = loadedSourcePath,
              let candidate = manualSkipCandidate,
              candidate.generation == playGeneration, candidate.revision == queueNextRevision
        else { return false }
        #if os(iOS)
        guard AudioSessionManager.isActive else { return false }
        #endif
        let entry = queue[target]
        guard candidate.entryID == entry.id, candidate.entrySource == entry.source else { return false }
        let token = UUID()
        pendingManualSkip = (token, target, playGeneration, queueNextRevision, resumeGeneration)
        let resume = resumeGeneration
        let outgoingID = current?.id
        let gate = loadSubmissionGate
        let engine = self.engine
        syncSkipMixEnabled()
        Task.detached(priority: .userInitiated) { [weak self] in
            let info = try? gate.performIfCurrent(
                generation: candidate.generation, revision: candidate.revision
            ) {
                try engine.skipToPending(
                    expectedCurrentSource: outgoingPath, expectedSuccessorSource: candidate.path
                )
            }
            await MainActor.run { [weak self] in
                guard let self, self.pendingManualSkip?.token == token else { return }
                self.pendingManualSkip = nil
                guard self.playGeneration == candidate.generation, self.resumeGeneration == resume,
                      self.isPlaying, self.queue.indices.contains(target),
                      self.queue[target].id == entry.id, self.queue[target].source == entry.source else { return }
                // A natural handoff (or this command's handoff callback) may
                // have already adopted the target while the native call ran.
                if self.playingIndex == target, self.engineLoadedId == entry.id,
                   self.loadedSourcePath == candidate.path { return }
                guard self.current?.id == outgoingID else { return }
                guard let info, info.source == candidate.path else {
                    self.loadCurrent(target, refreshAutoplay: false)
                    return
                }
                self.playGeneration &+= 1
                self.resumeGeneration &+= 1
                gate.invalidate(to: self.playGeneration)
                let headers = self.sourceHeadersByPath.removeValue(forKey: info.source) ?? [:]
                PlaybackTrackerBridge.shared.onTrackChanged(positionSeconds: Int64(self.position))
                self.loadDidSucceed(entry: entry, index: target, info: info, startAt: 0, headers: headers)
                VideoPlayback.shared.transportClockChanged()
            }
        }
        return true
    }

    func previous() {
        #if os(iOS)
        let room = DirectListening.shared
        if room.following && intentSuppression == 0 {
            room.command(.previous)
            return
        }
        #endif
        noteLocalIntent()
        #if os(iOS)
        defer { LiveLyricsController.shared.playbackRequested(self) }
        #endif
        if position > Self.backRestartsAfter {
            restartCurrent()
            return
        }
        if playingIndex > 0 {
            loadCurrent(playingIndex - 1)
        } else if prependPreviousContextEntry() {
            loadCurrent(0)
        } else if repeatMode == .all, queue.count > 1 {
            loadCurrent(queue.count - 1)
        } else {
            restartCurrent()
        }
    }

    /// Going back to another song always plays it, so a restart does too.
    private func restartCurrent() {
        guard current != nil else { return }
        // A restored session would otherwise resume from its saved position.
        restoredStart = nil
        seek(to: 0)
        if !isPlaying && state != .buffering { togglePlayPause() }
    }

    func cycleRepeat() {
        applyMode(.cycleRepeat)
    }

    func toggleShuffle() {
        shuffleEnabled.toggle()
        applyListOrder()
    }

    /// Reorders only list slots. Played tracks, manual additions and the separate
    /// recommendation tail keep their places when playback mode changes.
    func applyListOrder() {
        queue = PlaybackQueuePolicy.orderList(
            queue, after: playingIndex, automix: automixSequencingEnabled,
            shuffle: shuffleEnabled, scores: shuffleEnabled ? [] : tasteScores(queue)
        )
        queueEditRevision &+= 1
        persistSession()
        syncEngineQueueNext()
        scheduleSequencing()
    }

    func smartSequencingPreferenceChanged() {
        applyListOrder()
    }

    func seek(to requestedSeconds: Double) {
        #if os(iOS)
        let room = DirectListening.shared
        if room.following && intentSuppression == 0 {
            room.command(.seek, seconds: requestedSeconds)
            return
        }
        #endif
        guard requestedSeconds.isFinite else { return }
        #if os(iOS)
        cancelBluetoothRequest()
        #endif
        var seconds = max(0, requestedSeconds)
        if duration > 0, duration.isFinite { seconds = min(seconds, duration) }
        noteLocalIntent()
        // Queues and returns: the playhead is the engine's to move, and waiting
        // for it here would stall whatever thread asked — usually the main one.
        guard engineLoadedId == current?.id, engineLoadedId != nil else { return }
        if seconds <= 0.1, position > Self.backRestartsAfter, isPlaying,
           let id = historyVideoID {
            PlaybackTrackerBridge.shared.onTrackChanged(positionSeconds: Int64(position))
            PlaybackTrackerBridge.shared.onPlaying(videoId: id)
        }
        pendingSeek = (engineLoadedId, seconds, Date().addingTimeInterval(10))
        if let dolbyRenderer { dolbyRenderer.seek(seconds) } else { engine.seek(seconds: seconds) }
#if os(iOS)
        nowPlaying.haptics.suspend()
#endif
        nowPlaying.update(position: seconds)
        position = seconds
        positionSampledAt = Date()
        VideoPlayback.shared.transportClockChanged()
        // Seeking can abandon the mixer's armed incoming voice. Re-arm the
        // already-local loop so the next EOS does not fall back to a cold load.
        if repeatMode == .one { syncEngineQueueNext() }
    }

    func removeFromQueue(at offsets: IndexSet) {
        let adjusted = offsets.filter { $0 != playingIndex && queue.indices.contains($0) }
        guard !adjusted.isEmpty else { return }
        let removedIds = Set(adjusted.map { queue[$0].id })
        queue.remove(atOffsets: IndexSet(adjusted))
        removedIds.forEach { QualityUpgrade.forget($0) }
        playingIndex -= adjusted.filter { $0 < playingIndex }.count
        playingIndex = min(playingIndex, max(0, queue.count - 1))
        queueEditRevision &+= 1
        persistSession()
        syncEngineQueueNext()
    }

    func removeFromQueue(at index: Int) {
        removeFromQueue(at: IndexSet(integer: index))
    }
}
