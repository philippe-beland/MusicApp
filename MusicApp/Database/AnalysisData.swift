import Foundation
import Supabase

// MARK: - Row DTOs (match SQL schema exactly)

struct ChordAnnotationRow: Codable, Sendable {
    let id: UUID
    let section_id: UUID
    let analysis_layer_id: UUID?
    let measure_number: Int
    let beat: Float
    let duration_beats: Float?
    let root_pitch: String?
    let chord_quality: String?
    let extensions: [String]?
    let inversion: Int?
    let bass_note: String?
    let roman_numeral: String?
    let key_context: String?
    let harmonic_function: String?
    let modal_context: String?
    let confidence: Float?
    let notes: String?
}

struct MusicalPatternRow: Codable, Sendable {
    let id: UUID
    let name: String
    let pattern_type: String?
    let description: String?
    let first_appearance_notes: String?
    let universe_id: UUID?
    let associated_with: String?
    let canonical_key: String?
}

// MARK: - Row → Model Mapping

extension ChordAnnotationRow {
    func toChordAnnotation() -> ChordAnnotation {
        ChordAnnotation(
            id: id,
            sectionId: section_id,
            analysisLayerId: analysis_layer_id,
            measureNumber: measure_number,
            beat: beat,
            durationBeats: duration_beats,
            rootPitch: root_pitch,
            chordQuality: chord_quality,
            extensions: extensions,
            inversion: inversion ?? 0,
            bassNote: bass_note,
            romanNumeral: roman_numeral,
            keyContext: key_context,
            harmonicFunction: harmonic_function.flatMap { HarmonicFunction(rawValue: $0) },
            modalContext: modal_context,
            confidence: confidence ?? 1.0,
            notes: notes
        )
    }
}

extension MusicalPatternRow {
    func toMusicalPattern() -> MusicalPattern {
        MusicalPattern(
            id: id,
            name: name,
            patternType: pattern_type.flatMap { PatternType(rawValue: $0) },
            description: description,
            firstAppearanceNotes: first_appearance_notes,
            createdAt: nil,
            universeId: universe_id,
            associatedWith: associated_with,
            canonicalKey: canonical_key
        )
    }
}

// MARK: - Fetch Functions

/// Piece-level tracks (the grid columns), with their Work-level `Part`, instrument,
/// variant and tuning joined in.
func fetchSubParts(pieceId: UUID) async throws -> [SubPart] {
    let rows: [SubPart] = try await supabase
        .schema("music")
        .from("sub_part")
        .select("*, part(*, instrument(*, instrument_family(*))), instrument_variant(*), tuning(*)")
        .eq("piece_id", value: pieceId)
        .order("order_index")
        .execute()
        .value
    return rows
}

func fetchInstruments() async throws -> [Instrument] {
    let rows: [Instrument] = try await supabase
        .schema("music")
        .from("instrument")
        .select("*, instrument_family(*)")
        .order("name")
        .execute()
        .value
    return rows
}

func fetchPartSections(sectionIds: [UUID]) async throws -> [PartSection] {
    guard !sectionIds.isEmpty else { return [] }
    let rows: [PartSection] = try await supabase
        .schema("music")
        .from("part_section")
        .select()
        .in("section_id", values: sectionIds.map { $0.uuidString })
        .execute()
        .value
    return rows
}

func fetchChordAnnotations(sectionIds: [UUID]) async throws -> [ChordAnnotation] {
    guard !sectionIds.isEmpty else { return [] }
    let rows: [ChordAnnotationRow] = try await supabase
        .schema("music")
        .from("chord_annotation")
        .select()
        .in("section_id", values: sectionIds.map { $0.uuidString })
        .execute()
        .value
    return rows.map { $0.toChordAnnotation() }
}

func fetchMusicalPatterns() async throws -> [MusicalPattern] {
    let rows: [MusicalPatternRow] = try await supabase
        .schema("music")
        .from("musical_pattern")
        .select()
        .execute()
        .value
    return rows
        .map { $0.toMusicalPattern() }
        .sorted { $0.name < $1.name }
}

// MARK: - Insert / Update DTOs

struct PartInsert: Codable, Sendable {
    var work_id: UUID
    var name: String?
    var instrument_id: UUID?
}

struct SubPartInsert: Codable, Sendable {
    var part_id: UUID
    var piece_id: UUID
    var name: String?
    var order_index: Int
}

struct PartSectionInsert: Codable, Sendable {
    var section_id: UUID
    var sub_part_id: UUID
    var role: String?
    var start_measure: Int?
    var end_measure: Int?
    var pattern_id: UUID?
    var transformation_type: String?
    var transformation_detail: AnyJSON?
    var is_canonical: Bool
    var narrative_function: String?
    var notes: String?
}

/// Full edit state of a part section. A `nil` field is written as NULL (so clearing a pattern
/// link or a note actually clears it), unlike the synthesized encoder which would omit it.
struct PartSectionUpdate: Codable, Sendable {
    var role: String?
    var start_measure: Int?
    var end_measure: Int?
    var pattern_id: UUID?
    var transformation_type: String?
    var transformation_detail: AnyJSON?
    var is_canonical: Bool?
    var narrative_function: String?
    var notes: String?

