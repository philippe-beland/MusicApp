import Foundation
import Supabase

/// Swift port of the Python `load_file` pipeline:
/// read metadata → find/create artist, work, piece → upload to Bunny → save the `file` row.
/// MusicXML / MuseScore / MIDI are the only steps delegated to the Python parse service.
enum ImportService {

    // MARK: DB payloads

    private struct IdRow: Decodable { let id: UUID }
    private struct WorkRef: Decodable {
        let id: UUID
        let artworkUrl: String?
        enum CodingKeys: String, CodingKey { case id, artworkUrl = "artwork_url" }
    }
    private struct FileInsert: Encodable {
        let piece_id: UUID
        let source_type: String
        let instrument_id: UUID?
        let storage_url: String
        let is_primary: Bool
    }
    private struct WorkArtworkUpdate: Encodable { let artwork_url: String }

    // MARK: Entry point

    /// Imports one file. Returns a short human-readable summary.
    static func importFile(_ candidate: ImportCandidate) async throws -> String {
        guard let sourceType = candidate.sourceType, let folder = sourceType.bunnyFolder else {
            throw ImportError.unsupported("\(candidate.fileName) can't be imported yet.")
        }
        let artistName = candidate.artist.trimmedOrNil ?? "Unknown"
        let workTitle = candidate.work.trimmedOrNil ?? "Unknown"

        let artistId = try await findOrCreateArtist(named: artistName)
        let work = try await findOrCreateWork(titled: workTitle, artistId: artistId)

        // Artwork images belong to the work, not to a piece.
        if sourceType == .artwork {
            let url = try await BunnyStorage.upload(fileURL: candidate.url, ownerId: work.id, folder: .artwork)
            try await setArtwork(url, workId: work.id)
            return "Artwork set for “\(workTitle)”"
        }

        guard let title = candidate.title.trimmedOrNil else { throw ImportError.missingTitle }

        // 1. Metadata from the file's contents.
        let content = try await readContent(of: candidate.url, sourceType: sourceType)

        // 2. Storage path is deterministic, so a repeat import is detected before uploading.
        //    Piece must exist first because its id is part of the path.
        let (pieceId, existing) = try await findOrCreatePiece(
            titled: title, workId: work.id, pieceNumber: candidate.pieceNumber ?? content.pieceNumber
        )
        let path = BunnyStorage.storagePath(
            fileName: candidate.fileName, ownerId: pieceId, folder: folder, artistName: artistName
        )
        let expectedURL = BunnyStorage.publicURL(for: path)?.absoluteString

        if let expectedURL, try await fileExists(storageURL: expectedURL) {
            return "Already imported: \(candidate.fileName)"
        }

        // 3. Fill piece fields the library doesn't have yet (existing values always win).
        // A failed genre lookup must never fail the import, so it just leaves genre_id unset.
        let genreId = existing?.genreId == nil
            ? try? await resolveGenreId(tag: content.genre, workId: work.id) : nil
        try await fillPieceMetadata(id: pieceId, existing: existing, content: content, genreId: genreId)

        // 4. Upload + file row.
        let storageURL = try await BunnyStorage.upload(
            fileURL: candidate.url, ownerId: pieceId, folder: folder, artistName: artistName
        )
        let instrumentId = try await findInstrumentId(named: candidate.instrumentName)
        let hasPrimary = try await hasPrimaryFile(pieceId: pieceId, sourceType: sourceType)
        try await supabase.schema("music").from("file").insert(FileInsert(
            piece_id: pieceId,
            source_type: sourceType.rawValue,
            instrument_id: instrumentId,
            storage_url: storageURL.absoluteString,
            is_primary: !hasPrimary
        )).execute()

        // 5. Embedded cover art from audio tags → work artwork (only when the work has none).
        if sourceType == .audio, let art = content.artwork, work.artworkUrl == nil {
            try? await uploadEmbeddedArtwork(art, workId: work.id)
        }

        return "Imported \(sourceType.importLabel): \(title)"
    }

    // MARK: Metadata

