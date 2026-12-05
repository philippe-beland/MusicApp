import Foundation

enum ArtistType: String, Codable, CaseIterable {
    case person
    case ensemble
    case alias
}

/// Mirrors the Python `Artist` model and the `artist` table.
struct Artist: Identifiable, Hashable, Codable {
    var id: UUID

    // External IDs
    var mbid: String?
    var spotifyId: String?
    var qobuzId: String?

    var name: String
    var type: ArtistType
    var country: String?
    var birthDate: Date?
    var deathDate: Date?
    var members: [String]
    var notes: String?

    enum CodingKeys: String, CodingKey {
        case id, mbid
        case spotifyId = "spotify_id"
        case qobuzId = "qobuz_id"
        case name, type, country
        case birthDate = "birth_date"
        case deathDate = "death_date"
        case members, notes
    }

    init(
        id: UUID,
        mbid: String? = nil,
        spotifyId: String? = nil,
        qobuzId: String? = nil,
        name: String,
        type: ArtistType = .person,
        country: String? = nil,
        birthDate: Date? = nil,
        deathDate: Date? = nil,
        members: [String] = [],
        notes: String? = nil
    ) {
        self.id = id
        self.mbid = mbid
        self.spotifyId = spotifyId
        self.qobuzId = qobuzId
        self.name = name
        self.type = type
        self.country = country
        self.birthDate = birthDate
        self.deathDate = deathDate
        self.members = members
        self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        mbid = try c.decodeIfPresent(String.self, forKey: .mbid)
        spotifyId = try c.decodeIfPresent(String.self, forKey: .spotifyId)
        qobuzId = try c.decodeIfPresent(String.self, forKey: .qobuzId)
        name = try c.decode(String.self, forKey: .name)
        type = try c.decodeIfPresent(String.self, forKey: .type).flatMap(ArtistType.init(rawValue:)) ?? .person
        country = try c.decodeIfPresent(String.self, forKey: .country)
        birthDate = DBDate.parse(try c.decodeIfPresent(String.self, forKey: .birthDate))
        deathDate = DBDate.parse(try c.decodeIfPresent(String.self, forKey: .deathDate))
        members = try c.decodeIfPresent([String].self, forKey: .members) ?? []
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(mbid, forKey: .mbid)
        try c.encodeIfPresent(spotifyId, forKey: .spotifyId)
        try c.encodeIfPresent(qobuzId, forKey: .qobuzId)
        try c.encode(name, forKey: .name)
        try c.encode(type, forKey: .type)
        try c.encodeIfPresent(country, forKey: .country)
        try c.encodeIfPresent(DBDate.string(birthDate), forKey: .birthDate)
        try c.encodeIfPresent(DBDate.string(deathDate), forKey: .deathDate)
        try c.encode(members, forKey: .members)
        try c.encodeIfPresent(notes, forKey: .notes)
    }

    /// Placeholder used when a work has no linked artist.
    static let unknown = Artist(id: UUID(), name: "Unknown Artist")
}