    enum CodingKeys: String, CodingKey {
        case role, start_measure, end_measure, pattern_id, transformation_type
        case transformation_detail, is_canonical, narrative_function, notes
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(role, forKey: .role)
        try c.encode(start_measure, forKey: .start_measure)
        try c.encode(end_measure, forKey: .end_measure)
        try c.encode(pattern_id, forKey: .pattern_id)
        try c.encode(transformation_type, forKey: .transformation_type)
        try c.encode(transformation_detail, forKey: .transformation_detail)
        try c.encodeIfPresent(is_canonical, forKey: .is_canonical)
        try c.encode(narrative_function, forKey: .narrative_function)
        try c.encode(notes, forKey: .notes)
    }
}

struct ChordAnnotationInsert: Codable, Sendable {
    var section_id: UUID
    var measure_number: Int
    var beat: Float
    var root_pitch: String?
    var chord_quality: String?
    var roman_numeral: String?
    var notes: String?
}

struct MusicalPatternInsert: Codable, Sendable {
    var name: String
    var pattern_type: String?
    var description: String?
    var universe_id: UUID? = nil
    var associated_with: String? = nil
    var canonical_key: String? = nil
}

// MARK: - Mutation Functions

/// Finds the Work-level `Part` named `name` (case-insensitive) or creates it, then returns it.
func findOrCreatePart(workId: UUID, name: String, instrumentId: UUID?) async throws -> Part {
    let existing: [Part] = try await supabase
        .schema("music")
        .from("part")
        .select()
        .eq("work_id", value: workId)
        .ilike("name", pattern: name)
        .limit(1)
        .execute()
        .value
    if let part = existing.first { return part }

    return try await supabase
        .schema("music")
        .from("part")
        .insert(PartInsert(work_id: workId, name: name, instrument_id: instrumentId))
        .select()
        .single()
        .execute()
        .value
}

func insertSubPart(_ subPart: SubPartInsert) async throws {
    try await supabase
        .schema("music")
        .from("sub_part")
        .insert(subPart)
        .execute()
}

/// Deleting a sub-part cascades to its `part_section` rows; the Work-level `Part` is kept.
func deleteSubPart(id: UUID) async throws {
    try await supabase
        .schema("music")
        .from("sub_part")
        .delete()
        .eq("id", value: id)
        .execute()
}

func fetchWorkId(pieceId: UUID) async throws -> UUID? {
    struct Row: Decodable { let work_id: UUID? }
    let row: Row = try await supabase
        .schema("music")
        .from("piece")
        .select("work_id")
        .eq("id", value: pieceId)
        .single()
        .execute()
        .value
    return row.work_id
}

func insertPartSection(_ partSection: PartSectionInsert) async throws {
    try await supabase
        .schema("music")
        .from("part_section")
        .insert(partSection)
        .execute()
}

func updatePartSection(id: UUID, update: PartSectionUpdate) async throws {
    try await supabase
        .schema("music")
        .from("part_section")
        .update(update)
        .eq("id", value: id)
        .execute()
}

func deletePartSection(id: UUID) async throws {
    try await supabase
        .schema("music")
        .from("part_section")
        .delete()
        .eq("id", value: id)
        .execute()
}

func insertChordAnnotation(_ chord: ChordAnnotationInsert) async throws {
    try await supabase
        .schema("music")
        .from("chord_annotation")
        .insert(chord)
        .execute()
}

func deleteChordAnnotation(id: UUID) async throws {
    try await supabase
        .schema("music")
        .from("chord_annotation")
        .delete()
        .eq("id", value: id)
        .execute()
}

/// Inserts a musical pattern and returns the created model (needs its id to link a PartSection).
func insertMusicalPattern(_ pattern: MusicalPatternInsert) async throws -> MusicalPattern {
    let row: MusicalPatternRow = try await supabase
        .schema("music")
        .from("musical_pattern")
        .insert(pattern)
        .select()
        .single()
        .execute()
        .value
    return row.toMusicalPattern()
}

// MARK: - Chord Symbol Parsing

/// Turns a free-typed chord symbol into a `ChordAnnotationInsert`.
/// Symbols starting with a note letter (A–G, optional accidental) are stored as root + quality
/// (e.g. "Am" → root "A", quality "m"); anything else is stored as a roman-numeral / functional label
/// (e.g. "bVII", "V7/iv").
func makeChordInsert(sectionId: UUID, measure: Int, symbol: String) -> ChordAnnotationInsert {
    let trimmed = symbol.trimmingCharacters(in: .whitespaces)

    if let first = trimmed.first, ("A"..."G").contains(first) {
        var root = String(first)
        var rest = trimmed.dropFirst()
        if let accidental = rest.first, "#b♯♭".contains(accidental) {
            root.append(accidental)
            rest = rest.dropFirst()
        }
        let quality = String(rest)
        return ChordAnnotationInsert(
            section_id: sectionId,
            measure_number: measure,
            beat: 1.0,
            root_pitch: root,
            chord_quality: quality.isEmpty ? nil : quality,
            roman_numeral: nil,
            notes: nil
        )
    }

    return ChordAnnotationInsert(
        section_id: sectionId,
        measure_number: measure,
        beat: 1.0,
        root_pitch: nil,
        chord_quality: nil,
        roman_numeral: trimmed,
        notes: nil
    )
}
