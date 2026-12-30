import Foundation

/// Kind of release an edition represents. Mirrors the `edition_type` catalog table.
enum EditionType: String, CaseIterable, Codable {
    case album
    case completeScore = "complete_score"
    case expanded
    case standard
    case live
    case demos
    case other

    var displayName: String {
        switch self {
        case .album: "Album"
        case .completeScore: "Complete cues"
        case .expanded: "Expanded / deluxe"
        case .standard: "Standard"
        case .live: "Live"
        case .demos: "Demos & sketches"
        case .other: "Other"
        }
    }

    /// Edition given to a work's first (default) edition.
    static func defaultType(for workType: WorkType) -> EditionType {
        switch workType {
        case .album, .soundtrack: .album
        default: .standard
        }
    }
}

/// One release of a work (commercial album, complete cues, …). Every piece belongs to exactly one.
/// Artwork, release date, label and catalogue number override the work's values when set.
struct WorkEdition: Identifiable, Hashable, Codable {
    let id: UUID
    var workId: UUID
    var editionType: EditionType
    /// Tells apart editions of the same type, e.g. "2021 Intrada 3CD".
    var subtitle: String?
    var sortOrder: Int

    var releaseDate: Date?
    var recordLabel: String?
    var catalogNumber: String?
    var artworkURL: URL?

    var spotifyId: String?
    var qobuzId: String?
    var mbid: String?
    var notes: String?

    /// "Complete cues · 2021 Intrada 3CD".
    var displayTitle: String {
        guard let subtitle, !subtitle.isEmpty else { return editionType.displayName }
        return "\(editionType.displayName) · \(subtitle)"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case workId = "work_id"
        case editionType = "edition_type"
        case subtitle
        case sortOrder = "sort_order"
        case releaseDate = "release_date"
        case recordLabel = "record_label"
        case catalogNumber = "catalog_number"
        case artworkURL = "artwork_url"
        case spotifyId = "spotify_id"
        case qobuzId = "qobuz_id"
        case mbid, notes
    }
}

extension WorkEdition {
    /// Decodes a `work_edition` row. Dates are Postgres `DATE` strings; an unknown type becomes `.other`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            workId: try c.decode(UUID.self, forKey: .workId),
            editionType: try c.decodeIfPresent(String.self, forKey: .editionType)
                .flatMap(EditionType.init(rawValue:)) ?? .other,
            subtitle: try c.decodeIfPresent(String.self, forKey: .subtitle),
            sortOrder: try c.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0,
            releaseDate: DBDate.parse(try c.decodeIfPresent(String.self, forKey: .releaseDate)),
            recordLabel: try c.decodeIfPresent(String.self, forKey: .recordLabel),
            catalogNumber: try c.decodeIfPresent(String.self, forKey: .catalogNumber),
            artworkURL: try c.decodeIfPresent(String.self, forKey: .artworkURL).flatMap { URL(string: $0) },
            spotifyId: try c.decodeIfPresent(String.self, forKey: .spotifyId),
            qobuzId: try c.decodeIfPresent(String.self, forKey: .qobuzId),
            mbid: try c.decodeIfPresent(String.self, forKey: .mbid),
            notes: try c.decodeIfPresent(String.self, forKey: .notes)
        )
    }

    /// Order of editions inside a work: Album editions first, then alphabetical by title
    /// ("Complete cues", "Expanded / deluxe · 2021 …"). Editions of equal title keep a stable order by id.
    static func isInWorkOrder(_ a: WorkEdition, _ b: WorkEdition) -> Bool {
        let aAlbum = a.editionType == .album, bAlbum = b.editionType == .album
        if aAlbum != bAlbum { return aAlbum }
        switch a.displayTitle.localizedStandardCompare(b.displayTitle) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.id.uuidString < b.id.uuidString
        }
    }
}

/// A loose link between two pieces, e.g. an album track and a film cue it was made from.
struct PieceLink: Identifiable, Hashable, Codable {
    let id: UUID
    var pieceId: UUID
    var relatedPieceId: UUID
    var note: String?

    enum CodingKeys: String, CodingKey {
        case id
        case pieceId = "piece_id"
        case relatedPieceId = "related_piece_id"
        case note
    }
}
