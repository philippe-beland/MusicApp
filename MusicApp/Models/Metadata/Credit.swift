import Foundation

/// Structured per-piece personnel — who played or contributed what (mirrors Python `Credit`).
/// `artistId` is optional: use `name` for people without a DB artist entry.
struct Credit: Identifiable, Hashable, Codable {
    var id: UUID
    var pieceId: UUID
    var artistId: UUID?
    var name: String?
    /// Free text: 'lead guitar', 'producer', 'conductor', 'piano'.
    var role: String
    var instrumentId: UUID?
    var orderIndex: Int = 0

    // Transient joins — populated by `select("*, artist(*), instrument(*)")`, never written back.
    var artist: Artist?
    var instrument: Instrument?

    enum CodingKeys: String, CodingKey {
        case id
        case pieceId = "piece_id"
        case artistId = "artist_id"
        case name, role
        case instrumentId = "instrument_id"
        case orderIndex = "order_index"
        case artist, instrument
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        pieceId = try c.decode(UUID.self, forKey: .pieceId)
        artistId = try c.decodeIfPresent(UUID.self, forKey: .artistId)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        role = try c.decode(String.self, forKey: .role)
        instrumentId = try c.decodeIfPresent(UUID.self, forKey: .instrumentId)
        orderIndex = try c.decodeIfPresent(Int.self, forKey: .orderIndex) ?? 0
        artist = try c.decodeIfPresent(Artist.self, forKey: .artist)
        instrument = try c.decodeIfPresent(Instrument.self, forKey: .instrument)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(pieceId, forKey: .pieceId)
        try c.encodeIfPresent(artistId, forKey: .artistId)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encode(role, forKey: .role)
        try c.encodeIfPresent(instrumentId, forKey: .instrumentId)
        try c.encode(orderIndex, forKey: .orderIndex)
    }

    /// The linked artist's name, else the free-text name.
    var displayName: String { artist?.name ?? name ?? "Unknown" }
}
