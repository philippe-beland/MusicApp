import Foundation

// MARK: - Source types

extension SourceType {
    /// Maps a file extension to a source type. Mirrors Python `SUFFIX_TO_SOURCETYPE`.
    static func from(pathExtension ext: String) -> SourceType? {
        switch ext.lowercased() {
        case "xml", "musicxml": .musicxml
        case "mscz": .musescore
        case "gp", "gpx", "gp5": .guitarPro
        case "mid", "midi": .midi
        case "mp3", "m4a", "aac", "wav", "flac": .audio
        case "pdf": .pdfScore
        case "mp4", "mkv": .video
        case "jpg", "jpeg", "png", "webp": .artwork
        default: nil
        }
    }

    /// Parsed by the hosted Python service because there is no native Swift parser.
    var needsParseService: Bool {
        switch self {
        case .musicxml, .musescore, .midi: true
        default: false
        }
    }

    /// Bunny storage folder, or nil when the type can't be imported yet
    /// (Guitar Pro and video have no parser/folder in the Python pipeline either).
    var bunnyFolder: BunnyFolder? {
        switch self {
        case .audio: .audio
        case .musicxml, .musescore, .midi, .pdfScore: .scores
        case .artwork: .artwork
        case .guitarPro, .video: nil
        }
    }

    var importLabel: String {
        switch self {
        case .musicxml: "MusicXML"
        case .musescore: "MuseScore"
        case .guitarPro: "Guitar Pro"
        case .midi: "MIDI"
        case .audio: "Audio"
        case .pdfScore: "PDF"
        case .video: "Video"
        case .artwork: "Artwork"
        }
    }
}

// MARK: - Metadata

/// Metadata read from a file's contents (audio tags, parsed score). Every field is optional.
struct FileContentMetadata {
    var title: String?
    var pieceNumber: Int?
    var composer: String?
    var librettist: String?
    var copyright: String?
    var isrc: String?
    /// Free-text genre tag (audio); matched against the `genre` table at import.
    var genre: String?
    var keySignature: String?
    var timeSignature: String?
    var tempoBPM: Double?
    var durationMS: Int?
    /// Embedded cover art (audio only).
    var artwork: ArtworkData?
}

struct ArtworkData {
    var data: Data
    var fileExtension: String
}

// MARK: - Import item

/// One file queued for import, with the identity the user can still correct before importing.
struct ImportCandidate: Identifiable {
    enum Status: Equatable {
        case ready
        case importing
        case done(String)
        case failed(String)
        /// Not importable (unknown type, or a type with no storage folder yet).
        case unsupported(String)
    }

    let id = UUID()
    let url: URL
    let sourceType: SourceType?
    var artist: String
    var work: String
    var title: String
    var pieceNumber: Int?
    var instrumentName: String?
    var status: Status

    var fileName: String { url.lastPathComponent }
    var isImportable: Bool {
        if case .unsupported = status { return false }
        return true
    }
}

enum ImportError: LocalizedError {
    case unsupported(String)
    case missingTitle
    case uploadFailed(String)
    case parseServiceUnavailable(String)
    case parseFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let m): m
        case .missingTitle: "A piece title is required."
        case .uploadFailed(let m): "Upload failed: \(m)"
        case .parseServiceUnavailable(let m): "Parse service unavailable: \(m)"
        case .parseFailed(let m): "Could not parse file: \(m)"
        }
    }
}
