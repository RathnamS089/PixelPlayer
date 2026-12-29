import AVFoundation
import Foundation
import Observation
import UniformTypeIdentifiers

/// Unified modern iOS audio library and `AVAudioPlayer` playback store for SwiftUI.
@MainActor
@Observable
public final class PlaybackStore {
    // MARK: - Supported Formats

    public nonisolated static var supportedFileExtensions: Set<String> {
        AudioLibraryStore.supportedFileExtensions
    }

    public nonisolated static var supportedAudioContentTypes: [UTType] {
        AudioLibraryStore.supportedAudioContentTypes
    }

    public nonisolated static var supportedPickerContentTypes: [UTType] {
        AudioLibraryStore.supportedPickerContentTypes
    }

    // MARK: - Observable State

    public private(set) var tracks: [Track] = []
    public private(set) var currentTrack: Track?
    public private(set) var queue: [Track] = []
    public private(set) var currentIndex: Int?
    public private(set) var isPlaying: Bool = false
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var isShuffled: Bool = false
    public private(set) var repeatMode: RepeatMode = .off
    public private(set) var isImporting: Bool = false
    public private(set) var errorMessage: String?
    public private(set) var lastImportResult: ImportResult?

    public var volume: Float = 1.0 {
        didSet {
            let clamped = min(1.0, max(0.0, volume))
            if clamped != volume {
                volume = clamped
            }
            audioPlayer?.volume = clamped
        }
    }