    private static func readContent(of url: URL, sourceType: SourceType) async throws -> FileContentMetadata {
        switch sourceType {
        case .audio:
            return try await AudioMetadataReader.read(url)
        case .musicxml, .musescore, .midi:
            return try await ScoreParseService.parse(url).contentMetadata
        default:
            return FileContentMetadata()  // PDF and artwork carry nothing we extract
        }
    }

    private static func fillPieceMetadata(
        id: UUID, existing: Piece?, content: FileContentMetadata, genreId: UUID?
    ) async throws {
        var update = PieceUpdate()
        var changed = false
        /// Only writes a value when the piece has none yet.
        func fill<T>(_ current: T?, _ new: T?, _ set: (T) -> Void) {
            if current == nil, let new { set(new); changed = true }
        }
        fill(existing?.composer, content.composer?.trimmedOrNil) { update.composer = $0 }
        fill(existing?.librettist, content.librettist?.trimmedOrNil) { update.librettist = $0 }
        fill(existing?.copyright, content.copyright?.trimmedOrNil) { update.copyright = $0 }
        fill(existing?.isrc, content.isrc) { update.isrc = $0 }
        fill(existing?.genreId, genreId) { update.genre_id = $0 }
        fill(existing?.keySignature, content.keySignature) { update.key_signature = $0 }
        fill(existing?.timeSignature, content.timeSignature) { update.time_signature = $0 }
        fill(existing?.tempoBPM, content.tempoBPM) { update.tempo_bpm = $0 }
        fill(existing?.durationMS, content.durationMS) { update.duration_ms = $0 }
        guard changed else { return }
        try await updatePiece(id: id, update: update)
    }

    // MARK: Genre

    /// Tag spellings that don't match a genre name or slug directly.
    private static let genreAliases: [String: String] = [
        "soundtrack": "film-score", "score": "film-score", "film": "film-score", "ost": "film-score",
        "hard rock": "rock", "classic rock": "rock", "alternative": "alternative-rock",
        "prog rock": "progressive-rock", "prog": "progressive-rock", "electronica": "electronic",
    ]

    /// The genre for a piece: the file's genre tag matched to the `genre` tree by name or slug,
    /// else the genre another piece of the same work already has (so scores and PDFs without
    /// tags join their album). Returns nil rather than guessing.
    private static func resolveGenreId(tag: String?, workId: UUID) async throws -> UUID? {
        if let key = tag?.trimmed.lowercased(), !key.isEmpty {
            let genres: [GenreRow] = try await fetchAllRows("genre")
            let slug = genreAliases[key] ?? key.replacingOccurrences(of: " ", with: "-")
            if let match = genres.first(where: { $0.name.lowercased() == key || $0.slug == slug }) {
                return match.id
            }
        }
        struct GenreRef: Decodable { let genreId: UUID?; enum CodingKeys: String, CodingKey { case genreId = "genre_id" } }
        let siblings: [GenreRef] = try await supabase.schema("music").from("piece")
            .select("genre_id").eq("work_id", value: workId).not("genre_id", operator: .is, value: "null")
            .limit(1).execute().value
        return siblings.first?.genreId
    }

    // MARK: Find or create

