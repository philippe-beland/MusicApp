import Foundation

struct Piece: Identifiable, Hashable, Codable {
    let id: UUID
    /// Parent work id (`piece.work_id`); `work` itself is attached when the library is assembled.
    var workId: UUID?
    /// The edition (release) this piece belongs to (`piece.edition_id`).
    var editionId: UUID
    var work: Work?

    // External IDs
    var mbid: String?
    var spotifyId: String?
    var qobuzId: String?
    var isrc: String?
    
    var title: String
    var pieceNumber: Int?
    var language: String?
    var composer: String?
    var librettist: String?
    var copyright: String?
    /// Role → names (JSONB), e.g. `["lyricist": ["…"]]`.
    var contributors: [String: [String]]?
    
    var keySignature: String?
    var modalFlavor: String?
    var timeSignature: String?
    var tempoBPM: Double?
    var durationMS: Int?
    
    var difficultyLevel: String?
    var feel: String?
    /// Not a column — the root genre resolved from `genreId`'s hierarchy, for the genre UI.
    var genre: Genre?
    /// The specific genre id and name (may be a subgenre like "Thrash Metal").
    var genreId: UUID?
    /// Not a column — the specific genre's name, resolved from `genreId`.
    var genreName: String?
    var form: String?
    
    var sceneDescription: String?
    var timecode: String?

    // Status flags
    var listened: Bool = false
    var scoreRead: Bool = false
    var transcribed: Bool = false
    var analyzed: Bool = false
    /// Album-only practice statuses (bass, guitar, guitar solo); other work types never use them.
    var playedBass: Bool = false
    var playedGuitar: Bool = false
    var playedGuitarSolo: Bool = false

    // Not columns — attached when the library is assembled.
    var sections: [Section]?
    var files: [File]?
    var credits: [Credit]?
    /// Leitmotif occurrences tagged in this piece, in piece order.
    var leitmotifs: [PieceLeitmotif]?
    /// Loose links to related pieces (album track ↔ cue), in both directions.
    var links: [PieceLink]?

    enum CodingKeys: String, CodingKey {
        case id
        case workId = "work_id"
        case editionId = "edition_id"
        case mbid
        case spotifyId = "spotify_id"
        case qobuzId = "qobuz_id"
        case isrc, title
        case pieceNumber = "piece_number"
        case language, composer, librettist, copyright, contributors
        case keySignature = "key_signature"
        case modalFlavor = "modal_flavor"
        case timeSignature = "time_signature"
        case tempoBPM = "tempo_bpm"
        case durationMS = "duration_ms"
        case difficultyLevel = "difficulty_level"
        case feel
        case genreId = "genre_id"
        case form
        case sceneDescription = "scene_description"
        case timecode = "time_code"
        case listened
        case scoreRead = "score_read"
        case transcribed, analyzed
        case playedBass = "played_bass"
        case playedGuitar = "played_guitar"
        case playedGuitarSolo = "played_guitar_solo"
    }
}

extension Piece {
    /// Decodes a `piece` row. NULL status flags read as false, a NULL title as "Untitled",
    /// and `contributors` (JSONB) is kept only when it is a `{role: [names]}` object.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            workId: try c.decodeIfPresent(UUID.self, forKey: .workId),
            editionId: try c.decode(UUID.self, forKey: .editionId),
            mbid: try c.decodeIfPresent(String.self, forKey: .mbid),
            spotifyId: try c.decodeIfPresent(String.self, forKey: .spotifyId),
            qobuzId: try c.decodeIfPresent(String.self, forKey: .qobuzId),
            isrc: try c.decodeIfPresent(String.self, forKey: .isrc),
            title: try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled",
            pieceNumber: try c.decodeIfPresent(Int.self, forKey: .pieceNumber),
            language: try c.decodeIfPresent(String.self, forKey: .language),
            composer: try c.decodeIfPresent(String.self, forKey: .composer),
            librettist: try c.decodeIfPresent(String.self, forKey: .librettist),
            copyright: try c.decodeIfPresent(String.self, forKey: .copyright),
            contributors: (try? c.decodeIfPresent([String: [String]].self, forKey: .contributors)) ?? nil,
            keySignature: try c.decodeIfPresent(String.self, forKey: .keySignature),
            modalFlavor: try c.decodeIfPresent(String.self, forKey: .modalFlavor),
            timeSignature: try c.decodeIfPresent(String.self, forKey: .timeSignature),
            tempoBPM: try c.decodeIfPresent(Double.self, forKey: .tempoBPM),
            durationMS: try c.decodeIfPresent(Int.self, forKey: .durationMS),
            difficultyLevel: try c.decodeIfPresent(String.self, forKey: .difficultyLevel),
            feel: try c.decodeIfPresent(String.self, forKey: .feel),
            genreId: try c.decodeIfPresent(UUID.self, forKey: .genreId),
            form: try c.decodeIfPresent(String.self, forKey: .form),
            sceneDescription: try c.decodeIfPresent(String.self, forKey: .sceneDescription),
            timecode: try c.decodeIfPresent(String.self, forKey: .timecode),
            listened: try c.decodeIfPresent(Bool.self, forKey: .listened) ?? false,
            scoreRead: try c.decodeIfPresent(Bool.self, forKey: .scoreRead) ?? false,
            transcribed: try c.decodeIfPresent(Bool.self, forKey: .transcribed) ?? false,
            analyzed: try c.decodeIfPresent(Bool.self, forKey: .analyzed) ?? false,
            playedBass: try c.decodeIfPresent(Bool.self, forKey: .playedBass) ?? false,
            playedGuitar: try c.decodeIfPresent(Bool.self, forKey: .playedGuitar) ?? false,
            playedGuitarSolo: try c.decodeIfPresent(Bool.self, forKey: .playedGuitarSolo) ?? false
        )
    }
}
