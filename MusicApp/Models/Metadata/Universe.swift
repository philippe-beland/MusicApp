import Foundation

/// A film, game or opera universe that owns leitmotifs (`universe` table).
/// Works join it through `work.universe_id`; its leitmotifs are `musical_pattern` rows
/// of type `leitmotiv` carrying the same `universe_id`.
struct Universe: Identifiable, Hashable, Codable {
    let id: UUID
    var name: String
    var description: String?
    var artworkURL: URL?
    var notes: String?

    enum CodingKeys: String, CodingKey {
        case id, name, description
        case artworkURL = "artwork_url"
        case notes
    }

    init(id: UUID, name: String, description: String? = nil, artworkURL: URL? = nil, notes: String? = nil) {
        self.id = id
        self.name = name
        self.description = description
        self.artworkURL = artworkURL
        self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            name: try c.decode(String.self, forKey: .name),
            description: try c.decodeIfPresent(String.self, forKey: .description),
            artworkURL: try c.decodeIfPresent(String.self, forKey: .artworkURL).flatMap { URL(string: $0) },
            notes: try c.decodeIfPresent(String.self, forKey: .notes)
        )
    }
}
