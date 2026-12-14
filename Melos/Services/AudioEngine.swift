import AVFoundation
import Combine
import Foundation
import UIKit

private struct PlaybackState: Codable {
    let currentTrackID: UUID
}

struct PlaybackAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

class AudioEngine: NSObject, ObservableObject {
    // MARK: - Published State

    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var currentTrack: Track?

    /// Set when playback fails, so the UI can explain instead of failing silently.
    @Published var playbackAlert: PlaybackAlert?

    /// Set by the playback alert's Relink button; LibraryView observes this and
    /// opens the document picker so the user can re-select the missing file.
    @Published var relinkRequested = false

    // MARK: - Dependencies (set after init)

    var queueManager: QueueManager?
    var libraryManager: LibraryManager?

    // MARK: - Settings

    var skipInterval: TimeInterval = 15

    // MARK: - Private

    private var audioPlayer: AVAudioPlayer?
    private var currentFileURL: URL? // Track the URL so we can stop accessing security-scoped resource
    private var displayLink: CADisplayLink?
    private var lastSkipBackwardTime: Date = .distantPast
    private let doubleTapThreshold: TimeInterval = 0.8
    private var audioDataCache: [UUID: Data] = [:]
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Now Playing Service

    var nowPlayingService: NowPlayingService?

    // MARK: - Play History

    /// Log of counted plays. Nothing displays it; see PlayHistoryService.
    let playHistory = PlayHistoryService()

    /// Counts a play once 15 seconds of a pass have been heard. Fed by the playback
    /// transitions below; one pass per play(track:) / restart.
    private let playCounter = PlayCounter()

    override init() {
        super.init()
        playCounter.onPlayCounted = { [weak self] track in
            self?.playHistory.record(track)
        }
        playCounter.isAudioPlaying = { [weak self] in
            self?.audioPlayer?.isPlaying ?? false
        }
    }

    deinit {
        displayLink?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Setup

    func setupAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
        }

