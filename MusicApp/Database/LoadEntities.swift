import Foundation
import Supabase

// MARK: - Fetch Functions

/// PostgREST caps a response (1000 rows by default), so large tables are read in ordered pages
/// until the exact row count is reached. An empty page also ends the loop, as a safety net.
func fetchAllRows<T: Decodable>(
    _ table: String,
    select columns: String = "*",
    equals filters: [String: String] = [:],
    orderBy: String = "id"
) async throws -> [T] {
    let pageSize = 1000
    var rows: [T] = []
    while true {
        var query = supabase.schema("music").from(table).select(columns, count: .exact)
        for (column, value) in filters { query = query.eq(column, value: value) }
        let response: PostgrestResponse<[T]> = try await query
            .order(orderBy)
            .range(from: rows.count, to: rows.count + pageSize - 1)
            .execute()
        rows += response.value
        if response.value.isEmpty || rows.count >= (response.count ?? 0) { return rows }
    }
}

private struct ListenedRow: Decodable {
    let pieceId: UUID
    let completedAt: Date
    enum CodingKeys: String, CodingKey { case pieceId = "piece_id", completedAt = "completed_at" }
}

/// When each piece was last marked listened (`piece_progress`, maintained by a trigger on `piece`).
func fetchListenedDates() async throws -> [UUID: Date] {
    let rows: [ListenedRow] = try await fetchAllRows(
        "piece_progress", select: "piece_id, completed_at",
        equals: ["status": "listened"], orderBy: "piece_id"
    )
    return Dictionary(rows.map { ($0.pieceId, $0.completedAt) }, uniquingKeysWith: max)
}

func fetchArtists() async throws -> [Artist] {
    try await fetchAllRows("artist")
}

// Single-row fetches, used to patch one entity in memory after an edit instead of reloading the library.

func fetchArtist(id: UUID) async throws -> Artist {
    try await supabase.schema("music").from("artist").select().eq("id", value: id).single().execute().value
}

func fetchWork(id: UUID) async throws -> Work {
    try await supabase.schema("music").from("work").select().eq("id", value: id).single().execute().value
}

func fetchPiece(id: UUID) async throws -> Piece {
    try await supabase.schema("music").from("piece").select().eq("id", value: id).single().execute().value
}

func fetchWorksWithPieces() async throws -> [Work] {
    // Artists come from work_artist (with the artist embedded), not a column on work.
    async let works: [Work] = fetchAllRows("work")
    async let pieces: [Piece] = fetchAllRows("piece")
    async let files: [File] = fetchAllRows("file", select: "*, instrument(*, instrument_family(*))")
    async let sections: [Section] = fetchAllRows("section")
    async let workArtists: [WorkArtist] = fetchAllRows("work_artist", select: "*, artist(*)")
    async let credits: [Credit] = fetchAllRows(
        "credit", select: "*, artist(*), instrument(*, instrument_family(*))"
    )
    // The genre tree resolves each piece's (possibly sub-)genre to its root category.
    async let genres: [GenreRow] = fetchAllRows("genre")
    // Optional: the table comes from migration 019, so a missing one must not fail the load.
    async let leitmotifs: [PieceLeitmotif]? = try? await fetchPieceLeitmotifs()
    async let editions: [WorkEdition] = fetchAllRows("work_edition")
    async let pieceLinks: [PieceLink] = fetchAllRows("piece_link")

    return assembleWorks(
        works: try await works,
        editions: try await editions,
        pieceLinks: try await pieceLinks,
        pieces: try await pieces,
        files: try await files,
        sections: try await sections,
        workArtists: try await workArtists,
        credits: try await credits,
        genres: try await genres,
        leitmotifs: await leitmotifs ?? []
    )
}

// MARK: - Update DTOs

// Patch semantics: a `T??` field is omitted from the request when the outer optional is nil
// (column left untouched) and sent as JSON `null` when it holds a nil value (column cleared).
// Assigning a `T?` variable promotes it to `.some(value)`, so edit forms that pass
// `text.trimmedOrNil` clear a column when the field is blanked. Pass a literal `nil`
// (or leave the field unset) to leave the column alone.

struct ArtistUpdate: Codable, Sendable {
    var name: String?
    var given_name: String??
    var family_name: String??
    var type: String?
    var country: String??
    var members: [String]?
    var notes: String??
}

struct WorkUpdate: Codable, Sendable {
    var title: String?
    var work_type: String?
    var form: String??
    var country: String??
    var release_date: String??
    var opus: String??
    var catalogue_number: String??
    var premiere_location: String??
    var film_title: String??
    var director: String??
    var universe_id: UUID??
    var awards: [String]?
    var label: String??
    var producer: String??
    var recording_studio: String??
    var notes: String??
}

struct EditionUpdate: Codable, Sendable {
    var edition_type: String?
    var subtitle: String??
    var sort_order: Int?
    var release_date: String??
    var record_label: String??
    var catalog_number: String??
    var notes: String??
}

