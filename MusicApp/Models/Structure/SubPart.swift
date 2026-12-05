import Foundation

/// Signal processing / tone, primarily for guitars (mirrors Python `Processing`).
enum Processing: String, Codable, CaseIterable {
    case clean
    case distorted
    case overdrive
    case acoustic
    case muted
    case palmMute = "palm_mute"
    case harmonics
    case other

    var displayName: String {
        switch self {
        case .palmMute: "Palm Mute"
        default: rawValue.capitalized
        }
    }
}

/// Concrete track within a specific Piece — the grid row in the analysis (mirrors Python `SubPart`).
/// Groups under a `Part` (Work-level instrument group) via `partId`.
struct SubPart: Identifiable, Hashable, Codable {
    var id: UUID
    var partId: UUID?
    var pieceId: UUID

    var name: String?
    var tuningId: UUID?
    var processing: Processing?
    var orderIndex: Int = 0
    var notes: String?

    var musicXMLPartId: String?
    var staffCount: Int = 1
    var instrumentVariantId: UUID?

    // Transient joins — populated by `fetchSubParts`, never written back.
    var part: Part?
    var instrumentVariant: InstrumentVariant?
    var tuning: Tuning?

    enum CodingKeys: String, CodingKey {
        case id
        case partId = "part_id"
        case pieceId = "piece_id"
        case name
        case tuningId = "tuning_id"
        case processing
        case orderIndex = "order_index"
        case notes
        case musicXMLPartId = "musicxml_part_id"
        case staffCount = "staff_count"
        case instrumentVariantId = "instrument_variant_id"
        case part
        case instrumentVariant = "instrument_variant"
        case tuning
    }

    init(
        id: UUID = UUID(),
        partId: UUID? = nil,
        pieceId: UUID,
        name: String? = nil,
        tuningId: UUID? = nil,
        processing: Processing? = nil,
        orderIndex: Int = 0,
        notes: String? = nil,
        musicXMLPartId: String? = nil,
        staffCount: Int = 1,
        instrumentVariantId: UUID? = nil
    ) {
        self.id = id
        self.partId = partId
        self.pieceId = pieceId
        self.name = name
        self.tuningId = tuningId
        self.processing = processing
        self.orderIndex = orderIndex
        self.notes = notes
        self.musicXMLPartId = musicXMLPartId
        self.staffCount = staffCount
        self.instrumentVariantId = instrumentVariantId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        partId = try c.decodeIfPresent(UUID.self, forKey: .partId)
        pieceId = try c.decode(UUID.self, forKey: .pieceId)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        tuningId = try c.decodeIfPresent(UUID.self, forKey: .tuningId)
        processing = try c.decodeIfPresent(String.self, forKey: .processing).flatMap(Processing.init(rawValue:))
        orderIndex = try c.decodeIfPresent(Int.self, forKey: .orderIndex) ?? 0
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        musicXMLPartId = try c.decodeIfPresent(String.self, forKey: .musicXMLPartId)
        staffCount = try c.decodeIfPresent(Int.self, forKey: .staffCount) ?? 1
        instrumentVariantId = try c.decodeIfPresent(UUID.self, forKey: .instrumentVariantId)
        part = try c.decodeIfPresent(Part.self, forKey: .part)
        instrumentVariant = try c.decodeIfPresent(InstrumentVariant.self, forKey: .instrumentVariant)
        tuning = try c.decodeIfPresent(Tuning.self, forKey: .tuning)
    }

    /// Mirrors Python `SubPart.to_db()`: joined objects are excluded.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(partId, forKey: .partId)
        try c.encode(pieceId, forKey: .pieceId)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(tuningId, forKey: .tuningId)
        try c.encodeIfPresent(processing, forKey: .processing)
        try c.encode(orderIndex, forKey: .orderIndex)
        try c.encodeIfPresent(notes, forKey: .notes)
        try c.encodeIfPresent(musicXMLPartId, forKey: .musicXMLPartId)
        try c.encode(staffCount, forKey: .staffCount)
        try c.encodeIfPresent(instrumentVariantId, forKey: .instrumentVariantId)
    }

    /// Column header label: explicit name, else the parent part's name/instrument, else a fallback.
    var displayName: String {
        if let name, !name.isEmpty { return name }
        if let part { return part.displayName }
        return "Part"
    }
}
