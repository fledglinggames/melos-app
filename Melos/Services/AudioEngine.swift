import AVFoundation
import Combine
import Foundation
import UIKit

class AudioEngine: NSObject, ObservableObject {
    // MARK: - Published State

    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var currentTrack: Track?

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
            print("[AudioEngine.setupAudioSession] ✅ Audio session configured: category=\(session.category.rawValue), mode=\(session.mode.rawValue)")
        } catch {
            print("[AudioEngine.setupAudioSession] ❌ Failed to set up audio session: \(error)")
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
            print("[AudioEngine.setupQueueObservation] ⚠️ No queueManager — skipping")
            return
        }
        qm.$items
            .sink { [weak self] _ in
                self?.cacheQueueData()
            }
            .store(in: &cancellables)

        // @Published doesn't emit the current value on subscribe, so cache now
        cacheQueueData()
        print("[AudioEngine.setupQueueObservation] ✅ Queue observation started")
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
                print("[AudioEngine.cacheQueueData] Evicted cache for trackID: \(cachedID)")
            }
        }

        // Cache any uncached tracks
        for trackID in queuedTrackIDs {
            if audioDataCache[trackID] != nil { continue } // Already cached

            guard let track = lm.track(for: trackID) else {
                print("[AudioEngine.cacheQueueData] ⚠️ Track not found in library: \(trackID)")
                continue
            }

            let fileURL = track.fileURL
            let accessing = track.usesBookmark ? fileURL.startAccessingSecurityScopedResource() : false
            defer {
                if accessing { fileURL.stopAccessingSecurityScopedResource() }
            }

            do {
                let data = try Data(contentsOf: fileURL)
                audioDataCache[trackID] = data
                print("[AudioEngine.cacheQueueData] ✅ Cached '\(track.title)' (\(data.count) bytes)")
            } catch {
                print("[AudioEngine.cacheQueueData] ❌ Failed to cache '\(track.title)': \(error)")
            }
        }
    }

    // MARK: - Playback Controls

    func play(track: Track) {
        let appState = UIApplication.shared.applicationState
        let stateStr: String
        switch appState {
        case .active: stateStr = "active"
        case .inactive: stateStr = "inactive"
        case .background: stateStr = "background"
        @unknown default: stateStr = "unknown(\(appState.rawValue))"
        }
        print("[AudioEngine.play] === STARTING PLAY for '\(track.title)' === appState=\(stateStr)")
        print("[AudioEngine.play] Track ID: \(track.id), usesBookmark: \(track.usesBookmark), bookmarkData: \(track.bookmarkData?.count ?? 0) bytes")

        // Check audio session state before playing
        let session = AVAudioSession.sharedInstance()
        print("[AudioEngine.play] Audio session category: \(session.category.rawValue), isOtherAudioPlaying: \(session.isOtherAudioPlaying)")

        do {
            // Stop previous player
            if let prev = audioPlayer {
                print("[AudioEngine.play] Stopping previous audioPlayer (was playing: \(prev.isPlaying))")
                prev.stop()
            }

            // ⚠️ POTENTIAL BUG: Release previous security-scoped resource BEFORE reassigning
            if let prevURL = currentFileURL {
                print("[AudioEngine.play] ⚠️ Releasing PREVIOUS security-scoped resource: \(prevURL.path)")
                prevURL.stopAccessingSecurityScopedResource()
            }

            // For bookmark-based tracks, start accessing the security-scoped resource
            let fileURL = track.fileURL
            print("[AudioEngine.play] Resolved fileURL: \(fileURL.path)")
            print("[AudioEngine.play] File exists: \(FileManager.default.fileExists(atPath: fileURL.path))")
            print("[AudioEngine.play] File readable: \(FileManager.default.isReadableFile(atPath: fileURL.path))")

            if track.usesBookmark {
                let accessGranted = fileURL.startAccessingSecurityScopedResource()
                print("[AudioEngine.play] startAccessingSecurityScopedResource() returned: \(accessGranted)")
                if !accessGranted {
                    print("[AudioEngine.play] ❌ SECURITY-SCOPED ACCESS DENIED for '\(track.title)' at \(fileURL.path)")
                }
                // Re-check readability after gaining access
                print("[AudioEngine.play] File readable AFTER security scope: \(FileManager.default.isReadableFile(atPath: fileURL.path))")
            }
            currentFileURL = track.usesBookmark ? fileURL : nil

            // Load audio data — prefer cache, fallback to direct read
            let audioData: Data
            if let cached = audioDataCache[track.id] {
                print("[AudioEngine.play] Using cached audio data (\(cached.count) bytes)")
                audioData = cached
            } else {
                print("[AudioEngine.play] ⚠️ No cached data, reading directly...")
                audioData = try Data(contentsOf: fileURL)
                audioDataCache[track.id] = audioData
                print("[AudioEngine.play] Direct read succeeded (\(audioData.count) bytes)")
            }

            print("[AudioEngine.play] Creating AVAudioPlayer from data...")
            audioPlayer = try AVAudioPlayer(data: audioData)
            print("[AudioEngine.play] AVAudioPlayer created. Format: \(audioPlayer!.format), duration: \(audioPlayer!.duration)s")

            audioPlayer?.delegate = self

            let prepared = audioPlayer?.prepareToPlay() ?? false
            print("[AudioEngine.play] prepareToPlay() returned: \(prepared)")

            let playResult = audioPlayer?.play() ?? false
            print("[AudioEngine.play] play() returned: \(playResult)")

            if !playResult {
                print("[AudioEngine.play] ❌ play() RETURNED FALSE for '\(track.title)' — audio will NOT play!")
            }

            currentTrack = track
            duration = audioPlayer?.duration ?? 0
            isPlaying = playResult

            print("[AudioEngine.play] ✅ Play setup complete. isPlaying=\(isPlaying), duration=\(duration)")

            startProgressUpdates()
        } catch {
            print("[AudioEngine.play] ❌ FAILED to play '\(track.title)': \(error)")
            print("[AudioEngine.play] Error details — domain: \((error as NSError).domain), code: \((error as NSError).code), userInfo: \((error as NSError).userInfo)")
        }
    }

    func playCurrentQueueItem() {
        print("[AudioEngine.playCurrentQueueItem] Called. queueManager=\(queueManager != nil), libraryManager=\(libraryManager != nil)")
        guard let qm = queueManager, let lm = libraryManager,
              let queueItem = qm.currentItem else {
            print("[AudioEngine.playCurrentQueueItem] ⚠️ GUARD FAILED — queueManager: \(queueManager != nil), libraryManager: \(libraryManager != nil), currentItem: \(String(describing: queueManager?.currentItem))")
            print("[AudioEngine.playCurrentQueueItem] Queue count: \(queueManager?.count ?? -1), currentIndex: \(queueManager?.currentIndex ?? -1)")
            return
        }

        print("[AudioEngine.playCurrentQueueItem] Queue item: \(queueItem.id), trackID: \(queueItem.trackID), index: \(qm.currentIndex)/\(qm.count)")

        // Ensure audio data is cached before playing (synchronous safety net)
        cacheQueueData()

        if let track = lm.track(for: queueItem.trackID) {
            print("[AudioEngine.playCurrentQueueItem] Found track '\(track.title)' in library, calling play()")
            play(track: track)
        } else {
            print("[AudioEngine.playCurrentQueueItem] ⚠️ Track NOT FOUND in library for trackID: \(queueItem.trackID) — skipping to next")
            goToNextTrack()
        }
    }

    func togglePlayPause() {
        guard let player = audioPlayer else {
            print("[AudioEngine.togglePlayPause] ⚠️ No audioPlayer — ignoring")
            return
        }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            print("[AudioEngine.togglePlayPause] Paused '\(currentTrack?.title ?? "nil")'")
        } else {
            let result = player.play()
            isPlaying = result
            print("[AudioEngine.togglePlayPause] play() returned \(result) for '\(currentTrack?.title ?? "nil")'")
        }
        updateNowPlayingState()
    }

    func pause() {
        print("[AudioEngine.pause] Pausing '\(currentTrack?.title ?? "nil")'")
        audioPlayer?.pause()
        isPlaying = false
        updateNowPlayingState()
    }

    func resume() {
        print("[AudioEngine.resume] Resuming '\(currentTrack?.title ?? "nil")', audioPlayer exists: \(audioPlayer != nil)")
        let result = audioPlayer?.play() ?? false
        isPlaying = result
        print("[AudioEngine.resume] play() returned: \(result)")
        if !result {
            print("[AudioEngine.resume] ❌ RESUME FAILED — audioPlayer.play() returned false!")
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
                    self.seek(to: 0)
                }
            }
        }
    }

    func goToNextTrack() {
        print("[AudioEngine.goToNextTrack] Called. queueManager=\(queueManager != nil)")
        guard let qm = queueManager else {
            print("[AudioEngine.goToNextTrack] ⚠️ No queueManager!")
            return
        }
        print("[AudioEngine.goToNextTrack] Before advance: index=\(qm.currentIndex), count=\(qm.count)")
        if qm.advanceToNext() {
            print("[AudioEngine.goToNextTrack] Advanced to index=\(qm.currentIndex)")
            playCurrentQueueItem()
        } else {
            print("[AudioEngine.goToNextTrack] advanceToNext() returned false — queue empty?")
        }
    }

    func goToPreviousTrack() {
        print("[AudioEngine.goToPreviousTrack] Called.")
        guard let qm = queueManager else {
            print("[AudioEngine.goToPreviousTrack] ⚠️ No queueManager!")
            return
        }
        print("[AudioEngine.goToPreviousTrack] Before: index=\(qm.currentIndex), count=\(qm.count)")
        if qm.goToPrevious() {
            print("[AudioEngine.goToPreviousTrack] Moved to index=\(qm.currentIndex)")
            playCurrentQueueItem()
        } else {
            print("[AudioEngine.goToPreviousTrack] goToPrevious() returned false")
        }
    }

    // MARK: - App Lifecycle

    func handleAppBecameActive() {
        if let player = audioPlayer {
            isPlaying = player.isPlaying
            currentTime = player.currentTime
        }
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
        print("[AudioEngine.handleInterruption] Received interruption notification")
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            print("[AudioEngine.handleInterruption] ⚠️ Could not parse interruption type from userInfo: \(String(describing: notification.userInfo))")
            return
        }

        switch type {
        case .began:
            print("[AudioEngine.handleInterruption] Interruption BEGAN — pausing. Track: '\(currentTrack?.title ?? "nil")', wasPlaying: \(isPlaying)")
            isPlaying = false
        case .ended:
            print("[AudioEngine.handleInterruption] Interruption ENDED")
            if let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt {
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                print("[AudioEngine.handleInterruption] Options: shouldResume=\(options.contains(.shouldResume))")
                if options.contains(.shouldResume) {
                    print("[AudioEngine.handleInterruption] Resuming playback")
                    resume()
                } else {
                    print("[AudioEngine.handleInterruption] ⚠️ shouldResume NOT set — NOT resuming. Track: '\(currentTrack?.title ?? "nil")'")
                }
            } else {
                print("[AudioEngine.handleInterruption] ⚠️ No interruption options available — NOT resuming")
            }
        @unknown default:
            print("[AudioEngine.handleInterruption] Unknown interruption type: \(typeValue)")
            break
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let info = notification.userInfo,
              let reasonValue = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
            print("[AudioEngine.handleRouteChange] Could not parse route change reason")
            return
        }

        print("[AudioEngine.handleRouteChange] Route changed, reason: \(reasonValue) (\(reason == .oldDeviceUnavailable ? "oldDeviceUnavailable" : "other"))")

        if reason == .oldDeviceUnavailable {
            print("[AudioEngine.handleRouteChange] Headphones unplugged — pausing")
            pause()
        }
    }
}

