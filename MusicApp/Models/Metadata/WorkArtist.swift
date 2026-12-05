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
    var workId: UUID
    var artistId: UUID
    /// Joined from `artist(*)`.
    var artist: Artist
    var role: WorkArtistRole
    var orderIndex: Int

    enum CodingKeys: String, CodingKey {
        case id
        case workId = "work_id"
        case artistId = "artist_id"
        case artist
        case role
        case orderIndex = "order_index"
    }
}

extension WorkArtist {
    /// Decodes a `work_artist` row fetched with `select("*, artist(*)")`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            workId: try c.decode(UUID.self, forKey: .workId),
            artistId: try c.decode(UUID.self, forKey: .artistId),
            artist: try c.decode(Artist.self, forKey: .artist),
            role: try c.decodeIfPresent(String.self, forKey: .role)
                .flatMap(WorkArtistRole.init(rawValue:)) ?? .other,
            orderIndex: try c.decodeIfPresent(Int.self, forKey: .orderIndex) ?? 0
        )
    }
}