        // Audio interruption handling
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )

        // Route change handling (e.g., headphones unplugged)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    // MARK: - Audio Data Cache

    /// Subscribe to queue changes so we proactively cache audio data for all queue items.
    /// Must be called after queueManager and libraryManager are set.
    func setupQueueObservation() {
        guard let qm = queueManager else {
            return
        }
        qm.$items
            .sink { [weak self] newItems in
                guard let self = self else { return }
                self.cacheQueueData()
                // If the currently playing track was removed from the queue, clear playback
                if let current = self.currentTrack,
                   !newItems.contains(where: { $0.trackID == current.id }) {
                    self.stop()
                }
            }
            .store(in: &cancellables)

        // @Published doesn't emit the current value on subscribe, so cache now
        cacheQueueData()
    }

    /// Reads audio file bytes into memory for all queued tracks.
    /// Evicts cached data for tracks no longer in the queue.
    func cacheQueueData() {
        guard let qm = queueManager, let lm = libraryManager else { return }

        let queuedTrackIDs = Set(qm.items.map { $0.trackID })

        // Evict tracks no longer in queue
        for cachedID in audioDataCache.keys {
            if !queuedTrackIDs.contains(cachedID) {
                audioDataCache.removeValue(forKey: cachedID)
            }
        }

        // Cache any uncached tracks
        for trackID in queuedTrackIDs {
            if audioDataCache[trackID] != nil { continue } // Already cached

            guard let track = lm.track(for: trackID) else {
                continue
            }

            // Skip unreachable files here without alerting — play(track:) surfaces
            // the error when the user actually tries to play one.
            guard let resolved = track.resolveFile() else {
                continue
            }

            let fileURL = resolved.url
            let accessing = resolved.needsSecurityScope ? fileURL.startAccessingSecurityScopedResource() : false
            defer {
                if accessing { fileURL.stopAccessingSecurityScopedResource() }
            }

            do {
                let data = try Data(contentsOf: fileURL)
                audioDataCache[trackID] = data
            } catch {
            }
        }
    }

    // MARK: - Playback Controls

    func play(track: Track) {
        // Close the play-count pass for whatever was playing before
        playCounter.endPass()

        // Stop previous player
        if let prev = audioPlayer {
            prev.stop()
        }

        // Release previous security-scoped resource BEFORE reassigning
        if let prevURL = currentFileURL {
            prevURL.stopAccessingSecurityScopedResource()
        }
        currentFileURL = nil

        guard let resolved = track.resolveFile() else {
            libraryManager?.markUnavailable(track.id)
            playbackAlert = PlaybackAlert(
                title: "Can't Play “\(track.title)”",
                message: "The audio file couldn't be found. This can happen after restoring your iPhone from a backup, or if the file was moved or deleted in Files.\n\nThe Relink button will take you to the Library. Re-select the file for “\(track.title)” to relink it."
            )
            return
        }

        let fileURL = resolved.url

        // For bookmark-based tracks, start accessing the security-scoped resource
        if resolved.needsSecurityScope {
            _ = fileURL.startAccessingSecurityScopedResource()
            currentFileURL = fileURL
        }

        // iOS asked us to re-create this bookmark — do it while we hold access
        if resolved.isStale {
            libraryManager?.refreshBookmark(for: track.id, from: fileURL)
        }

        do {
            // Load audio data — prefer cache, fallback to direct read
            let audioData: Data
            if let cached = audioDataCache[track.id] {
                audioData = cached
            } else {
                audioData = try Data(contentsOf: fileURL)
                audioDataCache[track.id] = audioData
            }

            audioPlayer = try AVAudioPlayer(data: audioData)

            audioPlayer?.delegate = self

            audioPlayer?.prepareToPlay()

            let playResult = audioPlayer?.play() ?? false

            currentTrack = track
            duration = audioPlayer?.duration ?? 0
            isPlaying = playResult

            playCounter.beginPass(track)
            if playResult {
                playCounter.playbackResumed()
            }

            PersistenceService.save(PlaybackState(currentTrackID: track.id), to: PersistenceService.playbackStateURL)

            startProgressUpdates()
        } catch {
            libraryManager?.markUnavailable(track.id)
            playbackAlert = PlaybackAlert(
                title: "Can't Play “\(track.title)”",
                message: "The file couldn't be read (\(error.localizedDescription)).\n\nThe Relink button will take you to the Library. Re-select the file for “\(track.title)” to relink it."
            )
        }
    }

    /// Restore the last-playing track so Now Playing isn't empty after a relaunch.
    /// Does not start playback — track shows paused at 0:00 until the user hits play.
    func restoreLastPlayingTrack() {
        guard let lm = libraryManager, let qm = queueManager,
              let state = PersistenceService.load(PlaybackState.self, from: PersistenceService.playbackStateURL) else {
            return
        }
        guard let track = lm.track(for: state.currentTrackID),
              qm.currentItem?.trackID == state.currentTrackID else {
            PersistenceService.deletePlaybackState()
            return
        }
        currentTrack = track
        duration = track.duration
    }

    func playCurrentQueueItem() {
        guard let qm = queueManager, let lm = libraryManager,
              let queueItem = qm.currentItem else {
            return
        }

        // Ensure audio data is cached before playing (synchronous safety net)
        cacheQueueData()

        if let track = lm.track(for: queueItem.trackID) {
            play(track: track)
        } else {
            goToNextTrack()
        }
    }

    func togglePlayPause() {
        guard let player = audioPlayer else {
            // No loaded audio (e.g., restored on launch) — start playback from the queue
            playCurrentQueueItem()
            return
        }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            playCounter.playbackPaused()
        } else {
            let result = player.play()
            isPlaying = result
            if result {
                playCounter.playbackResumed()
            }
        }
        updateNowPlayingState()
    }

    func pause() {
        audioPlayer?.pause()
        isPlaying = false
        playCounter.playbackPaused()
        updateNowPlayingState()
    }

    func resume() {
        let result = audioPlayer?.play() ?? false
        isPlaying = result
        if result {
            playCounter.playbackResumed()
        }
        updateNowPlayingState()
    }

    private func updateNowPlayingState() {
        if let track = currentTrack {
            nowPlayingService?.updateNowPlayingInfo(
                track: track,
                currentTime: currentTime,
                duration: duration,
                isPlaying: isPlaying
            )
        }
    }

    func stop() {
        playCounter.endPass()
        audioPlayer?.stop()
        audioPlayer = nil
        currentFileURL?.stopAccessingSecurityScopedResource()
        currentFileURL = nil
        isPlaying = false
        currentTrack = nil
        currentTime = 0
        duration = 0
        audioDataCache.removeAll()
        stopProgressUpdates()
        nowPlayingService?.clearNowPlayingInfo()
        PersistenceService.deletePlaybackState()
    }

    // MARK: - Seeking

    func seek(to time: TimeInterval) {
        audioPlayer?.currentTime = max(0, min(time, duration))
        currentTime = audioPlayer?.currentTime ?? 0
    }

    func skipForward() {
        guard let player = audioPlayer else { return }
        let newTime = min(player.currentTime + skipInterval, duration)
        seek(to: newTime)
    }

    func skipBackwardByInterval() {
        guard let player = audioPlayer else { return }
        let newTime = max(player.currentTime - skipInterval, 0)
        seek(to: newTime)
    }

    /// Single tap: restart current track. Double tap (within threshold): go to previous track.
    func skipBackward() {
        let now = Date()
        if now.timeIntervalSince(lastSkipBackwardTime) < doubleTapThreshold {
            // Double tap → previous track
            lastSkipBackwardTime = .distantPast
            goToPreviousTrack()
        } else {
            // Single tap → delayed restart
            lastSkipBackwardTime = now
            let capturedTime = now
            DispatchQueue.main.asyncAfter(deadline: .now() + doubleTapThreshold) { [weak self] in
                guard let self = self else { return }
                if self.lastSkipBackwardTime == capturedTime {
                    self.restartCurrentTrack()
                }
            }
        }
    }

    /// Restarts the current track from the top. Like the queue looping back to a
    /// track, this is a fresh pass for play counting.
    func restartCurrentTrack() {
        guard let player = audioPlayer, let track = currentTrack else { return }
        seek(to: 0)
        playCounter.beginPass(track)
        if player.isPlaying {
            playCounter.playbackResumed()
        }
    }

    func goToNextTrack() {
        guard let qm = queueManager else {
            return
        }
        if qm.advanceToNext() {
            playCurrentQueueItem()
        }
    }

    func goToPreviousTrack() {
        guard let qm = queueManager else {
            return
        }
        if qm.goToPrevious() {
            playCurrentQueueItem()
        }
    }

    // MARK: - App Lifecycle

    func handleAppBecameActive() {
        if let player = audioPlayer {
            isPlaying = player.isPlaying
            currentTime = player.currentTime
            playCounter.syncPlayback(isPlaying: player.isPlaying)
        }
        // Files may have moved/changed while backgrounded — re-check reachability
        libraryManager?.refreshAvailability()
        // Refresh cache when returning to foreground (re-gains file access)
        cacheQueueData()
    }

    // MARK: - Progress Updates

    private func startProgressUpdates() {
        stopProgressUpdates()
        displayLink = CADisplayLink(target: self, selector: #selector(updateProgress))
        // Throttle to ~15fps for battery efficiency
        displayLink?.preferredFramesPerSecond = 15
        displayLink?.add(to: .main, forMode: .common)
    }

    private func stopProgressUpdates() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func updateProgress() {
        guard let player = audioPlayer else { return }
        currentTime = player.currentTime

        // Update lock screen / Control Center info
        if let track = currentTrack {
            nowPlayingService?.updateNowPlayingInfo(
                track: track,
                currentTime: currentTime,
                duration: duration,
                isPlaying: isPlaying
            )
        }
    }

    // MARK: - Notifications

    @objc private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        // Audio session notifications aren't guaranteed to arrive on the main thread;
        // published state and the play counter's timer must be touched from main.
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            switch type {
            case .began:
                // The system has already paused the player
                self.isPlaying = false
                self.playCounter.playbackPaused()
            case .ended:
                if let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt {
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                    if options.contains(.shouldResume) {
                        self.resume()
                    }
                }
            @unknown default:
                break
            }
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let info = notification.userInfo,
              let reasonValue = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
            return
        }

        if reason == .oldDeviceUnavailable {
            // Route changes are posted on a secondary thread
            DispatchQueue.main.async { [weak self] in
                self?.pause()
            }
        }
    }
}

// MARK: - AVAudioPlayerDelegate

extension AudioEngine: AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        isPlaying = false
        playCounter.endPass()

        // Re-activate audio session to be safe before next track
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setActive(true)
        } catch {
        }

        goToNextTrack()
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        isPlaying = false
        playCounter.playbackPaused()
    }
}
