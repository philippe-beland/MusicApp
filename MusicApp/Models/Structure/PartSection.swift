import Foundation
import Supabase

/// Role of an instrument in the texture at a given moment.
enum PartRole: String, Codable, CaseIterable {
    case melody
    case harmony
    case bass
    case rhythm
    case countermelody
    case texture
    case silence
    case other

    var displayName: String { rawValue.capitalized }
}

/// How a passage relates to the canonical form of a pattern.
enum TransformationType: String, Codable, CaseIterable {
    case transposition
    case inversion
    case retrograde
    case augmentation
    case diminution
    case variation
    case fragmentation
    case development
}

/// Narrative function of a passage in context.
enum NarrativeFunction: String, Codable, CaseIterable {
    case establishment
    case intensification
    case climax
    case dissolution
    case transition
    case question
    case answer
}

/// What ONE instrument plays in ONE section (or part of it).
/// A section with N instruments has up to N `PartSection`s, and multiple
/// `PartSection`s per instrument per section are allowed
/// (e.g. silence then melody = 2 `PartSection`s for the same instrument).
struct PartSection: Identifiable, Hashable, Codable {
    var id: UUID

    // Core relationships
    var sectionId: UUID
    var subPartId: UUID?
    var analysisLayerId: UUID?

    /// Optional link to a canonical pattern.
    /// If nil, this passage has no recurring pattern identity.
    var patternId: UUID?

    // Position within the section (can be a subset of the section's measures)
    var startMeasure: Int?
    var endMeasure: Int?
    var startBeat: Float?
    var endBeat: Float?
    var startTimeMs: Int?
    var endTimeMs: Int?

    var role: PartRole?

    /// How this passage relates to the canonical pattern (if `patternId` is set).
    /// nil = this IS the canonical form.
    var transformationType: TransformationType?

    /// Parameters of the transformation (JSONB, flexible per type).
    /// e.g. `{"interval": 2, "unit": "semitones", "direction": "up"}`.
    var transformationDetail: AnyJSON?

    /// Is this the canonical (reference) occurrence of the pattern?
    var isCanonical: Bool = false

    var narrativeFunction: NarrativeFunction?

    /// 0.0–1.0 confidence (relevant for automatic annotations).
    var confidence: Float = 1.0

    var notes: String?
    var metadata: AnyJSON?

    enum CodingKeys: String, CodingKey {
        case id
        case sectionId = "section_id"
        case subPartId = "sub_part_id"
        case analysisLayerId = "analysis_layer_id"
        case patternId = "pattern_id"
        case startMeasure = "start_measure"
        case endMeasure = "end_measure"
        case startBeat = "start_beat"
        case endBeat = "end_beat"
        case startTimeMs = "start_time_ms"
        case endTimeMs = "end_time_ms"
        case role
        case transformationType = "transformation_type"
        case transformationDetail = "transformation_detail"
        case isCanonical = "is_canonical"
        case narrativeFunction = "narrative_function"
        case confidence
        case notes
        case metadata
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        sectionId = try c.decode(UUID.self, forKey: .sectionId)
        subPartId = try c.decodeIfPresent(UUID.self, forKey: .subPartId)
        analysisLayerId = try c.decodeIfPresent(UUID.self, forKey: .analysisLayerId)
        patternId = try c.decodeIfPresent(UUID.self, forKey: .patternId)
        startMeasure = try c.decodeIfPresent(Int.self, forKey: .startMeasure)
        endMeasure = try c.decodeIfPresent(Int.self, forKey: .endMeasure)
        startBeat = try c.decodeIfPresent(Float.self, forKey: .startBeat)
        endBeat = try c.decodeIfPresent(Float.self, forKey: .endBeat)
        startTimeMs = try c.decodeIfPresent(Int.self, forKey: .startTimeMs)
        endTimeMs = try c.decodeIfPresent(Int.self, forKey: .endTimeMs)
        role = try c.decodeIfPresent(String.self, forKey: .role).flatMap(PartRole.init(rawValue:))
        transformationType = try c.decodeIfPresent(String.self, forKey: .transformationType)
            .flatMap(TransformationType.init(rawValue:))
        transformationDetail = try c.decodeIfPresent(AnyJSON.self, forKey: .transformationDetail)
        isCanonical = try c.decodeIfPresent(Bool.self, forKey: .isCanonical) ?? false
        narrativeFunction = try c.decodeIfPresent(String.self, forKey: .narrativeFunction)
            .flatMap(NarrativeFunction.init(rawValue:))
        confidence = try c.decodeIfPresent(Float.self, forKey: .confidence) ?? 1.0
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        metadata = try c.decodeIfPresent(AnyJSON.self, forKey: .metadata)
    }

    /// Text shown/edited in the UI for `transformationDetail`.
    var transformationDetailText: String {
        guard let detail = transformationDetail else { return "" }
        if case .string(let s) = detail { return s }
        guard let data = try? JSONEncoder().encode(detail),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }
}

extension AnyJSON {
    /// Parses user-typed text as JSON when valid (objects, numbers…); otherwise stores it as a JSON string.
    /// Blank text becomes `nil` so the column is NULL.
    static func fromUserText(_ text: String) -> AnyJSON? {
        guard let trimmed = text.trimmedOrNil else { return nil }
        if let data = trimmed.data(using: .utf8),
           let json = try? JSONDecoder().decode(AnyJSON.self, from: data) {
            return json
        }
        return .string(trimmed)
    }
}
