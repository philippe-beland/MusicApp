import Foundation
import Supabase

// MARK: - Database Row DTOs (match SQL schema exactly)

struct WorkRow: Codable, Sendable {
    let id: UUID
    let mbid: String?
    let spotify_id: String?
    let qobuz_id: String?
    let title: String
    let work_type: String?
    let country: String?
    let release_date: String?
    let opus: String?
    let catalogue_number: String?
    let premiere_date: String?
    let premiere_location: String?
    let film_title: String?
    let director: String?
    let awards: [String]?
    let label: String?
    let producer: String?
    let recording_studio: String?
    let notes: String?
    let artwork_url: String?
}

struct WorkArtistRow: Codable, Sendable {
    let id: UUID
    let work_id: UUID
    let artist: Artist?
    let role: String
    let order_index: Int?
}

struct GenreRow: Codable, Sendable {
    let id: UUID
    let name: String
    let slug: String?
    let parent_id: UUID?
}

struct PieceRow: Codable, Sendable {
    let id: UUID
    let work_id: UUID?
    let mbid: String?
    let spotify_id: String?
    let qobuz_id: String?
    let isrc: String?
    let contributors: AnyJSON?
    let title: String?
    let piece_number: Int?
    let language: String?
    let composer: String?
    let librettist: String?
    let copyright: String?
    let key_signature: String?
    let modal_flavor: String?
    let time_signature: String?
    let tempo_bpm: Double?
    let duration_ms: Int?
    let difficulty_level: String?
    let feel: String?
    let genre_id: UUID?
    let form: String?
    let scene_description: String?
    let time_code: String?
    let listened: Bool?
    let score_read: Bool?
    let transcribed: Bool?
    let analyzed: Bool?
    let played: Bool?
}

struct FileRow: Codable, Sendable {
    let id: UUID
    let piece_id: UUID?
    let source_type: String
    let instrument_id: UUID?
    let instrument: Instrument?
    let storage_url: String?
    let is_primary: Bool?
}

struct SectionRow: Codable, Sendable {
    let id: UUID
    let piece_id: UUID?
    let parent_section_id: UUID?
    let label: String?
    let section_type: String?
    let start_measure: Int?
    let end_measure: Int?
    let start_time_ms: Int?
    let end_time_ms: Int?
    let key_context: String?
    let time_signature: String?
    let tempo_bpm: Double?
    let order_index: Int?
    let notes: String?
}

// MARK: - Row → Model Mapping

extension WorkArtistRow {
    func toWorkArtist() -> WorkArtist? {
        guard let artist else { return nil }
        return WorkArtist(
            id: id,
            artist: artist,
            role: WorkArtistRole(rawValue: role) ?? .other,
            orderIndex: order_index ?? 0
        )
    }
}

/// Walks a genre id up to its root and returns (root category enum, specific name).
private func resolveGenre(_ id: UUID?, in dict: [UUID: GenreRow]) -> (Genre?, String?) {
    guard let id, var row = dict[id] else { return (nil, nil) }
    let specificName = row.name
    while let parentId = row.parent_id, let parent = dict[parentId] {
        row = parent
    }
    let root = row.slug.flatMap { Genre(slug: $0) } ?? .other
    return (root, specificName)
}

extension FileRow {
    func toFile() -> File {
        File(
            id: id,
            pieceId: piece_id,
            sourceType: SourceType(rawValue: source_type) ?? .audio,
            storageURL: storage_url.flatMap { URL(string: $0) },
            isPrimary: is_primary ?? false,
            instrumentId: instrument_id,
            instrument: instrument
        )
    }
}

extension SectionRow {
    func toSection(children: [Section] = []) -> Section {
        Section(
            id: id,
            pieceId: piece_id,
            parentSectionId: parent_section_id,
            label: label,
            sectionType: SectionType(rawValue: section_type ?? "") ?? .other,
            startMeasure: start_measure,
            endMeasure: end_measure,
            startTimeMs: start_time_ms,
            endTimeMs: end_time_ms,
            keyContext: key_context,
            timeSignature: time_signature,
            tempoBPM: tempo_bpm,
            orderIndex: order_index,
            notes: notes,
            children: children
        )
    }
}

extension PieceRow {
    func toPiece(files: [File] = [], sections: [Section] = [], credits: [Credit] = [], genre: Genre? = nil, genreName: String? = nil) -> Piece {
        Piece(
            id: id,
            work: nil,
            mbid: mbid,
            spotifyId: spotify_id,
            qobuzId: qobuz_id,
            isrc: isrc,
            title: title ?? "Untitled",
            pieceNumber: piece_number,
            language: language,
            composer: composer,
            librettist: librettist,
            copyright: copyright,
            contributors: contributors?.asStringListDictionary,
            keySignature: key_signature,
            modalFlavor: modal_flavor,
            timeSignature: time_signature,
            tempoBPM: tempo_bpm,
            durationMS: duration_ms,
            difficultyLevel: difficulty_level,
            feel: feel,
            genre: genre,
            genreId: genre_id,
            genreName: genreName,
            form: form,
            sceneDescription: scene_description,
            timecode: time_code,
            listened: listened ?? false,
            scoreRead: score_read ?? false,
            transcribed: transcribed ?? false,
            analyzed: analyzed ?? false,
            played: played ?? false,
            sections: sections.isEmpty ? nil : sections,
            files: files.isEmpty ? nil : files,
            credits: credits.isEmpty ? nil : credits
        )
    }
}