// MARK: - AVAudioPlayerDelegate

extension AudioEngine: AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let appState = UIApplication.shared.applicationState
        let stateStr: String
        switch appState {
        case .active: stateStr = "active"
        case .inactive: stateStr = "inactive"
        case .background: stateStr = "background"
        @unknown default: stateStr = "unknown(\(appState.rawValue))"
        }
        print("[AudioEngine.didFinishPlaying] === TRACK FINISHED === successfully=\(flag), appState=\(stateStr), track='\(currentTrack?.title ?? "nil")'")
        if !flag {
            print("[AudioEngine.didFinishPlaying] ⚠️ FINISHED WITH successfully=false — possible decode/playback issue")
        }
        isPlaying = false

        // Check audio session is still active
        let session = AVAudioSession.sharedInstance()
        print("[AudioEngine.didFinishPlaying] Audio session category: \(session.category.rawValue), mode: \(session.mode.rawValue)")
        print("[AudioEngine.didFinishPlaying] Audio session isOtherAudioPlaying: \(session.isOtherAudioPlaying)")

        // Re-activate audio session to be safe before next track
        do {
            try session.setActive(true)
            print("[AudioEngine.didFinishPlaying] Audio session re-activated successfully")
        } catch {
            print("[AudioEngine.didFinishPlaying] ❌ Failed to re-activate audio session: \(error)")
        }

        goToNextTrack()
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let appState = UIApplication.shared.applicationState
        print("[AudioEngine.decodeError] ❌ DECODE ERROR occurred. appState=\(appState.rawValue), track='\(currentTrack?.title ?? "nil")'")
        print("[AudioEngine.decodeError] Error: \(String(describing: error))")
        if let err = error as NSError? {
            print("[AudioEngine.decodeError] Domain: \(err.domain), Code: \(err.code), UserInfo: \(err.userInfo)")
        }
        isPlaying = false
    }
}