    /// Escapes LIKE wildcards so names are matched literally (case-insensitively).
    private static func likePattern(_ s: String) -> String {
        s.trimmed
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private static func findOrCreateArtist(named name: String) async throws -> UUID {
        let found: [IdRow] = try await supabase.schema("music").from("artist")
            .select("id").ilike("name", pattern: likePattern(name)).limit(1)
            .execute().value
        if let id = found.first?.id { return id }

        let created: IdRow = try await supabase.schema("music").from("artist")
            .insert(ArtistInsert(name: name.trimmed, type: ArtistType.person.rawValue, country: nil))
            .select("id").single().execute().value
        return created.id
    }

    private static func findOrCreateWork(titled rawTitle: String, artistId: UUID) async throws -> WorkRef {
        // Same quirk as the Python pipeline: "Artist - Title" folders keep only the title part.
        let title = rawTitle.components(separatedBy: " - ").dropFirst().first?.trimmed ?? rawTitle.trimmed

        let found: [WorkRef] = try await supabase.schema("music").from("work")
            .select("id, artwork_url, work_artist!inner(artist_id)")
            .ilike("title", pattern: likePattern(title))
            .eq("work_artist.artist_id", value: artistId)
            .limit(1)
            .execute().value
        if let work = found.first { return work }

        let created: IdRow = try await supabase.schema("music").from("work")
            .insert(WorkInsert(title: title, work_type: nil))
            .select("id").single().execute().value
        try await insertWorkArtist(WorkArtistInsert(
            work_id: created.id, artist_id: artistId,
            role: WorkArtistRole.composer.rawValue, order_index: 0
        ))
        return WorkRef(id: created.id, artworkUrl: nil)
    }

    private static func findOrCreatePiece(
        titled title: String, workId: UUID, pieceNumber: Int?
    ) async throws -> (id: UUID, existing: Piece?) {
        let found: [Piece] = try await supabase.schema("music").from("piece")
            .select()
            .ilike("title", pattern: likePattern(title))
            .eq("work_id", value: workId)
            .limit(1)
            .execute().value
        if let piece = found.first { return (piece.id, piece) }

        let created: IdRow = try await supabase.schema("music").from("piece")
            .insert(PieceInsert(work_id: workId, title: title.trimmed, piece_number: pieceNumber))
            .select("id").single().execute().value
        return (created.id, nil)
    }

    // MARK: Files

    private static func fileExists(storageURL: String) async throws -> Bool {
        let rows: [IdRow] = try await supabase.schema("music").from("file")
            .select("id").eq("storage_url", value: storageURL).limit(1).execute().value
        return !rows.isEmpty
    }

    private static func hasPrimaryFile(pieceId: UUID, sourceType: SourceType) async throws -> Bool {
        let rows: [IdRow] = try await supabase.schema("music").from("file")
            .select("id")
            .eq("piece_id", value: pieceId)
            .eq("source_type", value: sourceType.rawValue)
            .eq("is_primary", value: true)
            .limit(1).execute().value
        return !rows.isEmpty
    }

    private static func setArtwork(_ url: URL, workId: UUID) async throws {
        try await supabase.schema("music").from("work")
            .update(WorkArtworkUpdate(artwork_url: url.absoluteString))
            .eq("id", value: workId).execute()
    }

    private static func uploadEmbeddedArtwork(_ art: ArtworkData, workId: UUID) async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cover-\(UUID().uuidString).\(art.fileExtension)")
        try art.data.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = try await BunnyStorage.upload(fileURL: tmp, fileName: "cover.\(art.fileExtension)", ownerId: workId, folder: .artwork)
        try await setArtwork(url, workId: workId)
    }

    // MARK: Instruments

    /// Exact name/alias match first, then best word overlap — same rules as Python `find_instrument_by_name`.
    private static func findInstrumentId(named name: String?) async throws -> UUID? {
        guard let key = name?.trimmed.lowercased(), !key.isEmpty else { return nil }

        let instruments: [Instrument] = try await supabase.schema("music").from("instrument")
            .select("*, instrument_family(name)").execute().value

        var registry: [String: Instrument] = [:]
        for i in instruments { registry[i.name.lowercased()] = i }
        for i in instruments { for alias in i.aliases where registry[alias.lowercased()] == nil { registry[alias.lowercased()] = i } }

        if let exact = registry[key] { return exact.id }

        func words(_ s: String) -> Set<String> {
            Set(s.split(separator: " ").map(String.init).filter { Int($0) == nil })
        }
        let query = words(key)
        let best = registry.max { a, b in
            let (oa, ob) = (query.intersection(words(a.key)).count, query.intersection(words(b.key)).count)
            return oa != ob ? oa < ob : a.key.count > b.key.count   // more overlap wins, shorter key breaks ties
        }
        guard let best, !query.intersection(words(best.key)).isEmpty else { return nil }
        return best.value.id
    }
}
