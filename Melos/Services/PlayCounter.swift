import Foundation

/// Decides when a playback pass of a track has been heard long enough to count as a play.
///
/// Rules, modelled on Spotify's 30-second rule with a 15-second threshold:
/// - A *pass* starts whenever a track begins from the top (`beginPass`): tapping it,
///   the queue advancing to it, the queue looping back to it, or the restart button.
/// - While a pass is open, the engine reports when audio really runs via
///   `playbackResumed()` / `playbackPaused()`. Pauses and interruptions stop the clock.
///   Seeking is ignored on purpose: only time spent actually listening counts.
/// - Once `threshold` seconds have been heard, `onPlayCounted` fires exactly once for
///   that pass. A 1-minute track looped three times is three passes → three plays.
///
/// A one-shot `Timer` is used rather than the engine's CADisplayLink so plays are still
/// counted with the screen locked: display links pause in the background, while timers
/// keep firing as long as background audio keeps the app running.
///
/// Call every method on the main thread (Timer scheduling and invalidation must happen
/// on the thread the timer was installed on).
final class PlayCounter {
    static let defaultThreshold: TimeInterval = 15

    /// Seconds of listening needed before a pass counts as a play.
    let threshold: TimeInterval

    /// Called once per pass, the moment the threshold is crossed.
    var onPlayCounted: ((Track) -> Void)?

    /// Consulted when the timer fires. If audio has stopped without the engine telling
    /// us, the pass is not counted — better to miss a play than to invent one.
    var isAudioPlaying: () -> Bool = { true }

    private var track: Track?
    /// Listening time banked from earlier play/pause stretches of this pass.
    private var heardBeforeResume: TimeInterval = 0
    /// Set while audio is running; the current stretch is measured from here.
    private var resumedAt: Date?
    private var counted = false
    private var timer: Timer?

    init(threshold: TimeInterval = PlayCounter.defaultThreshold) {
        self.threshold = threshold
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: - Pass Lifecycle

    /// Starts counting a fresh pass of `track`, finishing any pass in progress first.
    /// Call `playbackResumed()` afterwards once audio is actually running.
    func beginPass(_ track: Track) {
        endPass()
        self.track = track
    }

    /// Ends the current pass. If the threshold was reached but the timer never got to
    /// fire, the play is still counted here.
    func endPass() {
        playbackPaused()
        if track != nil, !counted, heardBeforeResume >= threshold {
            countPlay()
        }
        track = nil
        heardBeforeResume = 0
        counted = false
    }

    // MARK: - Playback State

    func playbackResumed() {
        guard track != nil, resumedAt == nil else { return }
        resumedAt = Date()
        scheduleTimer()
    }

    func playbackPaused() {
        guard let resumedAt = resumedAt else { return }
        heardBeforeResume += Date().timeIntervalSince(resumedAt)
        self.resumedAt = nil
        cancelTimer()
    }

    /// Re-aligns with the player's real state, e.g. after the app returns to the foreground.
    func syncPlayback(isPlaying: Bool) {
        if isPlaying {
            playbackResumed()
        } else {
            playbackPaused()
        }
    }

    // MARK: - Private

    private func scheduleTimer() {
        cancelTimer()
        guard !counted else { return }
        let remaining = threshold - heardBeforeResume
        guard remaining > 0 else {
            countPlay()
            return
        }
        let timer = Timer(timeInterval: remaining, repeats: false) { [weak self] _ in
            self?.timerFired()
        }
        // .common so the timer also fires while the user is scrolling a list.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func timerFired() {
        timer = nil
        guard isAudioPlaying() else {
            // The engine lost track of a stop. Drop this stretch rather than bank wall-clock
            // time nobody was listening to; the clock restarts on the next real resume.
            resumedAt = nil
            return
        }
        countPlay()
    }

    private func countPlay() {
        guard let track = track, !counted else { return }
        counted = true
        cancelTimer()
        onPlayCounted?(track)
    }

    private func cancelTimer() {
        timer?.invalidate()
        timer = nil
    }
}
