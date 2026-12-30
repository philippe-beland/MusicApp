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

// MARK: - Editable details

/// The piece metadata the user can review and correct before importing.
/// Text fields are strings so they bind straight to the form; they are parsed on import.
struct ImportDetails: Equatable {
    var composer = ""
    var librettist = ""
    var copyright = ""
    var isrc = ""
    var keySignature = ""
    var timeSignature = ""
    var tempo = ""
    var pieceNumber = ""
    var genreId: UUID?
    /// Measured from the audio, so it is shown but not editable.
    var durationMS: Int?

    init() {}

    private static func formatTempo(_ bpm: Double) -> String {
        bpm.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(bpm)) : String(bpm)
    }

    /// The values a piece already has, so a form for an existing piece starts from them.
    init(piece: Piece) {
        composer = piece.composer ?? ""
        librettist = piece.librettist ?? ""
        copyright = piece.copyright ?? ""
        isrc = piece.isrc ?? ""
        keySignature = piece.keySignature ?? ""
        timeSignature = piece.timeSignature ?? ""
        tempo = piece.tempoBPM.map(Self.formatTempo) ?? ""
        pieceNumber = piece.pieceNumber.map(String.init) ?? ""
        genreId = piece.genreId
        durationMS = piece.durationMS
    }

    init(content: FileContentMetadata, pieceNumber: Int?, genreId: UUID?) {
        composer = content.composer?.trimmed ?? ""
        librettist = content.librettist?.trimmed ?? ""
        copyright = content.copyright?.trimmed ?? ""
        isrc = content.isrc?.trimmed ?? ""
        keySignature = content.keySignature?.trimmed ?? ""
        timeSignature = content.timeSignature?.trimmed ?? ""
        tempo = content.tempoBPM.map(Self.formatTempo) ?? ""
        self.pieceNumber = (pieceNumber ?? content.pieceNumber).map(String.init) ?? ""
        self.genreId = genreId
        durationMS = content.durationMS
    }

    var tempoBPM: Double? { Double(tempo.trimmed) }
    var pieceNumberValue: Int? { Int(pieceNumber.trimmed) }
}

// MARK: - Import item

/// One file attached to a piece (a guitar score, a bass score, the audio…).
struct ImportFile: Identifiable {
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
    /// Which instrument this file is for (e.g. "Bass"); matched against the instrument table on import.
    var instrumentName: String?
    var status: Status
    /// Embedded cover art (audio), previewed in the review and uploaded as the work's artwork.
    var artwork: ArtworkData?
    /// True while the file's contents are being read.
    var isInspecting = false
    /// Why the file's contents couldn't be read, if they couldn't.
    var inspectNote: String?

    var fileName: String { url.lastPathComponent }

    var isImportable: Bool {
        if case .unsupported = status { return false }
        return true
    }

    var isFinished: Bool {
        if case .done = status { return true }
        return false
    }

    var isFailed: Bool {
        if case .failed = status { return true }
        return false
    }

    /// Artwork images belong to the work, not to a piece.
    var belongsToWork: Bool { sourceType == .artwork }
}

/// One piece and every file that goes with it. The identity and details are edited once for all files.
struct ImportDraft: Identifiable {
    let id = UUID()
    var artist: String
    var work: String
    /// Which release of the work the piece belongs to (every piece belongs to one).
    var editionType: EditionType = .album
    /// Tells apart two editions of the same type; blank for a plain one.
    var editionSubtitle = ""
    var title: String
    var files: [ImportFile]

    /// Editable metadata, pre-filled from the files' contents.
    var details = ImportDetails()
    /// What the files themselves said, kept to mark which fields still hold the pre-filled value.
    var prefill = ImportDetails()
    /// When the piece already exists, replace its stored values with the ones above.
    var overwriteExisting = false

    /// Set when files are added to a piece that already exists (from its own page). The identity and
    /// details are then fixed, so only the files and their instruments are reviewed.
    struct Lock {
        let piece: Piece
        let workID: UUID
        let workArtworkURL: String?
        var pieceID: UUID { piece.id }
    }
    var lock: Lock?

    /// Files still to import.
    var pendingFiles: [ImportFile] { files.filter { $0.isImportable && !$0.isFinished } }
    var isFinished: Bool { !files.isEmpty && files.contains(where: \.isImportable) && pendingFiles.isEmpty }
    var isImporting: Bool { files.contains { $0.status == .importing } }
    var isInspecting: Bool { files.contains(where: \.isInspecting) }
    var hasFailure: Bool { files.contains(where: \.isFailed) }
    var hasImportableFile: Bool { files.contains(where: \.isImportable) }
    /// Only artwork is attached, so no piece is created.
    var isArtworkOnly: Bool { !files.isEmpty && files.allSatisfy(\.belongsToWork) }
    var artwork: ArtworkData? { files.lazy.compactMap(\.artwork).first }

    /// Files that group together share artist, work, edition and title.
    var groupKey: String {
        [artist, work, editionType.rawValue, editionSubtitle, title].map { $0.trimmed.lowercased() }.joined(separator: "|")
    }
}

extension ImportDetails {
    private static let textFields: [WritableKeyPath<ImportDetails, String>] = [
        \.composer, \.librettist, \.copyright, \.isrc, \.keySignature, \.timeSignature, \.tempo, \.pieceNumber,
    ]

    /// Fills the blanks of `details` (and of its `prefill` twin) from another file's contents.
    /// Anything already typed or pre-filled is kept, so the first file that knows a value wins.
    static func fillBlanks(_ details: inout ImportDetails, _ prefill: inout ImportDetails, from incoming: ImportDetails) {
        for field in textFields where details[keyPath: field].trimmed.isEmpty && !incoming[keyPath: field].isEmpty {
            details[keyPath: field] = incoming[keyPath: field]
            prefill[keyPath: field] = incoming[keyPath: field]
        }
        if details.genreId == nil, let genre = incoming.genreId {
            details.genreId = genre
            prefill.genreId = genre
        }
        if details.durationMS == nil, let duration = incoming.durationMS {
            details.durationMS = duration
            prefill.durationMS = duration
        }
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
