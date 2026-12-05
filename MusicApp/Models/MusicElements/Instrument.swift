import Foundation

/// Musical instrument, sourced from the `instrument` table (mirrors Python `Instrument`).
/// The DB is the source of truth for instruments and families.
struct Instrument: Identifiable, Hashable, Codable {
    var id: UUID?
    var name: String
    /// Joined from `instrument_family.name` when fetched with `instrument_family(*)`.
    var family: String?
    var instrumentFamilyId: UUID?
    /// 'Bb', 'F', 'Eb' — nil means concert pitch.
    var transposition: String?
    var aliases: [String] = []

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case family
        case instrumentFamilyId = "instrument_family_id"
        case transposition
        case aliases
        case instrumentFamily = "instrument_family"   // decode-only: PostgREST embed
    }

    private struct FamilyEmbed: Decodable { let name: String }

    init(
        id: UUID? = nil,
        name: String,
        family: String? = nil,
        instrumentFamilyId: UUID? = nil,
        transposition: String? = nil,
        aliases: [String] = []
    ) {
        self.id = id
        self.name = name
        self.family = family
        self.instrumentFamilyId = instrumentFamilyId
        self.transposition = transposition
        self.aliases = aliases
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        instrumentFamilyId = try c.decodeIfPresent(UUID.self, forKey: .instrumentFamilyId)
        transposition = try c.decodeIfPresent(String.self, forKey: .transposition)
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
        family = try c.decodeIfPresent(FamilyEmbed.self, forKey: .instrumentFamily)?.name
    }

    /// Mirrors Python `Instrument.to_db()`: the joined family name is never written back.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(instrumentFamilyId, forKey: .instrumentFamilyId)
        try c.encodeIfPresent(transposition, forKey: .transposition)
        try c.encode(aliases, forKey: .aliases)
    }

    /// Case-insensitive match against the name or any alias.
    func matches(_ query: String) -> Bool {
        let q = query.trimmed.lowercased()
        guard !q.isEmpty else { return false }
        return name.lowercased() == q || aliases.contains { $0.lowercased() == q }
    }
}
