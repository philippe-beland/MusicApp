import Foundation

/// Physical/technical implementation of an instrument (mirrors Python `InstrumentVariant`).
/// e.g. Guitar → Acoustic, Electric, 7-string; Piano → Grand, Upright.
struct InstrumentVariant: Identifiable, Hashable, Codable {
    var id: UUID?
    var instrumentId: UUID
    var name: String
    var aliases: [String] = []

    enum CodingKeys: String, CodingKey {
        case id
        case instrumentId = "instrument_id"
        case name
        case aliases
    }

    init(id: UUID? = nil, instrumentId: UUID, name: String, aliases: [String] = []) {
        self.id = id
        self.instrumentId = instrumentId
        self.name = name
        self.aliases = aliases
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id)
        instrumentId = try c.decode(UUID.self, forKey: .instrumentId)
        name = try c.decode(String.self, forKey: .name)
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
    }
}
