import Foundation
import MediaPlayer
#if canImport(UIKit)
import UIKit
#endif

/// Manages Lock Screen / Control Center Now Playing metadata and remote transport commands.
@MainActor
public final class NowPlayingCoordinator {
    public struct Handlers {
        public var onPlay: @MainActor () -> Void
        public var onPause: @MainActor () -> Void
        public var onTogglePlayPause: @MainActor () -> Void
        public var onNext: @MainActor () -> Void
        public var onPrevious: @MainActor () -> Void
        public var onSeek: @MainActor (TimeInterval) -> Void

        public init(
            onPlay: @escaping @MainActor () -> Void,
            onPause: @escaping @MainActor () -> Void,
            onTogglePlayPause: @escaping @MainActor () -> Void,
            onNext: @escaping @MainActor () -> Void,
            onPrevious: @escaping @MainActor () -> Void,
            onSeek: @escaping @MainActor (TimeInterval) -> Void
        ) {
            self.onPlay = onPlay
            self.onPause = onPause
            self.onTogglePlayPause = onTogglePlayPause
            self.onNext = onNext
            self.onPrevious = onPrevious
            self.onSeek = onSeek
        }
    }

    private var handlers: Handlers?
    private var commandTokens: [(MPRemoteCommand, Any)] = []
    private var isRegistered = false

    public init() {}

    isolated deinit {
        for (command, token) in commandTokens {
            command.removeTarget(token)
        }
    }

    /// Registers handlers on `MPRemoteCommandCenter.shared()`.
    public func register(handlers: Handlers) {
        unregister()
        self.handlers = handlers

        let center = MPRemoteCommandCenter.shared()

        addHandler(to: center.playCommand) { [weak self] _ in
            self?.handlers?.onPlay()
            return .success
        }

        addHandler(to: center.pauseCommand) { [weak self] _ in
            self?.handlers?.onPause()
            return .success
        }

        addHandler(to: center.togglePlayPauseCommand) { [weak self] _ in
            self?.handlers?.onTogglePlayPause()
            return .success
        }

        addHandler(to: center.nextTrackCommand) { [weak self] _ in
            self?.handlers?.onNext()
            return .success
        }

        addHandler(to: center.previousTrackCommand) { [weak self] _ in
            self?.handlers?.onPrevious()
            return .success
        }

        addHandler(to: center.changePlaybackPositionCommand) { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.handlers?.onSeek(positionEvent.positionTime)
            return .success
        }

        isRegistered = true
    }

    /// Unregisters all remote command targets and clears Now Playing metadata.
    public func unregister() {
        for (command, token) in commandTokens {
            command.removeTarget(token)
        }
        commandTokens.removeAll()
        handlers = nil
        isRegistered = false
        clear()
    }

    /// Updates Lock Screen / Control Center Now Playing metadata and enabled command states.
    public func update(
        track: Track?,
        elapsed: TimeInterval,
        duration: TimeInterval,
        isPlaying: Bool,
        queueIndex: Int?,
        queueCount: Int,
        hasNext: Bool,
        hasPrevious: Bool
    ) {
        let infoCenter = MPNowPlayingInfoCenter.default()
        let commandCenter = MPRemoteCommandCenter.shared()

        guard let track else {
            clear()
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.displayTitle,
            MPMediaItemPropertyArtist: track.displayArtist,
            MPMediaItemPropertyAlbumTitle: track.displayAlbum,
            MPMediaItemPropertyPlaybackDuration: max(0, duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0, elapsed),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]

        if let queueIndex, queueCount > 0 {
            info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = queueIndex
            info[MPNowPlayingInfoPropertyPlaybackQueueCount] = queueCount
        }

        #if canImport(UIKit)
        if let image = track.artwork {
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            info[MPMediaItemPropertyArtwork] = artwork
        }
        #endif

        infoCenter.nowPlayingInfo = info
        infoCenter.playbackState = isPlaying ? .playing : .paused

        if isRegistered {
            commandCenter.playCommand.isEnabled = true
            commandCenter.pauseCommand.isEnabled = true
            commandCenter.togglePlayPauseCommand.isEnabled = true
            commandCenter.changePlaybackPositionCommand.isEnabled = duration > 0
            commandCenter.nextTrackCommand.isEnabled = hasNext
            commandCenter.previousTrackCommand.isEnabled = hasPrevious || elapsed > 0
        }
    }

    /// Clears Now Playing metadata and resets playback state to stopped.
    public func clear() {
        let infoCenter = MPNowPlayingInfoCenter.default()
        infoCenter.nowPlayingInfo = nil
        infoCenter.playbackState = .stopped
    }

    private func addHandler(
        to command: MPRemoteCommand,
        action: @escaping @MainActor (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
    ) {
        command.isEnabled = true
        let token = command.addTarget { event in
            MainActor.assumeIsolated {
                action(event)
            }
        }
        commandTokens.append((command, token))
    }
}
