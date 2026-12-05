import Foundation

enum SourceType: String, Codable {
    case musicxml
    case musescore
    case guitarPro = "guitar_pro"
    case midi
    case audio
    case pdfScore = "pdf_score"
    case video
    case artwork
}

struct File: Identifiable, Hashable, Codable {
    let id: UUID
    var pieceId: UUID?

    var sourceType: SourceType
    var storageURL: URL?
    var isPrimary: Bool = false

    var instrumentId: UUID?
    /// Joined from `instrument(*)`; nil for files that aren't tied to one instrument (audio, full scores).
    var instrument: Instrument?

    var instrumentName: String? { instrument?.name }
}
