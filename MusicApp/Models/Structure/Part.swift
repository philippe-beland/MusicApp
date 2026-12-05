import Foundation

/// Instrument group at Work level — the global instrumentation of a Work (mirrors Python `Part`).
/// Shared across all Pieces in the Work. Piece-specific data (tuning, processing, order,
/// staff count) lives on `SubPart`.
struct Part: Identifiable, Hashable, Codable {
    var id: UUID
    var workId: UUID
    var name: String?
    var instrumentId: UUID?

    /// Transient — populated when fetched with `instrument(*)`; never written back.
    var instrument: Instrument?

    enum CodingKeys: String, CodingKey {
        case id
        case workId = "work_id"
        case name
        case instrumentId = "instrument_id"
        case instrument
    }

    init(id: UUID = UUID(), workId: UUID, name: String? = nil, instrumentId: UUID? = nil, instrument: Instrument? = nil) {
        self.id = id
        self.workId = workId
        self.name = name
        self.instrumentId = instrumentId
        self.instrument = instrument
    }

    /// Mirrors Python `Part.to_db()`: the joined instrument is excluded.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(workId, forKey: .workId)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(instrumentId, forKey: .instrumentId)
    }

    var displayName: String {
        if let name, !name.isEmpty { return name }
        if let instrument { return instrument.name }
        return "Part"
    }
}
