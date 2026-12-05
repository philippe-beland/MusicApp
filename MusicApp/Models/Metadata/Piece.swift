import Foundation

struct Piece: Identifiable, Hashable, Codable {
    let id: UUID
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
    /// Resolved root genre (from `genre_id`'s hierarchy), for the existing genre UI.
    var genre: Genre?
    /// The specific genre id and name (may be a subgenre like "Thrash Metal").
    var genreId: UUID?
    var genreName: String?
    var form: String?
    
    var sceneDescription: String?
    var timecode: String?

    // Status flags
    var listened: Bool = false
    var scoreRead: Bool = false
    var transcribed: Bool = false
    var analyzed: Bool = false
    var played: Bool = false

    //var parts: [Part]?
    var sections: [Section]?
    var files: [File]?
    var credits: [Credit]?

}
