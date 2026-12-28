# PixelPlayer iOS Playback Backend API

Standalone Swift files in `PixelPlayer/ios/Modern/Playback/` (compiled into the `PixelPlayer` target via `project.yml`).
Aligned with the parent SwiftUI contract (`PlaybackStore`, `Track`, `RepeatMode`). Modern iOS 27 / Swift 6-clean concurrency, `@MainActor @Observable`, `AVFoundation`, `MediaPlayer`, `UniformTypeIdentifiers`. No bundled music.

## Files
- `PlaybackModels.swift` — `Track`, `RepeatMode`, `ImportResult`, `ImportFailure`, `PlaybackError`, `ArtworkImageCache`, `TimeInterval.playbackFormatted`
- `AudioMetadataExtractor.swift` — async `AVURLAsset` metadata & artwork extraction
- `AudioLibraryStore.swift` — security-scoped file/directory import, copy into managed directory, SHA-256 deduplication, JSON catalog persistence & disk reconciliation
- `AudioSessionManager.swift` — `AVAudioSession` `.playback` category, interruption handling, route-change pause
- `NowPlayingCoordinator.swift` — `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` lock screen / Control Center controls
- `PlaybackStore.swift` — `@MainActor @Observable final class PlaybackStore` (`AVAudioPlayer`, queue, shuffle, repeat, seek, progress timer, isolated UI-test init)

---

## Core Types (`PlaybackModels.swift`)

```swift
public struct Track: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var artist: String
    public var album: String
    public var duration: TimeInterval
    public var trackNumber: Int?
    public var fileName: String
    public var originalFileName: String
    public var fileExtension: String
    public var fileSize: Int64
    public var artworkFileName: String?
    public var dateAdded: Date
    public var contentHash: String?

    // Non-persisted runtime helpers populated on load/import:
    public var fileURL: URL?
    public var artworkFileURL: URL?

    #if canImport(UIKit)
    public var artwork: UIImage? { get } // Cached lookup from artworkFileURL / artworkData
    #endif

    public var displayTitle: String { get }
    public var displayArtist: String { get }
    public var displayAlbum: String { get }
    public var formattedDuration: String { get }
}

public enum RepeatMode: String, CaseIterable, Codable, Sendable {
    case off
    case all
    case one

    public var next: RepeatMode { get }
    public var systemImageName: String { get }
    public var label: String { get }
}

public struct ImportFailure: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let fileName: String
    public let reason: String
}

public struct ImportResult: Sendable, Equatable {
    public let imported: [Track]
    public let skippedDuplicates: Int
    public let failedFiles: [ImportFailure]
    public var totalImported: Int { get }
}
```

---

## Primary Store (`PlaybackStore.swift`)

```swift
@MainActor
@Observable
public final class PlaybackStore {
    // Supported file types for SwiftUI .fileImporter
    public static let supportedFileExtensions: Set<String>
    public static let supportedAudioContentTypes: [UTType]
    public static let supportedPickerContentTypes: [UTType] // audio types + .folder

    // Observable state
    public private(set) var tracks: [Track]
    public private(set) var currentTrack: Track?
    public private(set) var queue: [Track]
    public private(set) var currentIndex: Int?
    public private(set) var isPlaying: Bool
    public private(set) var elapsed: TimeInterval
    public private(set) var duration: TimeInterval
    public var progress: Double { get } // 0.0 ... 1.0
    public private(set) var isShuffled: Bool
    public private(set) var repeatMode: RepeatMode
    public private(set) var isImporting: Bool
    public private(set) var errorMessage: String?
    public private(set) var lastImportResult: ImportResult?
    public var volume: Float // 0.0 ... 1.0
    public var hasNext: Bool { get }
    public var hasPrevious: Bool { get }
    public let libraryDirectoryURL: URL

    // Init (supports isolated temporary library for UI/unit tests)
    // Also honors env PIXELPLAYER_LIBRARY_PATH or launch arg "-ui-testing-isolated" when directoryURL == nil
    public init(
        directoryURL: URL? = nil,
        isolatedForTesting: Bool = false,
        enableSystemIntegration: Bool? = nil
    )

    public static func makeIsolatedForTesting(
        directoryURL: URL? = nil,
        enableSystemIntegration: Bool = false
    ) -> PlaybackStore

    // Library operations
    @discardableResult
    public func importFiles(_ urls: [URL]) async -> ImportResult
    public func reloadLibrary() async
    public func removeTrack(_ track: Track)
    public func removeTracks(at offsets: IndexSet)
    public func clearLibrary()
    public func clearError()
    public func filteredTracks(matching query: String) -> [Track]
    public func fileURL(for track: Track) -> URL

    // Playback operations
    public func play(_ track: Track)
    public func play(_ track: Track, in tracks: [Track])
    public func playAll(startingAt index: Int = 0)
    public func play()
    public func pause()
    public func togglePlayback()
    public func stop()
    public func seek(to time: TimeInterval)
    public func seek(toProgress progress: Double)
    public func skipForward(by seconds: TimeInterval = 15)
    public func skipBackward(by seconds: TimeInterval = 15)
    public func next()
    public func previous()
    public func toggleShuffle()
    public func setShuffle(_ enabled: Bool)
    public func cycleRepeat()
    public func setRepeatMode(_ mode: RepeatMode)

    // Queue management
    public func playNext(_ track: Track)
    public func appendToQueue(_ track: Track)
    public func removeFromQueue(at index: Int)
}
```

## Time Formatting Helper
```swift
extension TimeInterval {
    public var playbackFormatted: String // e.g. "3:42" or "1:02:15"
}
```
