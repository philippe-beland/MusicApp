import Foundation
import SwiftUI

enum PieceStatusFilter: String, CaseIterable {
    case listened, scoreRead, transcribed, analyzed, playedBass, playedGuitar, playedGuitarSolo

    var label: String {
        switch self {
        case .listened: "Listened"
        case .scoreRead: "Score"
        case .transcribed: "Transcribed"
        case .analyzed: "Analyzed"
        case .playedBass: "Bass"
        case .playedGuitar: "Guitar"
        case .playedGuitarSolo: "Guitar Solo"
        }
    }

    var icon: String {
        switch self {
        case .listened: "ear"
        case .scoreRead: "book"
        case .transcribed: "list.clipboard"
        case .analyzed: "chart.bar.doc.horizontal"
        case .playedBass: "guitars"
        case .playedGuitar: "guitars"
        case .playedGuitarSolo: "guitars"
        }
    }

    var color: Color {
        switch self {
        case .listened: .blue
        case .scoreRead: .orange
        case .transcribed: .green
        case .analyzed: .purple
        case .playedBass: .red
        case .playedGuitar: .pink
        case .playedGuitarSolo: .yellow
        }
    }

    var keyPath: WritableKeyPath<Piece, Bool> {
        switch self {
        case .listened: \.listened
        case .scoreRead: \.scoreRead
        case .transcribed: \.transcribed
        case .analyzed: \.analyzed
        case .playedBass: \.playedBass
        case .playedGuitar: \.playedGuitar
        case .playedGuitarSolo: \.playedGuitarSolo
        }
    }

    /// Bass / guitar practice only applies to albums; classical and other work types have no "played" steps.
    var isAlbumOnly: Bool {
        switch self {
        case .playedBass, .playedGuitar, .playedGuitarSolo: true
        default: false
        }
    }

    /// The statuses tracked for pieces of a work type, in study order.
    static func applicable(to workType: WorkType?) -> [PieceStatusFilter] {
        allCases.filter { !$0.isAlbumOnly || workType == .album }
    }

    func isCompleted(in piece: Piece) -> Bool {
        switch self {
        case .listened: piece.listened
        case .scoreRead: piece.scoreRead
        case .transcribed: piece.transcribed
        case .analyzed: piece.analyzed
        case .playedBass: piece.playedBass
        case .playedGuitar: piece.playedGuitar
        case .playedGuitarSolo: piece.playedGuitarSolo
        }
    }
}

@Observable
class DataProvider {
    var artists: [Artist] = []
    var works: [Work] = []
    /// Universes and their leitmotif definitions. Occurrences live on `Piece.leitmotifs`.
    var universes: [Universe] = []
    var leitmotifs: [MusicalPattern] = []
    var isLoading = false
    var error: String?

    /// Message for a failed user action (save, delete…); shown as an alert by ContentView.
    var actionError: String?

    func report(_ error: Error, while action: String) {
        actionError = "Couldn't \(action): \(error.localizedDescription)"
    }

    /// The genre tree (roots and subgenres), for the genre pickers.
    var genreTree: [GenreRow] = []

    struct GenreOption: Identifiable, Hashable {
        let id: UUID
        /// Full path, e.g. "Rock › Metal › Thrash Metal".
        let label: String
    }

    /// Every genre as a flat list in tree order (roots in the app's usual order, children by name).
    var genreOptions: [GenreOption] {
        let byParent = Dictionary(grouping: genreTree, by: \.parent_id)
        func rank(_ row: GenreRow) -> Int {
            guard row.parent_id == nil else { return 0 }
            let root = row.slug.flatMap { Genre(slug: $0) } ?? .other
            return Genre.allCases.firstIndex(of: root) ?? Genre.allCases.count
        }
        func walk(_ parent: UUID?, _ path: [String]) -> [GenreOption] {
            (byParent[parent] ?? [])
                .sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                .flatMap { row -> [GenreOption] in
                    let here = path + [row.name]
                    return [GenreOption(id: row.id, label: here.joined(separator: " › "))] + walk(row.id, here)
                }
        }
        return walk(nil, [])
    }

    /// When each piece was marked listened; drives the "Recently Listened" carousel.
    var listenedAt: [UUID: Date] = [:]

