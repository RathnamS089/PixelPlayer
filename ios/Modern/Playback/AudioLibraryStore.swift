import AVFoundation
import CryptoKit
import Foundation
import Observation
import UniformTypeIdentifiers

/// Persisted on-disk catalog schema for the managed audio library.
private struct LibraryCatalog: Codable, Sendable {
    var version: Int = 1
    var tracks: [Track] = []
}

/// Manages local audio files, security-scoped imports, metadata extraction, artwork caching, and JSON persistence.
@MainActor
@Observable
public final class AudioLibraryStore {
    public nonisolated static let supportedFileExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "aif", "aiff", "caf", "flac", "alac", "mp4", "m4b", "m4r"
    ]

    public nonisolated static let supportedAudioContentTypes: [UTType] = {
        var types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        for ext in ["flac", "m4a", "aac", "caf"] {
            if let utType = UTType(filenameExtension: ext), !types.contains(utType) {
                types.append(utType)
            }
        }
        return types
    }()

    public nonisolated static let supportedPickerContentTypes: [UTType] = supportedAudioContentTypes + [.folder]

    public private(set) var tracks: [Track] = []
    public private(set) var isImporting: Bool = false
    public private(set) var lastImportResult: ImportResult?
    public private(set) var lastError: String?

    public let libraryDirectoryURL: URL

    /// Internal notification hook used by `PlaybackStore` to stay synchronized when tracks are removed.
    internal var onTracksRemoved: ((Set<UUID>) -> Void)?

    private var audioDirectoryURL: URL {
        libraryDirectoryURL.appendingPathComponent("Audio", isDirectory: true)
    }

    private var artworkDirectoryURL: URL {
        libraryDirectoryURL.appendingPathComponent("Artwork", isDirectory: true)
    }

    private var catalogFileURL: URL {
        libraryDirectoryURL.appendingPathComponent("library.json", isDirectory: false)
    }

    public init(directoryURL: URL? = nil, isolatedForTesting: Bool = false) {
        self.libraryDirectoryURL = Self.resolveLibraryDirectory(
            explicitURL: directoryURL,
            isolatedForTesting: isolatedForTesting
        )
        ensureDirectoriesExist()
        loadCatalogSynchronously()
    }

    /// Reloads the catalog from disk and reconciles any added or missing files in the managed `Audio` directory.
    public func reload() async {
        ensureDirectoriesExist()
        loadCatalogSynchronously()
        await adoptOrphanedAudioFiles()
    }

    /// Imports one or more security-scoped files or folders into the managed library.
    @discardableResult
    public func importFiles(from urls: [URL]) async -> ImportResult {
        guard !urls.isEmpty else {
            let empty = ImportResult()
            lastImportResult = empty
            return empty
        }

        ensureDirectoriesExist()
        isImporting = true
        lastError = nil
        defer { isImporting = false }

        let existingHashes = Set(tracks.compactMap(\.contentHash))
        let audioDir = audioDirectoryURL
        let artworkDir = artworkDirectoryURL

        let batchOutcome = await Task.detached(priority: .userInitiated) {
            await Self.performImportBatch(
                urls: urls,
                audioDirectoryURL: audioDir,
                artworkDirectoryURL: artworkDir,
                existingHashes: existingHashes
            )
        }.value

        var importedTracks: [Track] = []
        for var track in batchOutcome.imported {
            track = resolveRuntimeURLs(for: track)
            importedTracks.append(track)
        }

        if !importedTracks.isEmpty {
            tracks.append(contentsOf: importedTracks)
            persistCatalog()
        }

        let result = ImportResult(
            imported: importedTracks,
            skippedDuplicates: batchOutcome.skippedDuplicates,
            failedFiles: batchOutcome.failedFiles
        )
        lastImportResult = result

        if importedTracks.isEmpty, let firstFailure = batchOutcome.failedFiles.first {
            lastError = firstFailure.reason
        } else if !batchOutcome.failedFiles.isEmpty {
            let count = batchOutcome.failedFiles.count
            lastError = "\(count) file\(count == 1 ? "" : "s") could not be imported."
        }

        return result
    }

    public func removeTrack(_ track: Track) {
        removeTracks(withIDs: [track.id])
    }

    public func removeTracks(at offsets: IndexSet) {
        var ids = Set<UUID>()
        for index in offsets where tracks.indices.contains(index) {
            ids.insert(tracks[index].id)
        }
        removeTracks(withIDs: ids)
    }

    public func removeTracks(withIDs ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let removedTracks = tracks.filter { ids.contains($0.id) }
        guard !removedTracks.isEmpty else { return }

        let fm = FileManager.default
        for track in removedTracks {
            let audioURL = fileURL(for: track)
            try? fm.removeItem(at: audioURL)
            if let artworkURL = artworkURL(for: track) {
                try? fm.removeItem(at: artworkURL)
            }
            #if canImport(UIKit)
            ArtworkImageCache.shared.removeImage(forTrackID: track.id, artworkFileName: track.artworkFileName)
            #endif
        }

        tracks.removeAll { ids.contains($0.id) }
        persistCatalog()
        onTracksRemoved?(ids)
    }

    public func clearLibrary() {
        let allIDs = Set(tracks.map(\.id))
        removeTracks(withIDs: allIDs)
        // Also remove any untracked files inside Audio/ and Artwork/
        let fm = FileManager.default
        for directory in [audioDirectoryURL, artworkDirectoryURL] {
            if let contents = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                for item in contents {
                    try? fm.removeItem(at: item)
                }
            }
        }
        #if canImport(UIKit)
        ArtworkImageCache.shared.removeAll()
        #endif
        persistCatalog()
    }

    public func clearError() {
        lastError = nil
    }

    public func fileURL(for track: Track) -> URL {
        audioDirectoryURL.appendingPathComponent(track.fileName, isDirectory: false)
    }

    public func artworkURL(for track: Track) -> URL? {
        guard let artworkFileName = track.artworkFileName, !artworkFileName.isEmpty else {
            return nil
        }
        return artworkDirectoryURL.appendingPathComponent(artworkFileName, isDirectory: false)
    }

    public func artworkData(for track: Track) -> Data? {
        guard let url = artworkURL(for: track) else { return track.inlineArtworkData }
        return try? Data(contentsOf: url)
    }

    public func track(withID id: UUID) -> Track? {
        tracks.first { $0.id == id }
    }

    public func filteredTracks(matching query: String) -> [Track] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return tracks }
        return tracks.filter { track in
            track.displayTitle.localizedCaseInsensitiveContains(trimmed) ||
            track.displayArtist.localizedCaseInsensitiveContains(trimmed) ||
            track.displayAlbum.localizedCaseInsensitiveContains(trimmed) ||
            track.originalFileName.localizedCaseInsensitiveContains(trimmed)
        }
    }

    // MARK: - Private Directory & Persistence Helpers

    private static func resolveLibraryDirectory(explicitURL: URL?, isolatedForTesting: Bool) -> URL {
        if let explicitURL {
            return explicitURL
        }

        let env = ProcessInfo.processInfo.environment
        if let envPath = env["PIXELPLAYER_LIBRARY_PATH"], !envPath.isEmpty {
            return URL(fileURLWithPath: envPath, isDirectory: true)
        }

        let args = ProcessInfo.processInfo.arguments
        let launchIsolated = isolatedForTesting ||
            args.contains("-ui-testing-isolated") ||
            args.contains("--uitesting-isolated") ||
            env["PIXELPLAYER_ISOLATED_LIBRARY"] == "1"

        if launchIsolated {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent("PixelPlayerLibrary-\(UUID().uuidString)", isDirectory: true)
        }

        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory

        return base.appendingPathComponent("PixelPlayerLibrary", isDirectory: true)
    }

    private func ensureDirectoriesExist() {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: libraryDirectoryURL, withIntermediateDirectories: true)
            try fm.createDirectory(at: audioDirectoryURL, withIntermediateDirectories: true)
            try fm.createDirectory(at: artworkDirectoryURL, withIntermediateDirectories: true)
        } catch {
            lastError = PlaybackError.libraryPersistenceFailed(error.localizedDescription).localizedDescription
        }
    }

    private func loadCatalogSynchronously() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: catalogFileURL.path) else {
            tracks = []
            return
        }

        do {
            let data = try Data(contentsOf: catalogFileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let catalog = try decoder.decode(LibraryCatalog.self, from: data)

            var validTracks: [Track] = []
            var pruned = false
            for var track in catalog.tracks {
                let expectedAudioURL = fileURL(for: track)
                if fm.fileExists(atPath: expectedAudioURL.path) {
                    track = resolveRuntimeURLs(for: track)
                    validTracks.append(track)
                } else {
                    pruned = true
                    if let artworkURL = artworkURL(for: track) {
                        try? fm.removeItem(at: artworkURL)
                    }
                }
            }

            tracks = validTracks
            if pruned {
                persistCatalog()
            }
        } catch {
            lastError = PlaybackError.libraryPersistenceFailed(error.localizedDescription).localizedDescription
            tracks = []
        }
    }

    private func persistCatalog() {
        let catalog = LibraryCatalog(version: 1, tracks: tracks)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(catalog)
            try data.write(to: catalogFileURL, options: [.atomic])
        } catch {
            lastError = PlaybackError.libraryPersistenceFailed(error.localizedDescription).localizedDescription
        }
    }

    private func resolveRuntimeURLs(for track: Track) -> Track {
        var resolved = track
        resolved.fileURL = fileURL(for: track)
        if let artURL = artworkURL(for: track), FileManager.default.fileExists(atPath: artURL.path) {
            resolved.artworkFileURL = artURL
        } else {
            resolved.artworkFileURL = nil
        }
        return resolved
    }

    /// Scans `Audio/` for any valid audio files not currently indexed in `library.json` and adds them.
    private func adoptOrphanedAudioFiles() async {
        let knownFileNames = Set(tracks.map(\.fileName))
        let audioDir = audioDirectoryURL
        let artworkDir = artworkDirectoryURL

        let adopted: [Track] = await Task.detached(priority: .utility) {
            let fm = FileManager.default
            guard let urls = try? fm.contentsOfDirectory(
                at: audioDir,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else {
                return []
            }

            var discovered: [Track] = []
            for url in urls {
                let fileName = url.lastPathComponent
                guard !knownFileNames.contains(fileName),
                      Self.isSupportedAudioURL(url) else {
                    continue
                }
                let id = UUID()
                let metadata = await AudioMetadataExtractor.extract(from: url, fallbackFileName: fileName)
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                let hash = try? Self.sha256Hex(of: url)
                let artworkFileName = Self.saveArtworkIfPresent(
                    metadata.artworkData,
                    trackID: id,
                    artworkDirectoryURL: artworkDir
                )
                let track = Track(
                    id: id,
                    title: metadata.title,
                    artist: metadata.artist,
                    album: metadata.album,
                    duration: metadata.duration,
                    trackNumber: metadata.trackNumber,
                    fileName: fileName,
                    originalFileName: fileName,
                    fileExtension: url.pathExtension.lowercased(),
                    fileSize: size,
                    artworkFileName: artworkFileName,
                    dateAdded: Date(),
                    contentHash: hash
                )
                discovered.append(track)
            }
            return discovered
        }.value

        if !adopted.isEmpty {
            tracks.append(contentsOf: adopted.map { resolveRuntimeURLs(for: $0) })
            persistCatalog()
        }
    }

    // MARK: - Off-Main-Actor Import Pipeline

    private struct BatchImportOutcome: Sendable {
        var imported: [Track] = []
        var skippedDuplicates: Int = 0
        var failedFiles: [ImportFailure] = []
    }

    private nonisolated static func performImportBatch(
        urls: [URL],
        audioDirectoryURL: URL,
        artworkDirectoryURL: URL,
        existingHashes: Set<String>
    ) async -> BatchImportOutcome {
        var outcome = BatchImportOutcome()
        var seenHashes = existingHashes

        for inputURL in urls {
            let didStartScope = inputURL.startAccessingSecurityScopedResource()
            defer {
                if didStartScope {
                    inputURL.stopAccessingSecurityScopedResource()
                }
            }

            let candidateFiles = collectCandidateAudioFiles(from: inputURL)
            if candidateFiles.isEmpty {
                let isDir = (try? inputURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    outcome.failedFiles.append(
                        ImportFailure(
                            fileName: inputURL.lastPathComponent,
                            reason: "No supported audio files found in folder."
                        )
                    )
                } else {
                    outcome.failedFiles.append(
                        ImportFailure(
                            fileName: inputURL.lastPathComponent,
                            reason: PlaybackError.unsupportedFormat(inputURL.lastPathComponent).localizedDescription
                        )
                    )
                }
                continue
            }

            for sourceURL in candidateFiles {
                let originalName = sourceURL.lastPathComponent
                let ext = sourceURL.pathExtension.lowercased()
                let trackID = UUID()
                let sanitizedStem = sanitizeFileName(sourceURL.deletingPathExtension().lastPathComponent)
                let destinationName = ext.isEmpty
                    ? "\(trackID.uuidString)-\(sanitizedStem)"
                    : "\(trackID.uuidString)-\(sanitizedStem).\(ext)"
                let destinationURL = audioDirectoryURL.appendingPathComponent(destinationName, isDirectory: false)

                do {
                    try copyExternalFile(from: sourceURL, to: destinationURL)
                } catch {
                    outcome.failedFiles.append(
                        ImportFailure(
                            fileName: originalName,
                            reason: error.localizedDescription
                        )
                    )
                    continue
                }

                // Compute SHA-256 fingerprint for deduplication.
                let hash = try? sha256Hex(of: destinationURL)
                if let hash, seenHashes.contains(hash) {
                    try? FileManager.default.removeItem(at: destinationURL)
                    outcome.skippedDuplicates += 1
                    continue
                }

                // Validate playability with AVAudioPlayer before committing to catalog.
                let validationPlayer: AVAudioPlayer
                do {
                    validationPlayer = try AVAudioPlayer(contentsOf: destinationURL)
                } catch {
                    try? FileManager.default.removeItem(at: destinationURL)
                    outcome.failedFiles.append(
                        ImportFailure(
                            fileName: originalName,
                            reason: "Unreadable or unsupported audio file (\(error.localizedDescription))."
                        )
                    )
                    continue
                }

                let metadata = await AudioMetadataExtractor.extract(
                    from: destinationURL,
                    fallbackFileName: originalName
                )
                let finalDuration = metadata.duration > 0 ? metadata.duration : max(0, validationPlayer.duration)
                let fileSize = (try? destinationURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                let artworkFileName = saveArtworkIfPresent(
                    metadata.artworkData,
                    trackID: trackID,
                    artworkDirectoryURL: artworkDirectoryURL
                )

                if let hash {
                    seenHashes.insert(hash)
                }

                let track = Track(
                    id: trackID,
                    title: metadata.title,
                    artist: metadata.artist,
                    album: metadata.album,
                    duration: finalDuration,
                    trackNumber: metadata.trackNumber,
                    fileName: destinationName,
                    originalFileName: originalName,
                    fileExtension: ext,
                    fileSize: fileSize,
                    artworkFileName: artworkFileName,
                    dateAdded: Date(),
                    contentHash: hash
                )
                outcome.imported.append(track)
            }
        }

        return outcome
    }

    private nonisolated static func collectCandidateAudioFiles(from url: URL) -> [URL] {
        let fm = FileManager.default
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false

        if !isDirectory {
            return isSupportedAudioURL(url) ? [url] : []
        }

        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var found: [URL] = []
        while let next = enumerator.nextObject() as? URL {
            let isFile = (try? next.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            if isFile && isSupportedAudioURL(next) {
                found.append(next)
            }
        }
        return found.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private nonisolated static func isSupportedAudioURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if supportedFileExtensions.contains(ext) {
            return true
        }
        if let contentType = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType {
            return contentType.conforms(to: .audio)
        }
        return false
    }

    private nonisolated static func copyExternalFile(from sourceURL: URL, to destinationURL: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }

        var coordinatorError: NSError?
        var copyError: Error?

        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                try fm.copyItem(at: coordinatedURL, to: destinationURL)
            } catch {
                copyError = error
            }
        }

        if let copyError {
            throw copyError
        }
        if let coordinatorError {
            // Fallback to direct copy for local/temporary URLs where coordination is unavailable.
            try fm.copyItem(at: sourceURL, to: destinationURL)
            _ = coordinatorError
        }
    }

    private nonisolated static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = (try? handle.read(upToCount: 64 * 1024)) ?? nil
            if let chunk, !chunk.isEmpty {
                hasher.update(data: chunk)
                return true
            }
            return false
        }) {}

        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func saveArtworkIfPresent(
        _ data: Data?,
        trackID: UUID,
        artworkDirectoryURL: URL
    ) -> String? {
        guard let data, !data.isEmpty else { return nil }
        let isPNG = data.count >= 4 &&
            data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47
        let ext = isPNG ? "png" : "jpg"
        let fileName = "\(trackID.uuidString).\(ext)"
        let url = artworkDirectoryURL.appendingPathComponent(fileName, isDirectory: false)
        do {
            try data.write(to: url, options: [.atomic])
            return fileName
        } catch {
            return nil
        }
    }

    private nonisolated static func sanitizeFileName(_ stem: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let sanitized = stem
            .unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "-" }
        let collapsed = String(sanitized)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if collapsed.isEmpty {
            return "track"
        }
        return String(collapsed.prefix(48))
    }
}
