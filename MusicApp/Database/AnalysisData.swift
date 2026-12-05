import Foundation
import Supabase

// MARK: - Row DTOs (match SQL schema exactly)

struct PartRow: Codable, Sendable {
    let id: UUID
    let piece_id: UUID?
    let name: String?
    let instrument: String?
    let staff_count: Int?
    let musicxml_part_id: String?
    let order_index: Int?
}

struct PartSectionRow: Codable, Sendable {
    let id: UUID
    let section_id: UUID
    let part_id: UUID
    let analysis_layer_id: UUID?
    let pattern_id: UUID?
    let start_measure: Int?
    let end_measure: Int?
    let start_beat: Float?
    let end_beat: Float?
    let start_time_ms: Int?
    let end_time_ms: Int?
    let role: String?
    let transformation_type: String?
    let transformation_detail: String?
    let is_canonical: Bool?
    let narrative_function: String?
    let confidence: Float?
    let notes: String?
}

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
}

// MARK: - Row → Model Mapping

extension PartRow {
    func toPart() -> Part {
        Part(
            id: id,
            pieceId: piece_id,
            name: name,
            instrument: instrument,
            staffCount: staff_count,
            musicXMLPartId: musicxml_part_id,
            orderIndex: order_index
        )
    }
}

extension PartSectionRow {
    func toPartSection() -> PartSection {
        PartSection(
            id: id,
            sectionId: section_id,
            partId: part_id,
            analysisLayerId: analysis_layer_id,
            patternId: pattern_id,
            startMeasure: start_measure,
            endMeasure: end_measure,
            startBeat: start_beat,
            endBeat: end_beat,
            startTimeMs: start_time_ms,
            endTimeMs: end_time_ms,
            role: role.flatMap { PartRole(rawValue: $0) },
            transformationType: transformation_type.flatMap { TransformationType(rawValue: $0) },
            transformationDetail: transformation_detail,
            isCanonical: is_canonical ?? false,
            narrativeFunction: narrative_function.flatMap { NarrativeFunction(rawValue: $0) },
            confidence: confidence ?? 1.0,
            notes: notes
        )
    }
}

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
            createdAt: nil
        )
    }
}

// MARK: - Fetch Functions

func fetchParts(pieceId: UUID) async throws -> [Part] {
    let rows: [PartRow] = try await supabase
        .schema("music")
        .from("part")
        .select()
        .eq("piece_id", value: pieceId)
        .execute()
        .value
    return rows
        .map { $0.toPart() }
        .sorted { ($0.orderIndex ?? 0) < ($1.orderIndex ?? 0) }
}

func fetchPartSections(sectionIds: [UUID]) async throws -> [PartSection] {
    guard !sectionIds.isEmpty else { return [] }
    let rows: [PartSectionRow] = try await supabase
        .schema("music")
        .from("part_section")
        .select()
        .in("section_id", values: sectionIds.map { $0.uuidString })
        .execute()
        .value
    return rows.map { $0.toPartSection() }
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
    var piece_id: UUID
    var instrument: String?
    var name: String?
    var order_index: Int?
}

struct PartSectionInsert: Codable, Sendable {
    var section_id: UUID
    var part_id: UUID
    var role: String?
    var start_measure: Int?
    var end_measure: Int?
    var pattern_id: UUID?
    var transformation_type: String?
    var transformation_detail: String?
    var is_canonical: Bool
    var narrative_function: String?
    var notes: String?
}

struct PartSectionUpdate: Codable, Sendable {
    var role: String?
    var start_measure: Int?
    var end_measure: Int?
    var pattern_id: UUID?
    var transformation_type: String?
    var transformation_detail: String?
    var is_canonical: Bool?
    var narrative_function: String?
    var notes: String?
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
}

// MARK: - Mutation Functions

func insertPart(_ part: PartInsert) async throws {
    try await supabase
        .schema("music")
        .from("part")
        .insert(part)
        .execute()
}

func deletePart(id: UUID) async throws {
    try await supabase
        .schema("music")
        .from("part")
        .delete()
        .eq("id", value: id)
        .execute()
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