    /// Pieces in the order they were last marked listened, newest first.
    func recentlyListenedPieces(limit: Int = 30) -> [(piece: Piece, work: Work)] {
        var lookup: [UUID: (piece: Piece, work: Work)] = [:]
        for work in works {
            for piece in work.pieces where listenedAt[piece.id] != nil { lookup[piece.id] = (piece, work) }
        }
        return listenedAt
            .sorted { $0.value > $1.value }
            .compactMap { lookup[$0.key] }
            .prefix(limit)
            .map { $0 }
    }

    /// Works with a listened piece, most recently listened first.
    var recentlyListenedWorks: [Work] {
        let stamped: [(work: Work, date: Date)] = works.compactMap { work in
            guard let date = work.pieces.compactMap({ listenedAt[$0.id] }).max() else { return nil }
            return (work, date)
        }
        return stamped.sorted { $0.date > $1.date }.prefix(15).map(\.work)
    }

    // Active filters — when a filter is on, pieces that already have that status are hidden
    var activeFilters: Set<PieceStatusFilter> = []

    /// Instrument name; when set, only pieces with sheet music for that instrument are kept.
    var sheetMusicInstrument: String?

    var isFiltering: Bool { !activeFilters.isEmpty || sheetMusicInstrument != nil }

    /// File kinds that count as sheet music (MIDI and audio don't).
    private static let sheetMusicTypes: Set<SourceType> = [.pdfScore, .musicxml, .musescore, .guitarPro]