struct PieceUpdate: Codable, Sendable {
    /// Moves the piece to another edition of the same work.
    var edition_id: UUID?
    var title: String?
    var piece_number: Int??
    var language: String??
    var composer: String??
    var librettist: String??
    var copyright: String??
    var isrc: String??
    var key_signature: String??
    var modal_flavor: String??
    var time_signature: String??
    var tempo_bpm: Double??
    var duration_ms: Int??
    var difficulty_level: String??
    var feel: String??
    var genre_id: UUID??
    var form: String??
    var scene_description: String??
    var time_code: String??
    var listened: Bool?
    var score_read: Bool?
    var transcribed: Bool?
    var analyzed: Bool?
    var played_bass: Bool?
    var played_guitar: Bool?
    var played_guitar_solo: Bool?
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
    var given_name: String? = nil
    var family_name: String? = nil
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

struct EditionInsert: Codable, Sendable {
    var work_id: UUID
    var edition_type: String
    var subtitle: String?
    var sort_order: Int
}

struct PieceLinkInsert: Codable, Sendable {
    var piece_id: UUID
    var related_piece_id: UUID
    var note: String?
}

struct PieceInsert: Codable, Sendable {
    var work_id: UUID
    var edition_id: UUID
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
/// Applies the same update to every piece of a work.
func updatePieces(workId: UUID, update: PieceUpdate) async throws {
    try await supabase
        .schema("music")
        .from("piece")
        .update(update)
        .eq("work_id", value: workId)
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

/// Deleting a piece cascades to its files, sections, parts, credits and progress rows.
func deletePieceRow(id: UUID) async throws {
    try await supabase.schema("music").from("piece").delete().eq("id", value: id).execute()
}

/// A work can't be deleted while it has pieces (`piece.work_id` is ON DELETE RESTRICT), so they go first.
func deletePieceRows(workId: UUID) async throws {
    try await supabase.schema("music").from("piece").delete().eq("work_id", value: workId).execute()
}

/// Cascades to the work's `work_artist` links and parts.
func deleteWorkRow(id: UUID) async throws {
    try await supabase.schema("music").from("work").delete().eq("id", value: id).execute()
}

/// Cascades to `work_artist` links; credits keep their free-text name with the artist link cleared.
func deleteArtistRow(id: UUID) async throws {
    try await supabase.schema("music").from("artist").delete().eq("id", value: id).execute()
}

func deleteFileRow(id: UUID) async throws {
    try await supabase
        .schema("music")
        .from("file")
        .delete()
        .eq("id", value: id)
        .execute()
}

func setWorkArtworkURL(id: UUID, url: URL) async throws {
    struct Update: Encodable { let artwork_url: String }
    try await supabase
        .schema("music")
        .from("work")
        .update(Update(artwork_url: url.absoluteString))
        .eq("id", value: id)
        .execute()
}

/// Clears a work's artwork URL. Encodes an explicit JSON null (a plain optional would be omitted).
func clearWorkArtwork(id: UUID) async throws {
    struct Update: Encodable {
        enum CodingKeys: String, CodingKey { case artwork_url }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeNil(forKey: .artwork_url)
        }
    }
    try await supabase
        .schema("music")
        .from("work")
        .update(Update())
        .eq("id", value: id)
        .execute()
}

func setArtistImageURL(id: UUID, url: URL) async throws {
    struct Update: Encodable { let image_url: String }
    try await supabase
        .schema("music")
        .from("artist")
        .update(Update(image_url: url.absoluteString))
        .eq("id", value: id)
        .execute()
}

func clearArtistImage(id: UUID) async throws {
    struct Update: Encodable {
        enum CodingKeys: String, CodingKey { case image_url }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeNil(forKey: .image_url)
        }
    }
    try await supabase
        .schema("music")
        .from("artist")
        .update(Update())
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

// MARK: - Editions

/// Inserts an edition and returns its new id.
func insertEdition(_ edition: EditionInsert) async throws -> UUID {
    let row: IdRow = try await supabase
        .schema("music")
        .from("work_edition")
        .insert(edition)
        .select("id")
        .single()
        .execute()
        .value
    return row.id
}

func updateEdition(id: UUID, update: EditionUpdate) async throws {
    try await supabase.schema("music").from("work_edition").update(update).eq("id", value: id).execute()
}

func fetchEdition(id: UUID) async throws -> WorkEdition {
    try await supabase.schema("music").from("work_edition").select().eq("id", value: id).single().execute().value
}

/// An edition can't be deleted while it has pieces (`piece.edition_id` is ON DELETE RESTRICT), so they go first.
func deletePieceRows(editionId: UUID) async throws {
    try await supabase.schema("music").from("piece").delete().eq("edition_id", value: editionId).execute()
}

func deleteEditionRow(id: UUID) async throws {
    try await supabase.schema("music").from("work_edition").delete().eq("id", value: id).execute()
}

func setEditionArtworkURL(id: UUID, url: URL) async throws {
    struct Update: Encodable { let artwork_url: String }
    try await supabase.schema("music").from("work_edition")
        .update(Update(artwork_url: url.absoluteString)).eq("id", value: id).execute()
}

/// Clears an edition's artwork URL (explicit JSON null), so the work's artwork shows again.
func clearEditionArtwork(id: UUID) async throws {
    struct Update: Encodable {
        enum CodingKeys: String, CodingKey { case artwork_url }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeNil(forKey: .artwork_url)
        }
    }
    try await supabase.schema("music").from("work_edition").update(Update()).eq("id", value: id).execute()
}

func insertPieceLink(_ link: PieceLinkInsert) async throws {
    try await supabase.schema("music").from("piece_link").insert(link).execute()
}

func deletePieceLink(id: UUID) async throws {
    try await supabase.schema("music").from("piece_link").delete().eq("id", value: id).execute()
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