    public var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1.0, max(0.0, elapsed / duration))
    }

    public var hasNext: Bool {
        guard let currentIndex, !queue.isEmpty else { return false }
        if repeatMode == .all { return queue.count > 0 }
        return currentIndex + 1 < queue.count
    }

    public var hasPrevious: Bool {
        guard let currentIndex, !queue.isEmpty else { return false }
        if repeatMode == .all { return queue.count > 0 }
        return currentIndex > 0 || elapsed > 3.0
    }

    public var libraryDirectoryURL: URL {
        library.libraryDirectoryURL
    }

    // MARK: - Dependencies & Internals

    public let library: AudioLibraryStore

    private let enableSystemIntegration: Bool
    private let sessionManager: AudioSessionManager
    private let nowPlayingCoordinator: NowPlayingCoordinator

    private var baseQueue: [Track] = []
    private var audioPlayer: AVAudioPlayer?
    private var delegateProxy: AudioPlayerDelegateProxy?
    private var progressTimer: Timer?
    private var wasPlayingBeforeInterruption = false

    // MARK: - Initialization

    public init(
        directoryURL: URL? = nil,
        isolatedForTesting: Bool = false,
        enableSystemIntegration: Bool? = nil
    ) {
        let store = AudioLibraryStore(
            directoryURL: directoryURL,
            isolatedForTesting: isolatedForTesting
        )
        self.library = store
        self.tracks = store.tracks
        self.errorMessage = store.lastError

        let envDisableSystem = ProcessInfo.processInfo.environment["PIXELPLAYER_DISABLE_SYSTEM_AUDIO"] == "1"
        self.enableSystemIntegration = enableSystemIntegration ?? (!isolatedForTesting && !envDisableSystem)
        self.sessionManager = AudioSessionManager()
        self.nowPlayingCoordinator = NowPlayingCoordinator()

        store.onTracksRemoved = { [weak self] removedIDs in
            self?.handleRemovedTracks(removedIDs)
        }

        if self.enableSystemIntegration {
            configureSystemIntegration()
        }

        // Optional UI-test hook: import files from an external seed directory if explicitly passed via env.
        if let seedPath = ProcessInfo.processInfo.environment["PIXELPLAYER_SEED_AUDIO_DIR"], !seedPath.isEmpty {
            let seedURL = URL(fileURLWithPath: seedPath, isDirectory: true)
            Task { @MainActor [weak self] in
                await self?.importFiles([seedURL])
            }
        }
    }

    /// Convenience factory for isolated UI or unit tests backed by a temporary directory.
    public static func makeIsolatedForTesting(
        directoryURL: URL? = nil,
        enableSystemIntegration: Bool = false
    ) -> PlaybackStore {
        PlaybackStore(
            directoryURL: directoryURL,
            isolatedForTesting: true,
            enableSystemIntegration: enableSystemIntegration
        )
    }

    isolated deinit {
        progressTimer?.invalidate()
        audioPlayer?.stop()
    }

    // MARK: - Library Operations

    @discardableResult
    public func importFiles(_ urls: [URL]) async -> ImportResult {
        isImporting = true
        errorMessage = nil
        let result = await library.importFiles(from: urls)
        tracks = library.tracks
        isImporting = library.isImporting
        lastImportResult = result
        errorMessage = library.lastError
        return result
    }

    public func reloadLibrary() async {
        await library.reload()
        tracks = library.tracks
        if let libError = library.lastError {
            errorMessage = libError
        }
        reconcileQueueWithLibrary()
    }

    public func removeTrack(_ track: Track) {
        library.removeTrack(track)
        tracks = library.tracks
    }

    public func removeTracks(at offsets: IndexSet) {
        library.removeTracks(at: offsets)
        tracks = library.tracks
    }

    public func clearLibrary() {
        stop()
        library.clearLibrary()
        tracks = library.tracks
    }

    public func clearError() {
        errorMessage = nil
        library.clearError()
    }

    public func filteredTracks(matching query: String) -> [Track] {
        library.filteredTracks(matching: query)
    }

    public func fileURL(for track: Track) -> URL {
        library.fileURL(for: track)
    }

    // MARK: - Playback Controls

    /// Plays the given track using the current library as the queue context.
    public func play(_ track: Track) {
        let context = tracks.contains(where: { $0.id == track.id }) ? tracks : [track]
        play(track, in: context)
    }

    /// Plays the given track within an explicit track list context.
    public func play(_ track: Track, in contextTracks: [Track]) {
        errorMessage = nil
        let normalizedContext = contextTracks.contains(where: { $0.id == track.id })
            ? contextTracks
            : [track] + contextTracks

        baseQueue = normalizedContext
        if isShuffled {
            var remaining = normalizedContext.filter { $0.id != track.id }
            remaining.shuffle()
            queue = [track] + remaining
            currentIndex = 0
        } else {
            queue = normalizedContext
            currentIndex = queue.firstIndex(where: { $0.id == track.id }) ?? 0
        }

        startTrack(track)
    }

    /// Starts an existing queue entry without rebuilding the queue.
    func playQueueEntry(at index: Int) {
        guard queue.indices.contains(index) else { return }
        errorMessage = nil
        currentIndex = index
        startTrack(queue[index])
    }

    /// Plays the library starting at the given index.
    public func playAll(startingAt index: Int = 0) {
        guard !tracks.isEmpty else { return }
        let safeIndex = min(max(0, index), tracks.count - 1)
        play(tracks[safeIndex], in: tracks)
    }

    /// Resumes the current track, or starts playing the first library track if none is loaded.
    public func play() {
        if let player = audioPlayer, currentTrack != nil {
            activateSessionIfNeeded()
            if player.play() {
                isPlaying = true
                errorMessage = nil
                startProgressTimer()
                updateNowPlaying()
            } else {
                errorMessage = PlaybackError.playbackFailed("Audio player could not resume.").localizedDescription
            }
            return
        }

        if let currentTrack {
            startTrack(currentTrack)
        } else if let first = tracks.first {
            play(first, in: tracks)
        }
    }

    /// Pauses playback without clearing the active track or queue.
    public func pause() {
        audioPlayer?.pause()
        isPlaying = false
        if let player = audioPlayer {
            elapsed = player.currentTime
        }
        stopProgressTimer()
        updateNowPlaying()
    }

    /// Toggles between playing and paused states.
    public func togglePlayback() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    /// Stops playback, resets state, and clears Now Playing info.
    public func stop() {
        stopProgressTimer()
        audioPlayer?.stop()
        audioPlayer = nil
        delegateProxy = nil
        isPlaying = false
        currentTrack = nil
        currentIndex = nil
        queue = []
        baseQueue = []
        elapsed = 0
        duration = 0
        wasPlayingBeforeInterruption = false

        if enableSystemIntegration {
            nowPlayingCoordinator.clear()
            sessionManager.deactivate()
        }
    }

    /// Seeks to an absolute time in seconds.
    public func seek(to time: TimeInterval) {
        guard let player = audioPlayer else { return }
        let upperBound = max(duration, player.duration)
        let clamped = min(max(0, time), upperBound)
        player.currentTime = clamped
        elapsed = clamped
        updateNowPlaying()
    }

    /// Seeks to a normalized progress fraction in `0.0...1.0`.
    public func seek(toProgress progress: Double) {
        guard duration > 0 else { return }
        let clamped = min(1.0, max(0.0, progress))
        seek(to: clamped * duration)
    }

    public func skipForward(by seconds: TimeInterval = 15) {
        seek(to: elapsed + seconds)
    }

    public func skipBackward(by seconds: TimeInterval = 15) {
        seek(to: elapsed - seconds)
    }

    /// Advances to the next track in the queue.
    public func next() {
        guard !queue.isEmpty else { return }
        guard let index = currentIndex else {
            currentIndex = 0
            startTrack(queue[0])
            return
        }

        let nextIndex = index + 1
        if nextIndex < queue.count {
            currentIndex = nextIndex
            startTrack(queue[nextIndex])
        } else if repeatMode == .all {
            currentIndex = 0
            startTrack(queue[0])
        } else {
            // At end of queue with repeat off: pause at track start.
            audioPlayer?.pause()
            audioPlayer?.currentTime = 0
            elapsed = 0
            isPlaying = false
            stopProgressTimer()
            updateNowPlaying()
        }
    }

    /// Restarts the current track if past 3 seconds, otherwise moves to the previous track.
    public func previous() {
        guard !queue.isEmpty else { return }

        if elapsed > 3.0 {
            seek(to: 0)
            return
        }

        guard let index = currentIndex else {
            currentIndex = 0
            startTrack(queue[0])
            return
        }

        let prevIndex = index - 1
        if prevIndex >= 0 {
            currentIndex = prevIndex
            startTrack(queue[prevIndex])
        } else if repeatMode == .all {
            let lastIndex = queue.count - 1
            currentIndex = lastIndex
            startTrack(queue[lastIndex])
        } else {
            seek(to: 0)
        }
    }

    // MARK: - Shuffle & Repeat

    public func toggleShuffle() {
        setShuffle(!isShuffled)
    }

    public func setShuffle(_ enabled: Bool) {
        guard isShuffled != enabled else { return }
        isShuffled = enabled

        guard !queue.isEmpty else { return }

        if enabled {
            if let currentTrack {
                var remaining = baseQueue.filter { $0.id != currentTrack.id }
                remaining.shuffle()
                queue = [currentTrack] + remaining
                currentIndex = 0
            } else {
                queue = baseQueue.shuffled()
                currentIndex = nil
            }
        } else {
            queue = baseQueue
            if let currentTrack {
                currentIndex = queue.firstIndex(where: { $0.id == currentTrack.id })
            } else {
                currentIndex = nil
            }
        }

        updateNowPlaying()
    }

    public func cycleRepeat() {
        setRepeatMode(repeatMode.next)
    }

    public func setRepeatMode(_ mode: RepeatMode) {
        repeatMode = mode
        updateNowPlaying()
    }

    // MARK: - Queue Editing

    public func playNext(_ track: Track) {
        guard let currentIndex, !queue.isEmpty else {
            play(track)
            return
        }
        let insertIndex = min(currentIndex + 1, queue.count)
        queue.insert(track, at: insertIndex)
        if !baseQueue.contains(where: { $0.id == track.id }) {
            baseQueue.append(track)
        }
        updateNowPlaying()
    }

    public func appendToQueue(_ track: Track) {
        if queue.isEmpty {
            baseQueue = [track]
            queue = [track]
            currentIndex = 0
            startTrack(track)
            return
        }
        queue.append(track)
        baseQueue.append(track)
        updateNowPlaying()
    }

    public func removeFromQueue(at index: Int) {
        guard queue.indices.contains(index) else { return }
        let removed = queue.remove(at: index)
        if let baseIdx = baseQueue.firstIndex(where: { $0.id == removed.id }) {
            baseQueue.remove(at: baseIdx)
        }

        guard let activeIndex = currentIndex else { return }
        if index < activeIndex {
            currentIndex = activeIndex - 1
        } else if index == activeIndex {
            if queue.isEmpty {
                stop()
            } else {
                let nextIndex = min(activeIndex, queue.count - 1)
                currentIndex = nextIndex
                let wasPlaying = isPlaying
                startTrack(queue[nextIndex], autoPlay: wasPlaying)
            }
        }
        updateNowPlaying()
    }

    // MARK: - Private Playback Engine

    private func startTrack(_ track: Track, autoPlay: Bool = true) {
        stopProgressTimer()
        audioPlayer?.stop()
        audioPlayer = nil
        delegateProxy = nil

        let url = library.fileURL(for: track)
        guard FileManager.default.fileExists(atPath: url.path) else {
            currentTrack = track
            isPlaying = false
            elapsed = 0
            duration = track.duration
            errorMessage = PlaybackError.fileNotFound(track.displayTitle).localizedDescription
            updateNowPlaying()
            return
        }

        do {
            activateSessionIfNeeded()
            let player = try AVAudioPlayer(contentsOf: url)
            let proxy = AudioPlayerDelegateProxy(
                onDidFinishPlaying: { [weak self] successfully in
                    Task { @MainActor [weak self] in
                        self?.handlePlaybackFinished(successfully: successfully)
                    }
                },
                onDecodeError: { [weak self] error in
                    Task { @MainActor [weak self] in
                        self?.handleDecodeError(error)
                    }
                }
            )
            player.delegate = proxy
            player.volume = volume
            player.prepareToPlay()

            self.audioPlayer = player
            self.delegateProxy = proxy
            self.currentTrack = track
            self.elapsed = 0
            self.duration = player.duration > 0 ? player.duration : track.duration
            self.errorMessage = nil

            if autoPlay {
                if player.play() {
                    self.isPlaying = true
                    startProgressTimer()
                } else {
                    self.isPlaying = false
                    self.errorMessage = PlaybackError.playbackFailed("Audio player failed to start.").localizedDescription
                }
            } else {
                self.isPlaying = false
            }

            updateNowPlaying()
        } catch {
            self.currentTrack = track
            self.isPlaying = false
            self.elapsed = 0
            self.duration = track.duration
            self.errorMessage = PlaybackError.playbackFailed(error.localizedDescription).localizedDescription
            updateNowPlaying()
        }
    }

    private func handlePlaybackFinished(successfully: Bool) {
        stopProgressTimer()

        guard successfully else {
            isPlaying = false
            errorMessage = PlaybackError.playbackFailed("Playback ended unexpectedly.").localizedDescription
            updateNowPlaying()
            return
        }

        switch repeatMode {
        case .one:
            if let player = audioPlayer {
                player.currentTime = 0
                elapsed = 0
                if player.play() {
                    isPlaying = true
                    startProgressTimer()
                } else {
                    isPlaying = false
                }
                updateNowPlaying()
            } else if let currentTrack {
                startTrack(currentTrack)
            }

        case .all:
            if let index = currentIndex, !queue.isEmpty {
                let nextIndex = (index + 1) % queue.count
                currentIndex = nextIndex
                startTrack(queue[nextIndex])
            } else {
                isPlaying = false
                updateNowPlaying()
            }

        case .off:
            if let index = currentIndex, index + 1 < queue.count {
                let nextIndex = index + 1
                currentIndex = nextIndex
                startTrack(queue[nextIndex])
            } else {
                isPlaying = false
                elapsed = 0
                audioPlayer?.currentTime = 0
                updateNowPlaying()
            }
        }
    }

    private func handleDecodeError(_ error: Error?) {
        stopProgressTimer()
        isPlaying = false
        let message = error?.localizedDescription ?? "Unknown audio decode error."
        errorMessage = PlaybackError.playbackFailed(message).localizedDescription
        updateNowPlaying()
    }

    // MARK: - Progress Timer

    private func startProgressTimer() {
        stopProgressTimer()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.audioPlayer else { return }
                self.elapsed = player.currentTime
                if player.duration > 0, self.duration != player.duration {
                    self.duration = player.duration
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        progressTimer = timer
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    // MARK: - Library Synchronization

    private func handleRemovedTracks(_ removedIDs: Set<UUID>) {
        tracks = library.tracks
        let activeRemoved = currentTrack.map { removedIDs.contains($0.id) } ?? false

        queue.removeAll { removedIDs.contains($0.id) }
        baseQueue.removeAll { removedIDs.contains($0.id) }

        if activeRemoved {
            let wasPlaying = isPlaying
            if queue.isEmpty {
                stop()
            } else {
                let nextIndex = min(currentIndex ?? 0, queue.count - 1)
                currentIndex = nextIndex
                startTrack(queue[nextIndex], autoPlay: wasPlaying)
            }
        } else if let currentTrack {
            currentIndex = queue.firstIndex(where: { $0.id == currentTrack.id })
            updateNowPlaying()
        }
    }

    private func reconcileQueueWithLibrary() {
        let validIDs = Set(tracks.map(\.id))
        let removedIDs = Set(queue.map(\.id)).subtracting(validIDs)
        if !removedIDs.isEmpty {
            handleRemovedTracks(removedIDs)
        }
    }

    // MARK: - System Integration (Audio Session & Lock Screen)

    private func configureSystemIntegration() {
        do {
            try sessionManager.configure()
        } catch {
            // Non-fatal in simulator or restricted audio environments.
            errorMessage = nil
        }

        sessionManager.onInterruptionBegan = { [weak self] in
            guard let self else { return }
            self.wasPlayingBeforeInterruption = self.isPlaying
            if self.isPlaying {
                self.pause()
            }
        }

        sessionManager.onInterruptionEnded = { [weak self] shouldResume in
            guard let self else { return }
            let shouldResumePlayback = shouldResume && self.wasPlayingBeforeInterruption
            self.wasPlayingBeforeInterruption = false
            if shouldResumePlayback {
                self.play()
            }
        }

        sessionManager.onRouteUnavailable = { [weak self] in
            guard let self else { return }
            if self.isPlaying {
                self.pause()
            }
        }

        nowPlayingCoordinator.register(
            handlers: NowPlayingCoordinator.Handlers(
                onPlay: { [weak self] in self?.play() },
                onPause: { [weak self] in self?.pause() },
                onTogglePlayPause: { [weak self] in self?.togglePlayback() },
                onNext: { [weak self] in self?.next() },
                onPrevious: { [weak self] in self?.previous() },
                onSeek: { [weak self] time in self?.seek(to: time) }
            )
        )
    }

    private func activateSessionIfNeeded() {
        guard enableSystemIntegration else { return }
        try? sessionManager.activate()
    }

    private func updateNowPlaying() {
        guard enableSystemIntegration else { return }
        nowPlayingCoordinator.update(
            track: currentTrack,
            elapsed: elapsed,
            duration: duration,
            isPlaying: isPlaying,
            queueIndex: currentIndex,
            queueCount: queue.count,
            hasNext: hasNext,
            hasPrevious: hasPrevious
        )
    }
}

// MARK: - Sendable AVAudioPlayerDelegate Proxy

private final class AudioPlayerDelegateProxy: NSObject, AVAudioPlayerDelegate, Sendable {
    private let onDidFinishPlaying: @Sendable (Bool) -> Void
    private let onDecodeError: @Sendable (Error?) -> Void

    init(
        onDidFinishPlaying: @escaping @Sendable (Bool) -> Void,
        onDecodeError: @escaping @Sendable (Error?) -> Void
    ) {
        self.onDidFinishPlaying = onDidFinishPlaying
        self.onDecodeError = onDecodeError
        super.init()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onDidFinishPlaying(flag)
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        onDecodeError(error)
    }
}