    /// Instruments that have at least one sheet-music file somewhere in the library, sorted by name.
    var sheetMusicInstruments: [String] {
        let names = works.flatMap(\.pieces).flatMap { $0.files ?? [] }
            .filter { Self.sheetMusicTypes.contains($0.sourceType) }
            .compactMap(\.instrumentName)
        return Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func piecePassesFilters(_ piece: Piece) -> Bool {
        if let instrument = sheetMusicInstrument {
            let hasScore = (piece.files ?? []).contains {
                Self.sheetMusicTypes.contains($0.sourceType) && $0.instrumentName == instrument
            }
            if !hasScore { return false }
        }
        for filter in activeFilters {
            if filter.isCompleted(in: piece) { return false }
        }
        return true
    }

    var filteredWorks: [Work] {
        guard isFiltering else { return works }
        return works.compactMap { work in
            let kept = work.pieces.filter { piecePassesFilters($0) }
            guard !kept.isEmpty else { return nil }
            var filtered = work
            filtered.pieces = kept
            return filtered
        }
    }

    func filteredArtists(from artistList: [Artist], works workList: [Work]) -> [Artist] {
        guard isFiltering else { return artistList }
        let worksWithPieces = (workList.isEmpty ? filteredWorks : workList.compactMap { work in
            let kept = work.pieces.filter { piecePassesFilters($0) }
            guard !kept.isEmpty else { return nil }
            var filtered = work
            filtered.pieces = kept
            return filtered
        })
        let artistIdsWithWork = Set(worksWithPieces.map(\.artist.id))
        return artistList.filter { artistIdsWithWork.contains($0.id) }
    }

    /// Loads the whole library. The spinner only shows on the first load; later reloads
    /// refresh in place so the current screen keeps its content and scroll position.
    func loadAll() async {
        isLoading = works.isEmpty && artists.isEmpty
        error = nil

        do {
            async let loadedArtists = fetchArtists()
            async let loadedWorks = fetchWorksWithPieces()
            (artists, works) = try await (loadedArtists, loadedWorks)
            // Optional: the table comes from migration 013, so a missing one must not fail the load.
            listenedAt = (try? await fetchListenedDates()) ?? listenedAt
            if let tree: [GenreRow] = try? await fetchAllRows("genre") { genreTree = tree }
            // Optional like the above: tables from migration 019.
            if let loaded = try? await fetchUniverses() { universes = loaded }
            if let loaded = try? await fetchLeitmotifs() { leitmotifs = loaded }
        } catch {
            self.error = error.localizedDescription
        }

        isLoading = false
    }

    // MARK: In-memory patching (avoids reloading the library after a single edit)

    private func mutateWork(id: UUID, _ change: (inout Work) -> Void) {
        guard let i = works.firstIndex(where: { $0.id == id }) else { return }
        change(&works[i])
    }

    private func mutatePiece(id: UUID, _ change: (inout Piece) -> Void) {
        for w in works.indices {
            if let p = works[w].pieces.firstIndex(where: { $0.id == id }) {
                let number = works[w].pieces[p].pieceNumber
                change(&works[w].pieces[p])
                // A new track number moves the piece to its place in the work.
                if works[w].pieces[p].pieceNumber != number {
                    works[w].pieces.sort(by: Piece.isInWorkOrder)
                }
                return
            }
        }
    }

    private func piece(id: UUID) -> Piece? {
        works.lazy.flatMap(\.pieces).first(where: { $0.id == id })
    }

    /// Replaces an artist everywhere it is held: the artist list and each work's joined artists.
    private func replaceArtist(_ artist: Artist) {
        if let i = artists.firstIndex(where: { $0.id == artist.id }) { artists[i] = artist }
        for w in works.indices {
            for a in works[w].artists.indices where works[w].artists[a].artistId == artist.id {
                works[w].artists[a].artist = artist
            }
        }
    }

    /// Writes a piece update, then refreshes just that piece's own columns in memory
    /// (files, sections, credits and genre are kept as assembled).
    func updatePieceFields(id: UUID, update: PieceUpdate) async throws {
        try await updatePiece(id: id, update: update)
        let row = try await fetchPiece(id: id)
        mutatePiece(id: id) { piece in
            var fresh = row
            fresh.work = piece.work
            fresh.files = piece.files
            fresh.sections = piece.sections
            fresh.credits = piece.credits
            fresh.leitmotifs = piece.leitmotifs
            fresh.links = piece.links
            let (genre, genreName) = resolveGenre(row.genreId, in: genreById)
            fresh.genre = genre
            fresh.genreName = genreName
            piece = fresh
        }
    }

    private var genreById: [UUID: GenreRow] {
        Dictionary(genreTree.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Sets (or clears, with nil) the genre of every piece in a work, then updates them in memory.
    func setGenre(workId: UUID, genreId: UUID?) async throws {
        try await updatePieces(workId: workId, update: PieceUpdate(genre_id: genreId))
        let (genre, genreName) = resolveGenre(genreId, in: genreById)
        mutateWork(id: workId) { work in
            for index in work.pieces.indices {
                work.pieces[index].genreId = genreId
                work.pieces[index].genre = genre
                work.pieces[index].genreName = genreName
            }
        }
    }

    /// Deletes a file from storage, then from the library. Storage goes first, so a failed delete
    /// leaves the file visible to retry rather than orphaned in storage. The piece stays even when
    /// its last file goes.
    func deleteFile(_ file: File) async throws {
        if let url = file.storageURL { try await BunnyStorage.delete(cdnURL: url) }
        try await deleteFileRow(id: file.id)

        guard let pieceId = file.pieceId else { return }
        mutatePiece(id: pieceId) { $0.files?.removeAll { $0.id == file.id } }
    }

    // MARK: Deleting pieces, works and artists

    /// What deleting something removes, for the confirmation dialog.
    struct DeletionImpact {
        var works = 0
        var pieces = 0
        var files = 0
        /// Works kept because another artist is credited on them (artist deletion only).
        var sharedWorks = 0
        /// Pieces that disappear, so the player can stop if it is on one of them.
        var pieceIDs: Set<UUID> = []

        /// "3 works, 24 pieces and 31 files" — only the non-zero parts.
        var summary: String {
            func count(_ n: Int, _ noun: String) -> String? {
                n > 0 ? "\(n) \(noun)\(n == 1 ? "" : "s")" : nil
            }
            let parts = [count(works, "work"), count(pieces, "piece"), count(files, "file")].compactMap { $0 }
            switch parts.count {
            case 0: return "nothing else"
            case 1: return parts[0]
            default: return parts.dropLast().joined(separator: ", ") + " and " + parts.last!
            }
        }
    }

    /// Works that belong to this artist alone. Works shared with another artist are only unlinked.
    private func ownedWorks(of artist: Artist) -> [Work] {
        works.filter { work in
            !work.artists.isEmpty && work.artists.allSatisfy { $0.artistId == artist.id }
        }
    }

    func deletionImpact(of piece: Piece) -> DeletionImpact {
        DeletionImpact(pieces: 1, files: piece.files?.count ?? 0, pieceIDs: [piece.id])
    }

    func deletionImpact(of work: Work) -> DeletionImpact {
        DeletionImpact(
            works: 1, pieces: work.pieces.count,
            files: work.pieces.reduce(0) { $0 + ($1.files?.count ?? 0) },
            pieceIDs: Set(work.pieces.map(\.id))
        )
    }

    func deletionImpact(of artist: Artist) -> DeletionImpact {
        let owned = ownedWorks(of: artist)
        var impact = DeletionImpact()
        for work in owned {
            let part = deletionImpact(of: work)
            impact.works += 1
            impact.pieces += part.pieces
            impact.files += part.files
            impact.pieceIDs.formUnion(part.pieceIDs)
        }
        impact.sharedWorks = works.filter { work in
            work.artists.contains { $0.artistId == artist.id } && !owned.contains { $0.id == work.id }
        }.count
        return impact
    }

    /// Removes a batch of files from storage, a few at a time. Already-missing files count as removed.
    private func deleteFromStorage(_ urls: [URL]) async throws {
        var remaining = urls[...]
        while !remaining.isEmpty {
            let batch = Array(remaining.prefix(8))
            remaining = remaining.dropFirst(batch.count)
            try await withThrowingTaskGroup(of: Void.self) { group in
                for url in batch { group.addTask { try await BunnyStorage.delete(cdnURL: url) } }
                try await group.waitForAll()
            }
        }
    }

    private func storageURLs(of pieces: [Piece]) -> [URL] {
        pieces.flatMap { $0.files ?? [] }.compactMap(\.storageURL)
    }

    /// Deletes a piece with its files (storage first), sections, analysis and progress.
    func deletePiece(_ piece: Piece) async throws {
        do {
            try await deleteFromStorage(storageURLs(of: [piece]))
            try await deletePieceRow(id: piece.id)
        } catch {
            await loadAll()   // the library may be half-deleted; show what is really there
            throw error
        }
        if let workId = piece.workId { mutateWork(id: workId) { $0.pieces.removeAll { $0.id == piece.id } } }
        listenedAt[piece.id] = nil
    }

    /// Deletes a work: its pieces and all their files, its cover, and the work itself.
    func deleteWork(_ work: Work) async throws {
        do {
            try await removeWorkFromStorageAndDatabase(work)
        } catch {
            await loadAll()
            throw error
        }
        forget(works: [work])
    }

    /// Deletes an artist: their photo, and every work credited to them alone (with its pieces and
    /// files). Works shared with another artist are kept and just lose this credit.
    func deleteArtist(_ artist: Artist) async throws {
        let owned = ownedWorks(of: artist)
        do {
            for work in owned { try await removeWorkFromStorageAndDatabase(work) }
            if let url = artist.imageURL { try await BunnyStorage.delete(cdnURL: url) }
            try await deleteArtistRow(id: artist.id)
        } catch {
            await loadAll()
            throw error
        }
        forget(works: owned)
        artists.removeAll { $0.id == artist.id }
        for index in works.indices { works[index].artists.removeAll { $0.artistId == artist.id } }
    }

    /// Storage first, then rows, so a failure leaves things visible and retryable.
    private func removeWorkFromStorageAndDatabase(_ work: Work) async throws {
        var urls = storageURLs(of: work.pieces)
        if let cover = work.artworkURL { urls.append(cover) }
        urls += work.editions.compactMap(\.artworkURL)
        try await deleteFromStorage(urls)
        try await deletePieceRows(workId: work.id)
        try await deleteWorkRow(id: work.id)
    }

    private func forget(works removed: [Work]) {
        let ids = Set(removed.map(\.id))
        works.removeAll { ids.contains($0.id) }
        for piece in removed.flatMap(\.pieces) { listenedAt[piece.id] = nil }
    }

    // MARK: Artwork and photos

    /// Replaces a work's cover with `imageData` (any image format): resized, uploaded under a fresh
    /// name so the CDN can't serve the old picture, then the previous file is deleted from storage.
    func setArtwork(of work: Work, imageData: Data) async throws {
        let url = try await uploadPicture(imageData, ownerId: work.id, square: false)
        try await setWorkArtworkURL(id: work.id, url: url)
        mutateWork(id: work.id) { $0.artworkURL = url }
        if let old = work.artworkURL { try? await BunnyStorage.delete(cdnURL: old) }
    }

    /// Removes a work's cover from storage and from the work.
    func removeArtwork(of work: Work) async throws {
        if let url = work.artworkURL { try await BunnyStorage.delete(cdnURL: url) }
        try await clearWorkArtwork(id: work.id)
        mutateWork(id: work.id) { $0.artworkURL = nil }
    }

    /// Replaces an artist's photo (cropped square), like `setArtwork(of:imageData:)`.
    func setImage(of artist: Artist, imageData: Data) async throws {
        let url = try await uploadPicture(imageData, ownerId: artist.id, square: true)
        try await setArtistImageURL(id: artist.id, url: url)
        var updated = artist
        updated.imageURL = url
        replaceArtist(updated)
        if let old = artist.imageURL { try? await BunnyStorage.delete(cdnURL: old) }
    }

    func removeImage(of artist: Artist) async throws {
        if let url = artist.imageURL { try await BunnyStorage.delete(cdnURL: url) }
        try await clearArtistImage(id: artist.id)
        var updated = artist
        updated.imageURL = nil
        replaceArtist(updated)
    }

    /// Resizes `imageData` to a web-sized JPEG and uploads it to the artwork folder.
    private func uploadPicture(_ imageData: Data, ownerId: UUID, square: Bool) async throws -> URL {
        guard let jpeg = await ArtworkProcessor.jpegData(from: imageData, square: square) else {
            throw ImportError.unsupported("That image couldn't be read.")
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("picture-\(UUID().uuidString).jpg")
        try jpeg.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        return try await BunnyStorage.upload(
            fileURL: tmp, fileName: "cover-\(Int(Date().timeIntervalSince1970)).jpg",
            ownerId: ownerId, folder: .artwork
        )
    }

    func saveArtist(_ artist: Artist) async throws {
        // People keep `name` in sync with their parts; other types have no parts.
        let given = artist.type == .person ? artist.givenName?.trimmedOrNil : nil
        let family = artist.type == .person ? artist.familyName?.trimmedOrNil : nil
        var name = artist.name
        if let family { name = ArtistNameParser.natural(given: given ?? "", family: family) }
        let update = ArtistUpdate(
            name: name,
            given_name: .some(given),
            family_name: .some(family),
            type: artist.type.rawValue,
            country: artist.country,
            members: artist.members,
            notes: artist.notes
        )
        try await updateArtist(id: artist.id, update: update)
        replaceArtist(try await fetchArtist(id: artist.id))
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    func saveWork(_ work: Work) async throws {
        let update = WorkUpdate(
            title: work.title,
            work_type: work.workTypeUpdate,
            form: .some(work.form?.rawValue),
            country: work.country,
            release_date: work.releaseDate.map { Self.dateFormatter.string(from: $0) },
            opus: work.opus,
            catalogue_number: work.catalogueNumber,
            premiere_location: work.premiereLocation,
            film_title: work.filmTitle,
            director: work.director,
            universe_id: .some(work.universeId),
            awards: work.awards,
            label: work.label,
            producer: work.producer,
            recording_studio: work.recordingStudio,
            notes: work.notes
        )
        try await updateWork(id: work.id, update: update)
        // A single-movement work is its one piece, so the piece carries the work's title.
        if work.workType == .singleMovement, work.pieces.count == 1, let only = work.pieces.first,
           only.title != work.title {
            try await updatePiece(id: only.id, update: PieceUpdate(title: work.title))
            mutatePiece(id: only.id) { $0.title = work.title }
        }
        let row = try await fetchWork(id: work.id)
        mutateWork(id: work.id) { current in
            var fresh = row
            fresh.artists = current.artists
            fresh.pieces = current.pieces
            fresh.editions = current.editions
            current = fresh
        }
    }

    func savePiece(_ piece: Piece) async throws {
        let update = PieceUpdate(
            title: piece.title,
            piece_number: piece.pieceNumber,
            composer: piece.composer,
            key_signature: piece.keySignature,
            time_signature: piece.timeSignature,
            tempo_bpm: piece.tempoBPM,
            duration_ms: piece.durationMS,
            feel: piece.feel,
            genre_id: piece.genreId,
            form: piece.form,
            listened: piece.listened,
            score_read: piece.scoreRead,
            transcribed: piece.transcribed,
            analyzed: piece.analyzed,
            played_bass: piece.playedBass,
            played_guitar: piece.playedGuitar,
            played_guitar_solo: piece.playedGuitarSolo
        )
        // Optimistic: show the change at once, roll back if the write fails.
        let previous = self.piece(id: piece.id)
        mutatePiece(id: piece.id) { $0 = piece }
        let previousListenedAt = listenedAt[piece.id]
        if piece.listened != previous?.listened {
            listenedAt[piece.id] = piece.listened ? Date() : nil
        }
        do {
            try await updatePiece(id: piece.id, update: update)
        } catch {
            if let previous { mutatePiece(id: piece.id) { $0 = previous } }
            listenedAt[piece.id] = previousListenedAt
            throw error
        }
    }

    // MARK: Universes and leitmotifs

    func universe(id: UUID?) -> Universe? {
        guard let id else { return nil }
        return universes.first { $0.id == id }
    }

    func leitmotif(id: UUID) -> MusicalPattern? {
        leitmotifs.first { $0.id == id }
    }

    /// Leitmotifs defined for a universe, by name.
    func leitmotifs(in universeId: UUID) -> [MusicalPattern] {
        leitmotifs.filter { $0.universeId == universeId }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func works(in universeId: UUID) -> [Work] {
        works.filter { $0.universeId == universeId }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Every tagged occurrence of a leitmotif with the piece and work it plays in,
    /// ordered by work then piece order then position in the piece.
    func occurrences(of leitmotifId: UUID) -> [(occurrence: PieceLeitmotif, piece: Piece, work: Work)] {
        works.flatMap { work in
            work.pieces.flatMap { piece in
                (piece.leitmotifs ?? [])
                    .filter { $0.patternId == leitmotifId }
                    .map { (occurrence: $0, piece: piece, work: work) }
            }
        }
    }

    /// How many statements each leitmotif has across the library, for ordering pickers.
    func leitmotifUsage() -> [UUID: Int] {
        var usage: [UUID: Int] = [:]
        for work in works {
            for piece in work.pieces {
                for occurrence in piece.leitmotifs ?? [] { usage[occurrence.patternId, default: 0] += 1 }
            }
        }
        return usage
    }

    /// Tags a leitmotif in a piece with nothing but where it starts (when known); every other
    /// detail can be filled in later by editing the statement. Returns the new statement.
    @discardableResult
    func tagLeitmotif(_ leitmotif: MusicalPattern, in pieceId: UUID, atMs startMs: Int?) async throws -> PieceLeitmotif {
        var occurrence = PieceLeitmotif(pieceId: pieceId, patternId: leitmotif.id)
        occurrence.startTimeMs = startMs
        try await saveOccurrence(occurrence)
        return occurrence
    }

    /// Creates a universe and returns it.
    @discardableResult
    func createUniverse(name: String) async throws -> Universe {
        let created = try await insertUniverse(UniverseInsert(name: name))
        universes.append(created)
        universes.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return created
    }

    func saveUniverse(_ universe: Universe) async throws {
        try await updateUniverse(id: universe.id, update: UniverseUpdate(
            name: universe.name,
            description: .some(universe.description?.trimmedOrNil),
            notes: .some(universe.notes?.trimmedOrNil)
        ))
        if let i = universes.firstIndex(where: { $0.id == universe.id }) { universes[i] = universe }
    }

    /// Works and leitmotifs stay; they just stop belonging to the universe.
    func deleteUniverse(_ universe: Universe) async throws {
        try await deleteUniverseRow(id: universe.id)
        universes.removeAll { $0.id == universe.id }
        for i in works.indices where works[i].universeId == universe.id { works[i].universeId = nil }
        for i in leitmotifs.indices where leitmotifs[i].universeId == universe.id {
            leitmotifs[i].universeId = nil
        }
    }

    /// Sets (or clears) the universe of a work.
    func setUniverse(workId: UUID, universeId: UUID?) async throws {
        try await updateWork(id: workId, update: WorkUpdate(universe_id: .some(universeId)))
        mutateWork(id: workId) { $0.universeId = universeId }
    }

    /// Creates a leitmotif in a universe and returns it.
    @discardableResult
    func createLeitmotif(name: String, universeId: UUID?, associatedWith: String? = nil) async throws -> MusicalPattern {
        let created = try await insertMusicalPattern(MusicalPatternInsert(
            name: name,
            pattern_type: PatternType.leitmotiv.rawValue,
            universe_id: universeId,
            associated_with: associatedWith?.trimmedOrNil
        ))
        leitmotifs.append(created)
        leitmotifs.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return created
    }

    func saveLeitmotif(_ leitmotif: MusicalPattern) async throws {
        try await updateLeitmotif(id: leitmotif.id, update: LeitmotifUpdate(
            name: leitmotif.name,
            universe_id: .some(leitmotif.universeId),
            associated_with: .some(leitmotif.associatedWith?.trimmedOrNil),
            canonical_key: .some(leitmotif.canonicalKey?.trimmedOrNil),
            description: .some(leitmotif.description?.trimmedOrNil)
        ))
        if let i = leitmotifs.firstIndex(where: { $0.id == leitmotif.id }) { leitmotifs[i] = leitmotif }
    }

    /// Deletes a leitmotif together with all its tagged occurrences.
    func deleteLeitmotif(_ leitmotif: MusicalPattern) async throws {
        try await deleteLeitmotifRow(id: leitmotif.id)
        leitmotifs.removeAll { $0.id == leitmotif.id }
        for w in works.indices {
            for p in works[w].pieces.indices {
                guard var tagged = works[w].pieces[p].leitmotifs else { continue }
                tagged.removeAll { $0.patternId == leitmotif.id }
                works[w].pieces[p].leitmotifs = tagged.isEmpty ? nil : tagged
            }
        }
    }

    /// Adds a new occurrence to its piece, or updates it when it is already tagged there.
    func saveOccurrence(_ occurrence: PieceLeitmotif) async throws {
        let exists = piece(id: occurrence.pieceId)?.leitmotifs?.contains { $0.id == occurrence.id } ?? false
        if exists {
            try await updatePieceLeitmotif(occurrence)
        } else {
            try await insertPieceLeitmotif(occurrence)
        }
        mutatePiece(id: occurrence.pieceId) { piece in
            var tagged = piece.leitmotifs ?? []
            if let i = tagged.firstIndex(where: { $0.id == occurrence.id }) {
                tagged[i] = occurrence
            } else {
                tagged.append(occurrence)
            }
            piece.leitmotifs = tagged.sorted(by: PieceLeitmotif.isInPieceOrder)
        }
    }

    func deleteOccurrence(_ occurrence: PieceLeitmotif) async throws {
        try await deletePieceLeitmotifRow(id: occurrence.id)
        mutatePiece(id: occurrence.pieceId) { piece in
            piece.leitmotifs?.removeAll { $0.id == occurrence.id }
            if piece.leitmotifs?.isEmpty == true { piece.leitmotifs = nil }
        }
    }

    func createArtist(name: String, givenName: String? = nil, familyName: String? = nil,
                      type: ArtistType, country: String?) async throws {
        let family = type == .person ? familyName?.trimmedOrNil : nil
        let given = family == nil ? nil : givenName?.trimmedOrNil
        let insert = ArtistInsert(
            name: family == nil ? name : ArtistNameParser.natural(given: given ?? "", family: family ?? ""),
            given_name: given,
            family_name: family,
            type: type.rawValue,
            country: country
        )
        try await insertArtist(insert)
        await loadAll()
    }

    func createWork(artistId: UUID, title: String, workType: WorkType) async throws {
        // Insert the work, then link the artist as composer via work_artist.
        let workId = try await insertWork(WorkInsert(
            title: title,
            work_type: workType.rawValue
        ))
        try await insertWorkArtist(WorkArtistInsert(
            work_id: workId,
            artist_id: artistId,
            role: WorkArtistRole.composer.rawValue,
            order_index: 0
        ))
        // Every work has at least one edition; pieces always belong to one.
        _ = try await insertEdition(EditionInsert(
            work_id: workId,
            edition_type: EditionType.defaultType(for: workType).rawValue,
            subtitle: nil,
            sort_order: 0
        ))
        await loadAll()
    }

    func createPiece(workId: UUID, editionId: UUID, title: String, pieceNumber: Int?) async throws {
        let insert = PieceInsert(
            work_id: workId,
            edition_id: editionId,
            title: title,
            piece_number: pieceNumber
        )
        try await insertPiece(insert)
        await loadAll()
    }

    // MARK: Editions

    /// Adds an edition after the work's existing ones.
    func createEdition(workId: UUID, type: EditionType, subtitle: String?) async throws {
        let next = (works.first { $0.id == workId }?.editions.map(\.sortOrder).max() ?? -1) + 1
        _ = try await insertEdition(EditionInsert(
            work_id: workId, edition_type: type.rawValue, subtitle: subtitle?.trimmedOrNil, sort_order: next
        ))
        await loadAll()
    }

    func saveEdition(_ edition: WorkEdition) async throws {
        try await updateEdition(id: edition.id, update: EditionUpdate(
            edition_type: edition.editionType.rawValue,
            subtitle: .some(edition.subtitle?.trimmedOrNil),
            sort_order: edition.sortOrder,
            release_date: .some(edition.releaseDate.map { Self.dateFormatter.string(from: $0) }),
            record_label: .some(edition.recordLabel?.trimmedOrNil),
            catalog_number: .some(edition.catalogNumber?.trimmedOrNil),
            notes: .some(edition.notes?.trimmedOrNil)
        ))
        let row = try await fetchEdition(id: edition.id)
        mutateWork(id: edition.workId) { work in
            guard let i = work.editions.firstIndex(where: { $0.id == edition.id }) else { return }
            work.editions[i] = row
            work.editions.sort(by: WorkEdition.isInWorkOrder)
        }
    }

    /// Moves a piece to another edition of its work (its track number is kept; edit it if it clashes).
    func movePiece(_ piece: Piece, toEdition editionId: UUID) async throws {
        guard piece.editionId != editionId else { return }
        try await updatePieceFields(id: piece.id, update: PieceUpdate(edition_id: editionId))
    }

    /// What deleting an edition removes: its pieces and their files.
    func deletionImpact(of edition: WorkEdition) -> DeletionImpact {
        let pieces = works.first { $0.id == edition.workId }?.pieces(in: edition.id) ?? []
        return DeletionImpact(
            pieces: pieces.count,
            files: pieces.reduce(0) { $0 + ($1.files?.count ?? 0) },
            pieceIDs: Set(pieces.map(\.id))
        )
    }

    /// Deletes an edition with its pieces, their files and its cover. A work's last edition can't go.
    func deleteEdition(_ edition: WorkEdition) async throws {
        guard let work = works.first(where: { $0.id == edition.workId }), work.editions.count > 1 else {
            throw EditionError.lastEdition
        }
        let pieces = work.pieces(in: edition.id)
        do {
            var urls = storageURLs(of: pieces)
            if let cover = edition.artworkURL { urls.append(cover) }
            try await deleteFromStorage(urls)
            try await deletePieceRows(editionId: edition.id)
            try await deleteEditionRow(id: edition.id)
        } catch {
            await loadAll()
            throw error
        }
        mutateWork(id: work.id) { work in
            work.pieces.removeAll { $0.editionId == edition.id }
            work.editions.removeAll { $0.id == edition.id }
        }
        for piece in pieces { listenedAt[piece.id] = nil }
    }

    /// Replaces an edition's cover, like `setArtwork(of:imageData:)` for a work.
    func setArtwork(of edition: WorkEdition, imageData: Data) async throws {
        let url = try await uploadPicture(imageData, ownerId: edition.id, square: false)
        try await setEditionArtworkURL(id: edition.id, url: url)
        updateEditionInMemory(edition) { $0.artworkURL = url }
        if let old = edition.artworkURL { try? await BunnyStorage.delete(cdnURL: old) }
    }

    func removeArtwork(of edition: WorkEdition) async throws {
        if let url = edition.artworkURL { try await BunnyStorage.delete(cdnURL: url) }
        try await clearEditionArtwork(id: edition.id)
        updateEditionInMemory(edition) { $0.artworkURL = nil }
    }

    private func updateEditionInMemory(_ edition: WorkEdition, _ change: (inout WorkEdition) -> Void) {
        mutateWork(id: edition.workId) { work in
            guard let i = work.editions.firstIndex(where: { $0.id == edition.id }) else { return }
            change(&work.editions[i])
        }
    }

    // MARK: Piece links

    /// Links two pieces (album track ↔ cue). The pair is stored once and shows on both pieces.
    func addLink(from piece: Piece, to related: Piece, note: String?) async throws {
        try await insertPieceLink(PieceLinkInsert(
            piece_id: piece.id, related_piece_id: related.id, note: note?.trimmedOrNil
        ))
        await loadAll()
    }

    func removeLink(_ link: PieceLink) async throws {
        try await deletePieceLink(id: link.id)
        for id in [link.pieceId, link.relatedPieceId] {
            mutatePiece(id: id) { piece in
                piece.links?.removeAll { $0.id == link.id }
                if piece.links?.isEmpty == true { piece.links = nil }
            }
        }
    }
}

enum EditionError: LocalizedError {
    case lastEdition

    var errorDescription: String? {
        switch self {
        case .lastEdition: "A work needs at least one edition."
        }
    }
}
