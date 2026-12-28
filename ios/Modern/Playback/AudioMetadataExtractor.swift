import AVFoundation
import Foundation

/// Metadata extracted from a local audio file.
public struct ExtractedMetadata: Sendable {
    public let title: String
    public let artist: String
    public let album: String
    public let duration: TimeInterval
    public let trackNumber: Int?
    public let artworkData: Data?

    public init(
        title: String,
        artist: String = "",
        album: String = "",
        duration: TimeInterval = 0,
        trackNumber: Int? = nil,
        artworkData: Data? = nil
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = max(0, duration)
        self.trackNumber = trackNumber
        self.artworkData = artworkData
    }
}

/// Extracts metadata and embedded artwork from local audio files using modern async AVFoundation APIs.
public enum AudioMetadataExtractor {
    public static func extract(from url: URL, fallbackFileName: String? = nil) async -> ExtractedMetadata {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])

        var title = ""
        var artist = ""
        var album = ""
        var trackNumber: Int?
        var artworkData: Data?
        var duration: TimeInterval = 0

        if let cmDuration = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(cmDuration)
            if seconds.isFinite, !seconds.isNaN, seconds > 0 {
                duration = seconds
            }
        }

        if let commonItems = try? await asset.load(.commonMetadata) {
            for item in commonItems {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if title.isEmpty, let value = try? await item.load(.stringValue) {
                        title = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyArtist:
                    if artist.isEmpty, let value = try? await item.load(.stringValue) {
                        artist = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyAlbumName:
                    if album.isEmpty, let value = try? await item.load(.stringValue) {
                        album = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyArtwork:
                    if artworkData == nil, let data = try? await item.load(.dataValue), !data.isEmpty {
                        artworkData = data
                    }
                default:
                    break
                }
            }
        }

        // Check format-specific metadata for track number and missing tags.
        if trackNumber == nil || title.isEmpty || artist.isEmpty || album.isEmpty || artworkData == nil {
            if let allItems = try? await asset.load(.metadata) {
                for item in allItems {
                    guard let identifier = item.identifier else { continue }
                    switch identifier {
                    case .id3MetadataTrackNumber, .iTunesMetadataTrackNumber:
                        if trackNumber == nil {
                            trackNumber = await parseTrackNumber(from: item)
                        }
                    case .id3MetadataTitleDescription, .iTunesMetadataSongName:
                        if title.isEmpty, let value = try? await item.load(.stringValue) {
                            title = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    case .id3MetadataLeadPerformer, .id3MetadataOriginalArtist, .iTunesMetadataArtist, .iTunesMetadataAlbumArtist:
                        if artist.isEmpty, let value = try? await item.load(.stringValue) {
                            artist = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    case .id3MetadataAlbumTitle, .iTunesMetadataAlbum:
                        if album.isEmpty, let value = try? await item.load(.stringValue) {
                            album = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    case .id3MetadataAttachedPicture, .iTunesMetadataCoverArt:
                        if artworkData == nil, let data = try? await item.load(.dataValue), !data.isEmpty {
                            artworkData = data
                        }
                    default:
                        break
                    }
                }
            }
        }

        // Fallback duration via AVAudioPlayer if AVURLAsset reported 0 or indefinite.
        if duration <= 0, let player = try? AVAudioPlayer(contentsOf: url) {
            if player.duration.isFinite, player.duration > 0 {
                duration = player.duration
            }
        }

        if title.isEmpty {
            let sourceName = fallbackFileName ?? url.lastPathComponent
            title = cleanTitle(fromFileName: sourceName)
        }

        return ExtractedMetadata(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            trackNumber: trackNumber,
            artworkData: artworkData
        )
    }

    private static func parseTrackNumber(from item: AVMetadataItem) async -> Int? {
        if let number = try? await item.load(.numberValue) {
            let value = number.intValue
            return value > 0 ? value : nil
        }
        if let text = try? await item.load(.stringValue) {
            // Handles formats like "3/12" or "03"
            let firstPart = text.split(separator: "/").first.map(String.init) ?? text
            if let parsed = Int(firstPart.trimmingCharacters(in: .whitespacesAndNewlines)), parsed > 0 {
                return parsed
            }
        }
        if let data = try? await item.load(.dataValue), data.count >= 4 {
            // MP4/iTunes trkn atom stores 2 padding bytes + 2-byte big-endian track number
            let value = (Int(data[2]) << 8) | Int(data[3])
            return value > 0 ? value : nil
        }
        return nil
    }

    private static func cleanTitle(fromFileName fileName: String) -> String {
        let stem = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        let cleaned = stem
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fileName : cleaned
    }
}
