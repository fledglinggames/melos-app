import Foundation
import MediaPlayer

class NowPlayingService {
    private weak var audioEngine: AudioEngine?

    init(audioEngine: AudioEngine) {
        self.audioEngine = audioEngine
        setupRemoteCommands()
    }

    // MARK: - Update Now Playing Info

    func updateNowPlayingInfo(track: Track, currentTime: TimeInterval, duration: TimeInterval, isPlaying: Bool) {
        var info = [String: Any]()
        info[MPMediaItemPropertyTitle] = track.title
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clearNowPlayingInfo() {
        print("[NowPlayingService] Clearing now playing info")
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func updateSkipIntervals(_ interval: TimeInterval) {
        let commandCenter = MPRemoteCommandCenter.shared()
        commandCenter.skipForwardCommand.preferredIntervals = [NSNumber(value: interval)]
        commandCenter.skipBackwardCommand.preferredIntervals = [NSNumber(value: interval)]
    }

    // MARK: - Remote Command Center

    private func setupRemoteCommands() {
        let commandCenter = MPRemoteCommandCenter.shared()
        print("[NowPlayingService] Setting up remote commands")

        commandCenter.playCommand.isEnabled = true
        commandCenter.playCommand.addTarget { [weak self] _ in
            print("[NowPlayingService.remoteCommand] PLAY received. audioEngine=\(self?.audioEngine != nil)")
            if self?.audioEngine == nil {
                print("[NowPlayingService.remoteCommand] ❌ audioEngine is nil on PLAY command!")
            }
            self?.audioEngine?.resume()
            return .success
        }

        commandCenter.pauseCommand.isEnabled = true
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            print("[NowPlayingService.remoteCommand] PAUSE received. audioEngine=\(self?.audioEngine != nil)")
            self?.audioEngine?.pause()
            return .success
        }

        commandCenter.togglePlayPauseCommand.isEnabled = true
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            print("[NowPlayingService.remoteCommand] TOGGLE_PLAY_PAUSE received. audioEngine=\(self?.audioEngine != nil)")
            self?.audioEngine?.togglePlayPause()
            return .success
        }

        commandCenter.nextTrackCommand.isEnabled = true
        commandCenter.nextTrackCommand.addTarget { [weak self] _ in
            print("[NowPlayingService.remoteCommand] NEXT_TRACK received. audioEngine=\(self?.audioEngine != nil)")
            self?.audioEngine?.goToNextTrack()
            return .success
        }

        commandCenter.previousTrackCommand.isEnabled = true
        commandCenter.previousTrackCommand.addTarget { [weak self] _ in
            print("[NowPlayingService.remoteCommand] PREVIOUS_TRACK received. audioEngine=\(self?.audioEngine != nil)")
            self?.audioEngine?.goToPreviousTrack()
            return .success
        }

        commandCenter.changePlaybackPositionCommand.isEnabled = true
        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                print("[NowPlayingService.remoteCommand] ❌ changePlaybackPosition: invalid event type")
                return .commandFailed
            }
            print("[NowPlayingService.remoteCommand] SEEK to \(event.positionTime)s. audioEngine=\(self?.audioEngine != nil)")
            self?.audioEngine?.seek(to: event.positionTime)
            return .success
        }

        commandCenter.skipForwardCommand.isEnabled = true
        commandCenter.skipForwardCommand.preferredIntervals = [NSNumber(value: audioEngine?.skipInterval ?? 15)]
        commandCenter.skipForwardCommand.addTarget { [weak self] _ in
            print("[NowPlayingService.remoteCommand] SKIP_FORWARD received. audioEngine=\(self?.audioEngine != nil)")
            self?.audioEngine?.skipForward()
            return .success
        }

        commandCenter.skipBackwardCommand.isEnabled = true
        commandCenter.skipBackwardCommand.preferredIntervals = [NSNumber(value: audioEngine?.skipInterval ?? 15)]
        commandCenter.skipBackwardCommand.addTarget { [weak self] _ in
            print("[NowPlayingService.remoteCommand] SKIP_BACKWARD received. audioEngine=\(self?.audioEngine != nil)")
            self?.audioEngine?.skipBackwardByInterval()
            return .success
        }
    }
}
