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
    }
    private struct WorkArtworkUpdate: Encodable { let artwork_url: String }

    // MARK: Entry point

    /// Where a draft's files go: the artist's work and (unless only artwork is attached) the piece.
    /// Built once per draft by `prepare`, then handed to `importFile` for each file.
    struct Target {
        let artistName: String
        let workId: UUID
        let workTitle: String
        /// The work's cover, if it has one; embedded cover art only fills it when nil.
        var workArtworkURL: String?
        let pieceId: UUID?
        let pieceTitle: String
    }

    /// Finds or creates the artist, work and piece for a draft, then writes the reviewed details once.
    /// Safe to repeat: everything is find-or-create and details only fill blanks unless overwriting.
    static func prepare(_ draft: ImportDraft) async throws -> Target {
        let artistName = draft.artist.trimmedOrNil ?? "Unknown"
        let workTitle = draft.work.trimmedOrNil ?? "Unknown"

        // Adding to an existing piece: its ids are known. The form started from the piece's own values,
        // so writing it back only adds what the new files supplied (or what the user changed).
        if let lock = draft.lock {
            if !draft.pendingFiles.allSatisfy(\.belongsToWork) {
                try await fillPieceMetadata(
                    id: lock.pieceID, existing: lock.piece, details: draft.details,
                    genreId: draft.details.genreId, overwrite: true
                )
            }
            return Target(
                artistName: artistName, workId: lock.workID, workTitle: workTitle,
                workArtworkURL: lock.workArtworkURL, pieceId: lock.pieceID, pieceTitle: draft.title
            )
        }

        let artistId = try await findOrCreateArtist(named: artistName)
        let work = try await findOrCreateWork(titled: workTitle, artistId: artistId)

        // Only artwork attached: it belongs to the work, so there's no piece to create.
        if draft.pendingFiles.allSatisfy(\.belongsToWork) {
            return Target(
                artistName: artistName, workId: work.id, workTitle: workTitle,
                workArtworkURL: work.artworkUrl, pieceId: nil, pieceTitle: ""
            )
        }

        guard let title = draft.title.trimmedOrNil else { throw ImportError.missingTitle }
        let details = draft.details

        let editionId = try await findOrCreateEdition(
            workId: work.id, type: draft.editionType, subtitle: draft.editionSubtitle.trimmedOrNil
        )

        // Piece must exist first because its id is part of every file's storage path.
        let (pieceId, existing) = try await findOrCreatePiece(
            titled: title, workId: work.id, editionId: editionId, pieceNumber: details.pieceNumberValue
        )

        // By default existing values win; the user can opt to overwrite.
        // A failed sibling-genre lookup must never fail the import, so it just leaves genre_id unset.
        var genreId = details.genreId
        if genreId == nil, existing?.genreId == nil {
            genreId = (try? await siblingGenreId(workId: work.id)) ?? nil
        }
        try await fillPieceMetadata(
            id: pieceId, existing: existing, details: details, genreId: genreId,
            overwrite: draft.overwriteExisting
        )

        return Target(
            artistName: artistName, workId: work.id, workTitle: workTitle,
            workArtworkURL: work.artworkUrl, pieceId: pieceId, pieceTitle: title
        )
    }

    /// Uploads one file and attaches it to the target. Returns a short human-readable summary.
    static func importFile(_ file: ImportFile, into target: inout Target) async throws -> String {
        guard let sourceType = file.sourceType, let folder = sourceType.bunnyFolder else {
            throw ImportError.unsupported("\(file.fileName) can't be imported yet.")
        }

        // Artwork images belong to the work, not to a piece.
        if sourceType == .artwork {
            let url = try await BunnyStorage.upload(fileURL: file.url, ownerId: target.workId, folder: .artwork)
            try await setArtwork(url, workId: target.workId)
            target.workArtworkURL = url.absoluteString
            return "Artwork set for “\(target.workTitle)”"
        }
        guard let pieceId = target.pieceId else { throw ImportError.missingTitle }

        // Storage path is deterministic, so a repeat import is detected before uploading.
        let path = BunnyStorage.storagePath(
            fileName: file.fileName, ownerId: pieceId, folder: folder, artistName: target.artistName
        )
        let expectedURL = BunnyStorage.publicURL(for: path)?.absoluteString
        if let expectedURL, try await fileExists(storageURL: expectedURL) {
            return "Already imported"
        }

        let storageURL = try await BunnyStorage.upload(
            fileURL: file.url, ownerId: pieceId, folder: folder, artistName: target.artistName
        )
        let instrumentId = try await findInstrumentId(named: file.instrumentName)
        try await supabase.schema("music").from("file").insert(FileInsert(
            piece_id: pieceId,
            source_type: sourceType.rawValue,
            instrument_id: instrumentId,
            storage_url: storageURL.absoluteString
        )).execute()

        // Embedded cover art from audio tags → work artwork (only when the work has none).
        if sourceType == .audio, let art = file.artwork, target.workArtworkURL == nil,
           let url = try? await uploadEmbeddedArtwork(art, workId: target.workId) {
            target.workArtworkURL = url.absoluteString
        }

        return "Imported \(sourceType.importLabel)"
    }

    // MARK: Metadata

    /// Reads what the file itself says (tags, parsed score). Used to pre-fill the review form.
    static func readContent(of url: URL, sourceType: SourceType) async throws -> FileContentMetadata {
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
        id: UUID, existing: Piece?, details: ImportDetails, genreId: UUID?, overwrite: Bool
    ) async throws {
        var update = PieceUpdate()
        var changed = false
        /// Writes a value when the piece has none yet, or always when overwriting.
        /// A blank field never clears what's stored.
        func fill<T: Equatable>(_ current: T?, _ new: T?, _ set: (T) -> Void) {
            guard let new else { return }
            if current == nil || (overwrite && current != new) { set(new); changed = true }
        }
        fill(existing?.composer, details.composer.trimmedOrNil) { update.composer = $0 }
        fill(existing?.librettist, details.librettist.trimmedOrNil) { update.librettist = $0 }
        fill(existing?.copyright, details.copyright.trimmedOrNil) { update.copyright = $0 }
        fill(existing?.isrc, details.isrc.trimmedOrNil) { update.isrc = $0 }
        fill(existing?.genreId, genreId) { update.genre_id = $0 }
        fill(existing?.keySignature, details.keySignature.trimmedOrNil) { update.key_signature = $0 }
        fill(existing?.timeSignature, details.timeSignature.trimmedOrNil) { update.time_signature = $0 }
        fill(existing?.tempoBPM, details.tempoBPM) { update.tempo_bpm = $0 }
        fill(existing?.durationMS, details.durationMS) { update.duration_ms = $0 }
        // The piece number is only editable on an existing piece when overwriting.
        if existing != nil { fill(existing?.pieceNumber, details.pieceNumberValue) { update.piece_number = $0 } }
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
    static func matchGenre(tag: String?, in genres: [GenreRow]) -> UUID? {
        guard let key = tag?.trimmed.lowercased(), !key.isEmpty else { return nil }
        let slug = genreAliases[key] ?? key.replacingOccurrences(of: " ", with: "-")
        return genres.first(where: { $0.name.lowercased() == key || $0.slug == slug })?.id
    }

    /// The genre another piece of the same work already has, so untagged files join their album.
    private static func siblingGenreId(workId: UUID) async throws -> UUID? {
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
        // "Beethoven, Ludwig van" and "Ludwig van Beethoven" are the same person.
        let parts = name.contains(",") ? ArtistNameParser.parse(name) : nil
        var spellings = [name.trimmed]
        if let parts {
            spellings.append(ArtistNameParser.natural(given: parts.given, family: parts.family))
            spellings.append("\(parts.family), \(parts.given)")
        }
        for spelling in spellings {
            let found: [IdRow] = try await supabase.schema("music").from("artist")
                .select("id").ilike("name", pattern: likePattern(spelling)).limit(1)
                .execute().value
            if let id = found.first?.id { return id }
        }
        if let parts {
            let found: [IdRow] = try await supabase.schema("music").from("artist")
                .select("id")
                .ilike("given_name", pattern: likePattern(parts.given))
                .ilike("family_name", pattern: likePattern(parts.family))
                .limit(1).execute().value
            if let id = found.first?.id { return id }
        }

        // Only comma-form input is unambiguous enough to store the parts.
        let insert = parts.map {
            ArtistInsert(name: ArtistNameParser.natural(given: $0.given, family: $0.family),
                         given_name: $0.given, family_name: $0.family,
                         type: ArtistType.person.rawValue, country: nil)
        } ?? ArtistInsert(name: name.trimmed, type: ArtistType.person.rawValue, country: nil)
        let created: IdRow = try await supabase.schema("music").from("artist")
            .insert(insert)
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

    /// The work's edition of this type and subtitle, created (after the existing ones) when missing.
    private static func findOrCreateEdition(workId: UUID, type: EditionType, subtitle: String?) async throws -> UUID {
        let editions: [WorkEdition] = try await supabase.schema("music").from("work_edition")
            .select().eq("work_id", value: workId).execute().value
        let wanted = subtitle?.lowercased() ?? ""
        if let match = editions.first(where: {
            $0.editionType == type && ($0.subtitle?.trimmed.lowercased() ?? "") == wanted
        }) { return match.id }
        return try await insertEdition(EditionInsert(
            work_id: workId, edition_type: type.rawValue, subtitle: subtitle,
            sort_order: (editions.map(\.sortOrder).max() ?? -1) + 1
        ))
    }

    private static func findOrCreatePiece(
        titled title: String, workId: UUID, editionId: UUID, pieceNumber: Int?
    ) async throws -> (id: UUID, existing: Piece?) {
        // The same title can exist in two editions (album track and film cue), so match within one.
        let found: [Piece] = try await supabase.schema("music").from("piece")
            .select()
            .ilike("title", pattern: likePattern(title))
            .eq("edition_id", value: editionId)
            .limit(1)
            .execute().value
        if let piece = found.first { return (piece.id, piece) }

        let created: IdRow = try await supabase.schema("music").from("piece")
            .insert(PieceInsert(work_id: workId, edition_id: editionId, title: title.trimmed, piece_number: pieceNumber))
            .select("id").single().execute().value
        return (created.id, nil)
    }

    // MARK: Files

    private static func fileExists(storageURL: String) async throws -> Bool {
        let rows: [IdRow] = try await supabase.schema("music").from("file")
            .select("id").eq("storage_url", value: storageURL).limit(1).execute().value
        return !rows.isEmpty
    }

    private static func setArtwork(_ url: URL, workId: UUID) async throws {
        try await supabase.schema("music").from("work")
            .update(WorkArtworkUpdate(artwork_url: url.absoluteString))
            .eq("id", value: workId).execute()
    }

    private static func uploadEmbeddedArtwork(_ art: ArtworkData, workId: UUID) async throws -> URL {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cover-\(UUID().uuidString).\(art.fileExtension)")
        try art.data.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let url = try await BunnyStorage.upload(fileURL: tmp, fileName: "cover.\(art.fileExtension)", ownerId: workId, folder: .artwork)
        try await setArtwork(url, workId: workId)
        return url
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

        /// Drops a plural "s" so "Keyboards" / "Guitars" match "Keyboard" / "Guitar" (but not "Bass" or "Brass").
        func singular(_ w: String) -> String {
            w.count > 3 && w.hasSuffix("s") && !w.hasSuffix("ss") ? String(w.dropLast()) : w
        }
        if let exact = registry.first(where: { singular($0.key) == singular(key) }) { return exact.value.id }

        func words(_ s: String) -> Set<String> {
            Set(s.split(separator: " ").map(String.init).filter { Int($0) == nil }.map(singular))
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
