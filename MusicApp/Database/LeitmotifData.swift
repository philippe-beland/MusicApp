import Foundation
import Supabase

// MARK: - Fetch

func fetchUniverses() async throws -> [Universe] {
    try await fetchAllRows("universe", orderBy: "name")
}

/// Every leitmotif (`musical_pattern` of type `leitmotiv`), in a universe or not.
func fetchLeitmotifs() async throws -> [MusicalPattern] {
    let rows: [MusicalPatternRow] = try await fetchAllRows(
        "musical_pattern", equals: ["pattern_type": PatternType.leitmotiv.rawValue], orderBy: "name"
    )
    return rows.map { $0.toMusicalPattern() }
}

func fetchPieceLeitmotifs() async throws -> [PieceLeitmotif] {
    try await fetchAllRows("piece_leitmotif")
}

// MARK: - DTOs

// Same patch semantics as the update DTOs in LoadEntities.swift: a `T??` field is left alone when
// the outer optional is nil and cleared (JSON null) when it holds a nil value.

struct UniverseInsert: Codable, Sendable {
    var name: String
    var description: String? = nil
}

struct UniverseUpdate: Codable, Sendable {
    var name: String?
    var description: String??
    var notes: String??
}

struct LeitmotifUpdate: Codable, Sendable {
    var name: String?
    var universe_id: UUID??
    var associated_with: String??
    var canonical_key: String??
    var description: String??
}

// MARK: - Universe

/// Inserts a universe and returns it (its id is needed to attach works and leitmotifs).
func insertUniverse(_ universe: UniverseInsert) async throws -> Universe {
    try await supabase
        .schema("music")
        .from("universe")
        .insert(universe)
        .select()
        .single()
        .execute()
        .value
}

func updateUniverse(id: UUID, update: UniverseUpdate) async throws {
    try await supabase.schema("music").from("universe").update(update).eq("id", value: id).execute()
}

/// Works and leitmotifs keep existing but lose their universe (`ON DELETE SET NULL`).
func deleteUniverseRow(id: UUID) async throws {
    try await supabase.schema("music").from("universe").delete().eq("id", value: id).execute()
}

// MARK: - Leitmotif definitions

func updateLeitmotif(id: UUID, update: LeitmotifUpdate) async throws {
    try await supabase.schema("music").from("musical_pattern").update(update).eq("id", value: id).execute()
}

/// A leitmotif with tagged occurrences can't be deleted (`ON DELETE RESTRICT`), so those go first.
func deleteLeitmotifRow(id: UUID) async throws {
    try await supabase.schema("music").from("piece_leitmotif").delete().eq("pattern_id", value: id).execute()
    try await supabase.schema("music").from("musical_pattern").delete().eq("id", value: id).execute()
}

// MARK: - Occurrences

func insertPieceLeitmotif(_ occurrence: PieceLeitmotif) async throws {
    try await supabase.schema("music").from("piece_leitmotif").insert(occurrence).execute()
}

func updatePieceLeitmotif(_ occurrence: PieceLeitmotif) async throws {
    try await supabase
        .schema("music")
        .from("piece_leitmotif")
        .update(occurrence)
        .eq("id", value: occurrence.id)
        .execute()
}

func deletePieceLeitmotifRow(id: UUID) async throws {
    try await supabase.schema("music").from("piece_leitmotif").delete().eq("id", value: id).execute()
}
