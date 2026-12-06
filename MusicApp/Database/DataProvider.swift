import Foundation
import SwiftUI

enum PieceStatusFilter: String, CaseIterable {
    case listened, scoreRead, transcribed, analyzed, played

    var label: String {
        switch self {
        case .listened: "Listened"
        case .scoreRead: "Score"
        case .transcribed: "Transcribed"
        case .analyzed: "Analyzed"
        case .played: "Played"
        }
    }

    var icon: String {
        switch self {
        case .listened: "ear"
        case .scoreRead: "book"
        case .transcribed: "list.clipboard"
        case .analyzed: "chart.bar.doc.horizontal"
        case .played: "guitars"
        }
    }

    var color: Color {
        switch self {
        case .listened: .blue
        case .scoreRead: .orange
        case .transcribed: .green
        case .analyzed: .purple
        case .played: .red
        }
    }

    func isCompleted(in piece: Piece) -> Bool {
        switch self {
        case .listened: piece.listened
        case .scoreRead: piece.scoreRead
        case .transcribed: piece.transcribed
        case .analyzed: piece.analyzed
        case .played: piece.played
        }
    }
}

@Observable
class DataProvider {
    var artists: [Artist] = []
    var works: [Work] = []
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

    var isFiltering: Bool { !activeFilters.isEmpty }

    func piecePassesFilters(_ piece: Piece) -> Bool {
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
                change(&works[w].pieces[p])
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

    func saveArtist(_ artist: Artist) async throws {
        let update = ArtistUpdate(
            name: artist.name,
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
            country: work.country,
            release_date: work.releaseDate.map { Self.dateFormatter.string(from: $0) },
            opus: work.opus,
            catalogue_number: work.catalogueNumber,
            premiere_location: work.premiereLocation,
            film_title: work.filmTitle,
            director: work.director,
            awards: work.awards,
            label: work.label,
            producer: work.producer,
            recording_studio: work.recordingStudio,
            notes: work.notes
        )
        try await updateWork(id: work.id, update: update)
        let row = try await fetchWork(id: work.id)
        mutateWork(id: work.id) { current in
            var fresh = row
            fresh.artists = current.artists
            fresh.pieces = current.pieces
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
            played: piece.played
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

    func createArtist(name: String, type: ArtistType, country: String?) async throws {
        let insert = ArtistInsert(
            name: name,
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
        await loadAll()
    }

    func createPiece(workId: UUID, title: String, pieceNumber: Int?) async throws {
        let insert = PieceInsert(
            work_id: workId,
            title: title,
            piece_number: pieceNumber
        )
        try await insertPiece(insert)
        await loadAll()
    }
}
