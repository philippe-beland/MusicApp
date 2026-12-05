import Foundation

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
    let id: UUID

    // Core relationships
    var sectionId: UUID
    var partId: UUID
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

    /// Parameters of the transformation, stored as raw JSON (flexible per type).
    /// e.g. `{"interval": 2, "unit": "semitones", "direction": "up"}`.
    var transformationDetail: String?

    /// Is this the canonical (reference) occurrence of the pattern?
    var isCanonical: Bool = false

    var narrativeFunction: NarrativeFunction?

    /// 0.0–1.0 confidence (relevant for automatic annotations).
    var confidence: Float = 1.0

    var notes: String?
}