extension WorkRow {
    func toWork(pieces: [Piece], artists: [WorkArtist]) -> Work {
        Work(
            id: id,
            mbid: mbid,
            spotifyId: spotify_id,
            qobuzId: qobuz_id,
            artists: artists,
            title: title,
            workType: WorkType(rawValue: work_type ?? "") ?? .other,
            country: country,
            releaseDate: DBDate.parse(release_date),
            artworkURL: artwork_url.flatMap { URL(string: $0) },
            opus: opus,
            premiereDate: DBDate.parse(premiere_date),
            premiereLocation: premiere_location,
            catalogueNumber: catalogue_number,
            filmTitle: film_title,
            director: director,
            awards: awards ?? [],
            label: label,
            producer: producer,
            recordingStudio: recording_studio,
            notes: notes,
            pieces: pieces
        )
    }
}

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
    // Fetch works (artists now come from work_artist, not an embedded FK)
    let workRows: [WorkRow] = try await supabase
        .schema("music")
        .from("work")
        .select()
        .execute()
        .value

    // Fetch all pieces
    let pieceRows: [PieceRow] = try await supabase
        .schema("music")
        .from("piece")
        .select()
        .execute()
        .value

    // Fetch all files
    let fileRows: [FileRow] = try await supabase
        .schema("music")
        .from("file")
        .select("*, instrument(*, instrument_family(*))")
        .execute()
        .value

    // Fetch all sections
    let sectionRows: [SectionRow] = try await supabase
        .schema("music")
        .from("section")
        .select()
        .execute()
        .value

    // Fetch work↔artist links with the embedded artist
    let workArtistRows: [WorkArtistRow] = try await supabase
        .schema("music")
        .from("work_artist")
        .select("*, artist(*)")
        .execute()
        .value

    // Fetch credits with their embedded artist and instrument
    let credits: [Credit] = try await supabase
        .schema("music")
        .from("credit")
        .select("*, artist(*), instrument(*, instrument_family(*))")
        .execute()
        .value

    // Fetch the genre hierarchy for resolving piece genres
    let genreRows: [GenreRow] = try await supabase
        .schema("music")
        .from("genre")
        .select()
        .execute()
        .value

    let genresById = Dictionary(uniqueKeysWithValues: genreRows.map { ($0.id, $0) })

    let creditsByPiece = Dictionary(grouping: credits, by: { $0.pieceId })

    // Group files by piece_id
    let filesByPiece = Dictionary(grouping: fileRows, by: { $0.piece_id })

    // Build section trees grouped by piece_id
    let sectionsByPiece = buildSectionTrees(from: sectionRows)

    // Group pieces by work_id
    let piecesByWork = Dictionary(grouping: pieceRows, by: { $0.work_id })

    // Group work artists by work_id
    var artistsByWork: [UUID: [WorkArtist]] = [:]
    for row in workArtistRows {
        guard let workArtist = row.toWorkArtist() else { continue }
        artistsByWork[row.work_id, default: []].append(workArtist)
    }

    // Assemble works with their pieces, files, sections, and artists
    return workRows.map { row in
        let pieces = (piecesByWork[row.id] ?? [])
            .sorted { ($0.piece_number ?? 0) < ($1.piece_number ?? 0) }
            .map { pieceRow -> Piece in
                let files = (filesByPiece[pieceRow.id] ?? []).map { $0.toFile() }
                let sections = sectionsByPiece[pieceRow.id] ?? []
                let (genre, genreName) = resolveGenre(pieceRow.genre_id, in: genresById)
                let credits = (creditsByPiece[pieceRow.id] ?? []).sorted { $0.orderIndex < $1.orderIndex }
                return pieceRow.toPiece(files: files, sections: sections, credits: credits, genre: genre, genreName: genreName)
            }
        let artists = (artistsByWork[row.id] ?? []).sorted { $0.orderIndex < $1.orderIndex }
        return row.toWork(pieces: pieces, artists: artists)
    }
}

// MARK: - Section Tree Builder

/// Groups section rows by piece_id and builds parent/child trees, returning top-level sections per piece.
private func buildSectionTrees(from rows: [SectionRow]) -> [UUID: [Section]] {
    let byPiece = Dictionary(grouping: rows, by: { $0.piece_id })
    var result: [UUID: [Section]] = [:]

    for (pieceId, pieceRows) in byPiece {
        guard let pieceId else { continue }

        // Group by parent_section_id
        let byParent = Dictionary(grouping: pieceRows, by: { $0.parent_section_id })

        // Recursive function to build children
        func buildChildren(parentId: UUID?) -> [Section] {
            (byParent[parentId] ?? [])
                .sorted { ($0.order_index ?? 0) < ($1.order_index ?? 0) }
                .map { row in
                    row.toSection(children: buildChildren(parentId: row.id))
                }
        }

        result[pieceId] = buildChildren(parentId: nil)
    }
    return result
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

extension AnyJSON {
    /// `{"role": ["name", …]}` → `[String: [String]]`; nil if the JSON has any other shape.
    var asStringListDictionary: [String: [String]]? {
        guard case .object(let object) = self else { return nil }
        var result: [String: [String]] = [:]
        for (key, value) in object {
            guard case .array(let items) = value else { return nil }
            result[key] = items.compactMap { item in
                if case .string(let s) = item { return s }
                return nil
            }
        }
        return result
    }
}
