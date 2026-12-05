import Foundation

/// Role an artist plays on a work (many-to-many via the `work_artist` table).
enum WorkArtistRole: String, Codable, CaseIterable {
    case composer
    case lyricist
    case arranger
    case performer
    case conductor
    case featured
    case other

    var displayName: String { rawValue.capitalized }
}

struct WorkArtist: Identifiable, Hashable, Codable {
    let id: UUID
    var artist: Artist
    var role: WorkArtistRole
    var orderIndex: Int
}
