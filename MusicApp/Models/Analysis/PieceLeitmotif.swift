import Foundation

/// One occurrence of a leitmotif in a piece (`piece_leitmotif` table).
/// The leitmotif itself is a `MusicalPattern` of type `.leitmotiv`; this row carries what is
/// specific to the statement: where it is, its key, how it varies, who plays it.
struct PieceLeitmotif: Identifiable, Hashable, Codable {
    let id: UUID
    var pieceId: UUID
    var patternId: UUID

    // Position: audio time first (film cues are usually audio-only), measures optional.
    var startTimeMs: Int?
    var endTimeMs: Int?
    var startMeasure: Int?
    var endMeasure: Int?

    var keySignature: String?
    var modalFlavor: String?

    /// How this statement relates to the canonical form; nil = it is the canonical form.
    var transformationType: TransformationType?
    /// Free-text description of the variation ("slow, solo horn, minor").
    var variationLabel: String?

    var instrumentation: String?
    var role: PartRole?
    var narrativeFunction: NarrativeFunction?

    /// What is happening on screen or in the drama ("Vader enters").
    var dramaticContext: String?
    var isFirstStatement: Bool = false
    var confidence: Float = 1.0
    var notes: String?
    var orderIndex: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case pieceId = "piece_id"
        case patternId = "pattern_id"
        case startTimeMs = "start_time_ms"
        case endTimeMs = "end_time_ms"
        case startMeasure = "start_measure"
        case endMeasure = "end_measure"
        case keySignature = "key_signature"
        case modalFlavor = "modal_flavor"
        case transformationType = "transformation_type"
        case variationLabel = "variation_label"
        case instrumentation, role
        case narrativeFunction = "narrative_function"
        case dramaticContext = "dramatic_context"
        case isFirstStatement = "is_first_statement"
        case confidence, notes
        case orderIndex = "order_index"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        pieceId = try c.decode(UUID.self, forKey: .pieceId)
        patternId = try c.decode(UUID.self, forKey: .patternId)
        startTimeMs = try c.decodeIfPresent(Int.self, forKey: .startTimeMs)
        endTimeMs = try c.decodeIfPresent(Int.self, forKey: .endTimeMs)
        startMeasure = try c.decodeIfPresent(Int.self, forKey: .startMeasure)
        endMeasure = try c.decodeIfPresent(Int.self, forKey: .endMeasure)
        keySignature = try c.decodeIfPresent(String.self, forKey: .keySignature)
        modalFlavor = try c.decodeIfPresent(String.self, forKey: .modalFlavor)
        // Catalog codes unknown to the app decode to nil rather than failing the whole library load.
        transformationType = try c.decodeIfPresent(String.self, forKey: .transformationType)
            .flatMap(TransformationType.init(rawValue:))
        variationLabel = try c.decodeIfPresent(String.self, forKey: .variationLabel)
        instrumentation = try c.decodeIfPresent(String.self, forKey: .instrumentation)
        role = try c.decodeIfPresent(String.self, forKey: .role).flatMap(PartRole.init(rawValue:))
        narrativeFunction = try c.decodeIfPresent(String.self, forKey: .narrativeFunction)
            .flatMap(NarrativeFunction.init(rawValue:))
        dramaticContext = try c.decodeIfPresent(String.self, forKey: .dramaticContext)
        isFirstStatement = try c.decodeIfPresent(Bool.self, forKey: .isFirstStatement) ?? false
        confidence = try c.decodeIfPresent(Float.self, forKey: .confidence) ?? 1.0
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        orderIndex = try c.decodeIfPresent(Int.self, forKey: .orderIndex)
    }

    /// Memberwise init for new occurrences created in the UI.
    init(id: UUID = UUID(), pieceId: UUID, patternId: UUID) {
        self.id = id
        self.pieceId = pieceId
        self.patternId = patternId
    }

    /// Writes every column, with NULL for nil, so one payload serves both insert and update and
    /// a blanked field actually clears the column (the synthesized encoder would omit it).
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(pieceId, forKey: .pieceId)
        try c.encode(patternId, forKey: .patternId)
        try c.encode(startTimeMs, forKey: .startTimeMs)
        try c.encode(endTimeMs, forKey: .endTimeMs)
        try c.encode(startMeasure, forKey: .startMeasure)
        try c.encode(endMeasure, forKey: .endMeasure)
        try c.encode(keySignature, forKey: .keySignature)
        try c.encode(modalFlavor, forKey: .modalFlavor)
        try c.encode(transformationType?.rawValue, forKey: .transformationType)
        try c.encode(variationLabel, forKey: .variationLabel)
        try c.encode(instrumentation, forKey: .instrumentation)
        try c.encode(role?.rawValue, forKey: .role)
        try c.encode(narrativeFunction?.rawValue, forKey: .narrativeFunction)
        try c.encode(dramaticContext, forKey: .dramaticContext)
        try c.encode(isFirstStatement, forKey: .isFirstStatement)
        try c.encode(confidence, forKey: .confidence)
        try c.encode(notes, forKey: .notes)
        try c.encode(orderIndex, forKey: .orderIndex)
    }

    /// Order inside a piece: by audio time when known, then by the manual order, then insertion.
    static func isInPieceOrder(_ a: PieceLeitmotif, _ b: PieceLeitmotif) -> Bool {
        let ta = a.startTimeMs ?? Int.max, tb = b.startTimeMs ?? Int.max
        if ta != tb { return ta < tb }
        return (a.orderIndex ?? Int.max) < (b.orderIndex ?? Int.max)
    }
}
