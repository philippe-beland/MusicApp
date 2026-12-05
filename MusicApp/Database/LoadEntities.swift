import Foundation
import Supabase

// MARK: - Fetch Functions

func fetchArtists() async throws -> [Artist] {
    let artists: [Artist] = try await supabase
        .schema("music")
        .from("artist")
        .select()
        .execute()
        .value
    return artists
}

func fetchWorksWithPieces() async throws -> [Work] {
    // Artists come from work_artist (with the artist embedded), not a column on work.
    async let works: [Work] = supabase.schema("music").from("work").select().execute().value
    async let pieces: [Piece] = supabase.schema("music").from("piece").select().execute().value
    async let files: [File] = supabase
        .schema("music").from("file")
        .select("*, instrument(*, instrument_family(*))")
        .execute().value
    async let sections: [Section] = supabase.schema("music").from("section").select().execute().value
    async let workArtists: [WorkArtist] = supabase
        .schema("music").from("work_artist")
        .select("*, artist(*)")
        .execute().value
    async let credits: [Credit] = supabase
        .schema("music").from("credit")
        .select("*, artist(*), instrument(*, instrument_family(*))")
        .execute().value
    // The genre tree resolves each piece's (possibly sub-)genre to its root category.
    async let genres: [GenreRow] = supabase.schema("music").from("genre").select().execute().value

    return assembleWorks(
        works: try await works,
        pieces: try await pieces,
        files: try await files,
        sections: try await sections,
        workArtists: try await workArtists,
        credits: try await credits,
        genres: try await genres
    )
}

// MARK: - Update DTOs

struct ArtistUpdate: Codable, Sendable {
    var name: String?
    var type: String?
    var country: String?
    var members: [String]?
    var notes: String?
}

struct WorkUpdate: Codable, Sendable {
    var title: String?
    var work_type: String?
    var country: String?
    var release_date: String?
    var opus: String?
    var premiere_location: String?
    var film_title: String?
    var director: String?
    var awards: [String]?
    var label: String?
    var producer: String?
    var recording_studio: String?
    var notes: String?
}

struct PieceUpdate: Codable, Sendable {
    var title: String?
    var piece_number: Int?
    var language: String?
    var composer: String?
    var librettist: String?
    var copyright: String?
    var isrc: String?
    var key_signature: String?
    var modal_flavor: String?
    var time_signature: String?
    var tempo_bpm: Double?
    var duration_ms: Int?
    var difficulty_level: String?
    var feel: String?
    var genre_id: UUID?
    var form: String?
    var scene_description: String?
    var time_code: String?
    var listened: Bool?
    var score_read: Bool?
    var transcribed: Bool?
    var analyzed: Bool?
    var played: Bool?
}

struct SectionInsert: Codable, Sendable {
    var piece_id: UUID
    var parent_section_id: UUID?
    var label: String?
    var section_type: String
    var start_time_ms: Int?
    var end_time_ms: Int?
    var order_index: Int?
    var notes: String?
}

struct ArtistInsert: Codable, Sendable {
    var name: String
    var type: String?
    var country: String?
}

struct WorkInsert: Codable, Sendable {
    var title: String
    var work_type: String?
}

struct WorkArtistInsert: Codable, Sendable {
    var work_id: UUID
    var artist_id: UUID
    var role: String
    var order_index: Int?
}

struct PieceInsert: Codable, Sendable {
    var work_id: UUID
    var title: String
    var piece_number: Int?
}

// MARK: - Update Functions

func updateArtist(id: UUID, update: ArtistUpdate) async throws {
    try await supabase
        .schema("music")
        .from("artist")
        .update(update)
        .eq("id", value: id)
        .execute()
}

func updateWork(id: UUID, update: WorkUpdate) async throws {
    try await supabase
        .schema("music")
        .from("work")
        .update(update)
        .eq("id", value: id)
        .execute()
}

func updatePiece(id: UUID, update: PieceUpdate) async throws {
    try await supabase
        .schema("music")
        .from("piece")
        .update(update)
        .eq("id", value: id)
        .execute()
}
func insertSection(_ section: SectionInsert) async throws {
    try await supabase
        .schema("music")
        .from("section")
        .insert(section)
        .execute()
}

func deleteSection(id: UUID) async throws {
    try await supabase
        .schema("music")
        .from("section")
        .delete()
        .eq("id", value: id)
        .execute()
}

func insertArtist(_ artist: ArtistInsert) async throws {
    try await supabase
        .schema("music")
        .from("artist")
        .insert(artist)
        .execute()
}

private struct IdRow: Codable, Sendable { let id: UUID }

/// Inserts a work and returns its new id (needed to link the artist via work_artist).
func insertWork(_ work: WorkInsert) async throws -> UUID {
    let row: IdRow = try await supabase
        .schema("music")
        .from("work")
        .insert(work)
        .select("id")
        .single()
        .execute()
        .value
    return row.id
}

func insertWorkArtist(_ workArtist: WorkArtistInsert) async throws {
    try await supabase
        .schema("music")
        .from("work_artist")
        .insert(workArtist)
        .execute()
}

func insertPiece(_ piece: PieceInsert) async throws {
    try await supabase
        .schema("music")
        .from("piece")
        .insert(piece)
        .execute()
}


func fetchAnalysisLayers(pieceId: UUID) async throws -> [AnalysisLayer] {
    try await supabase
        .schema("music")
        .from("analysis_layer")
        .select()
        .eq("piece_id", value: pieceId)
        .execute()
        .value
}
