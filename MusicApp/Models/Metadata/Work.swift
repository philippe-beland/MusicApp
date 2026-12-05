import Foundation

enum WorkType: String, CaseIterable, Codable {
    case album
    case symphony
    case suite
    case soundtrack
    case opera
    case other
}

struct Work: Identifiable, Hashable, Codable {
    let id: UUID

    // External IDs
    var mbid: String?
    var spotifyId: String?
    var qobuzId: String?

    /// Artists linked via `work_artist` (composer, performer, …).
    var artists: [WorkArtist] = []

    // Metadata
    var title: String
    var workType: WorkType
    var country: String?
    var releaseDate: Date?
    var artworkURL: URL?
    
    // Classical Metadata
    var opus: String?
    var premiereDate: Date?
    var premiereLocation: String?
    /// Scholar catalogue: 'BWV 1007', 'K. 550', 'D. 960'.
    var catalogueNumber: String?
    
    // Film Metadata
    var filmTitle: String?
    var director: String?
    var awards: [String]
    
    // Additional Metadata
    var label: String?
    var producer: String?
    var recordingStudio: String?
    
    var notes: String?


    var pieces: [Piece] = []

    /// Primary artist for display: the composer if present, else the first credited artist.
    /// Genre is no longer stored on the work — it's derived from the work's pieces.
    var artist: Artist {
        (artists.first(where: { $0.role == .composer }) ?? artists.first)?.artist ?? .unknown
    }

    /// Derived genre: the (root) genre of the work's first genre-tagged piece.
    var genre: Genre {
        pieces.compactMap(\.genre).first ?? .other
    }
}
