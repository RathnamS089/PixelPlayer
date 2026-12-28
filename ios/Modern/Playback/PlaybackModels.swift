import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Represents an audio track stored in the app's managed local library.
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

    /// Runtime-resolved URL to the managed local audio file (not persisted in JSON).
    public var fileURL: URL?
    /// Runtime-resolved URL to the cached artwork image file (not persisted in JSON).
    public var artworkFileURL: URL?
    /// Optional in-memory artwork data (useful for previews and unit tests; not persisted in JSON).
    public var inlineArtworkData: Data?

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case artist
        case album
        case duration
        case trackNumber
        case fileName
        case originalFileName
        case fileExtension
        case fileSize
        case artworkFileName
        case dateAdded
        case contentHash
    }

    public init(
        id: UUID = UUID(),
        title: String,
        artist: String = "",
        album: String = "",
        duration: TimeInterval = 0,
        trackNumber: Int? = nil,
        fileName: String,
        originalFileName: String? = nil,
        fileExtension: String = "",
        fileSize: Int64 = 0,
        artworkFileName: String? = nil,
        dateAdded: Date = Date(),
        contentHash: String? = nil,
        fileURL: URL? = nil,
        artworkFileURL: URL? = nil,
        inlineArtworkData: Data? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = max(0, duration)
        self.trackNumber = trackNumber
        self.fileName = fileName
        self.originalFileName = originalFileName ?? fileName
        self.fileExtension = fileExtension
        self.fileSize = max(0, fileSize)
        self.artworkFileName = artworkFileName
        self.dateAdded = dateAdded
        self.contentHash = contentHash
        self.fileURL = fileURL
        self.artworkFileURL = artworkFileURL
        self.inlineArtworkData = inlineArtworkData
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        let stem = URL(fileURLWithPath: originalFileName).deletingPathExtension().lastPathComponent
        return stem.isEmpty ? originalFileName : stem
    }

    public var displayArtist: String {
        let trimmed = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Unknown Artist" : trimmed
    }

    public var displayAlbum: String {
        let trimmed = album.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Unknown Album" : trimmed
    }

    public var formattedDuration: String {
        duration.playbackFormatted
    }

    #if canImport(UIKit)
    /// Cached decoded artwork image from the managed artwork file or inline data.
    public var artwork: UIImage? {
        if let artworkFileURL {
            if let cached = ArtworkImageCache.shared.image(forTrackID: id, fileURL: artworkFileURL) {
                return cached
            }
        }
        if let inlineArtworkData {
            return ArtworkImageCache.shared.image(forTrackID: id, data: inlineArtworkData)
        }
        return nil
    }
    #endif

    public static func == (lhs: Track, rhs: Track) -> Bool {
        lhs.id == rhs.id &&
        lhs.title == rhs.title &&
        lhs.artist == rhs.artist &&
        lhs.album == rhs.album &&
        lhs.duration == rhs.duration &&
        lhs.trackNumber == rhs.trackNumber &&
        lhs.fileName == rhs.fileName &&
        lhs.originalFileName == rhs.originalFileName &&
        lhs.fileExtension == rhs.fileExtension &&
        lhs.fileSize == rhs.fileSize &&
        lhs.artworkFileName == rhs.artworkFileName &&
        lhs.dateAdded == rhs.dateAdded &&
        lhs.contentHash == rhs.contentHash &&
        lhs.fileURL == rhs.fileURL &&
        lhs.artworkFileURL == rhs.artworkFileURL
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Playback repeat behavior.
public enum RepeatMode: String, CaseIterable, Codable, Sendable {
    case off
    case all
    case one

    public var next: RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    public var systemImageName: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    public var label: String {
        switch self {
        case .off: return "Repeat Off"
        case .all: return "Repeat All"
        case .one: return "Repeat One"
        }
    }
}

/// Details of a single file that failed to import.
public struct ImportFailure: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let fileName: String
    public let reason: String

    public init(id: UUID = UUID(), fileName: String, reason: String) {
        self.id = id
        self.fileName = fileName
        self.reason = reason
    }
}

/// Summary of an import operation.
public struct ImportResult: Sendable, Equatable {
    public let imported: [Track]
    public let skippedDuplicates: Int
    public let failedFiles: [ImportFailure]

    public var totalImported: Int { imported.count }

    public init(
        imported: [Track] = [],
        skippedDuplicates: Int = 0,
        failedFiles: [ImportFailure] = []
    ) {
        self.imported = imported
        self.skippedDuplicates = skippedDuplicates
        self.failedFiles = failedFiles
    }
}

/// Structured errors produced by the library and playback backend.
public enum PlaybackError: LocalizedError, Sendable, Equatable {
    case fileNotFound(String)
    case unsupportedFormat(String)
    case securityScopeDenied(String)
    case importFailed(String)
    case playbackFailed(String)
    case libraryPersistenceFailed(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let name):
            return "Audio file could not be found: \(name)"
        case .unsupportedFormat(let name):
            return "Unsupported audio format: \(name)"
        case .securityScopeDenied(let name):
            return "Permission denied while reading: \(name)"
        case .importFailed(let reason):
            return "Import failed: \(reason)"
        case .playbackFailed(let reason):
            return "Playback failed: \(reason)"
        case .libraryPersistenceFailed(let reason):
            return "Could not save library: \(reason)"
        }
    }
}

public extension TimeInterval {
    /// Formats a time interval as `m:ss` or `h:mm:ss`.
    var playbackFormatted: String {
        guard isFinite, !isNaN else { return "0:00" }
        let totalSeconds = max(0, Int(self.rounded(.down)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%d:%02d", minutes, seconds)
        }
    }
}

#if canImport(UIKit)
/// Thread-safe in-memory cache for decoded track artwork images.
public final class ArtworkImageCache: @unchecked Sendable {
    public static let shared = ArtworkImageCache()

    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 200
        cache.totalCostLimit = 64 * 1024 * 1024 // 64 MB
    }

    public func image(forTrackID id: UUID, fileURL: URL) -> UIImage? {
        let key = "\(id.uuidString):\(fileURL.lastPathComponent)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let data = try? Data(contentsOf: fileURL),
              let image = UIImage(data: data) else {
            return nil
        }
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: key, cost: max(1, cost))
        return image
    }

    public func image(forTrackID id: UUID, data: Data) -> UIImage? {
        let key = "\(id.uuidString):inline" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let image = UIImage(data: data) else {
            return nil
        }
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: key, cost: max(1, cost))
        return image
    }

    public func removeImage(forTrackID id: UUID, artworkFileName: String?) {
        if let artworkFileName {
            cache.removeObject(forKey: "\(id.uuidString):\(artworkFileName)" as NSString)
        }
        cache.removeObject(forKey: "\(id.uuidString):inline" as NSString)
    }

    public func removeAll() {
        cache.removeAllObjects()
    }
}
#endif
