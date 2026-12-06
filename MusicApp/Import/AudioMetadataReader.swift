import AVFoundation
import Foundation

/// Reads tags, duration and embedded cover art from an audio file with AVFoundation.
/// Replaces the mutagen part of the Python `AudioParser`. Tempo/key estimation (librosa)
/// is not ported.
enum AudioMetadataReader {
    static func read(_ url: URL) async throws -> FileContentMetadata {
        let asset = AVURLAsset(url: url)
        let (items, duration) = try await asset.load(.metadata, .duration)

        var title, artist, composer, copyright, isrc, genre: String?
        var artworkData: Data?

        for item in items {
            guard let id = item.identifier else { continue }
            switch id {
            case .commonIdentifierTitle, .id3MetadataTitleDescription, .iTunesMetadataSongName:
                if title == nil { title = await text(item) }
            case .commonIdentifierArtist, .id3MetadataLeadPerformer, .iTunesMetadataArtist:
                if artist == nil { artist = await text(item) }
            case .id3MetadataComposer, .iTunesMetadataComposer:
                if composer == nil { composer = await text(item) }
            case .commonIdentifierCopyrights, .id3MetadataCopyright, .iTunesMetadataCopyright:
                if copyright == nil { copyright = await text(item) }
            case .id3MetadataInternationalStandardRecordingCode:
                if isrc == nil { isrc = await text(item) }
            case .id3MetadataContentType, .iTunesMetadataUserGenre:
                if genre == nil { genre = await text(item) }
            case .commonIdentifierArtwork, .id3MetadataAttachedPicture, .iTunesMetadataCoverArt:
                if artworkData == nil { artworkData = try? await item.load(.dataValue) }
            default:
                break
            }
        }

        let seconds = duration.seconds
        return FileContentMetadata(
            title: title,
            // Same fallback as the Python parser: the performer stands in when no composer tag exists.
            composer: composer ?? artist,
            copyright: copyright,
            isrc: isrc,
            genre: genre,
            durationMS: seconds.isFinite && seconds > 0 ? Int(seconds * 1000) : nil,
            artwork: artworkData.map { ArtworkData(data: $0, fileExtension: imageExtension(for: $0)) }
        )
    }

    private static func text(_ item: AVMetadataItem) async -> String? {
        let value = try? await item.load(.stringValue)
        return value?.trimmedOrNil
    }

    private static func imageExtension(for data: Data) -> String {
        data.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? "png" : "jpg"
    }
}
