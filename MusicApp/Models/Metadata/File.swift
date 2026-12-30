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

    var instrumentId: UUID?
    /// Joined from `instrument(*)`; nil for files that aren't tied to one instrument (audio, full scores).
    var instrument: Instrument?

    var instrumentName: String? { instrument?.name }

    enum CodingKeys: String, CodingKey {
        case id
        case pieceId = "piece_id"
        case sourceType = "source_type"
        case storageURL = "storage_url"
        case instrumentId = "instrument_id"
        case instrument
    }
}

extension File {
    /// Decodes a `file` row (with an optional embedded `instrument`).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            pieceId: try c.decodeIfPresent(UUID.self, forKey: .pieceId),
            sourceType: try c.decodeIfPresent(String.self, forKey: .sourceType)
                .flatMap(SourceType.init(rawValue:)) ?? .audio,
            storageURL: try c.decodeIfPresent(String.self, forKey: .storageURL).flatMap { URL(string: $0) },
            instrumentId: try c.decodeIfPresent(UUID.self, forKey: .instrumentId),
            instrument: try c.decodeIfPresent(Instrument.self, forKey: .instrument)
        )
    }
}
