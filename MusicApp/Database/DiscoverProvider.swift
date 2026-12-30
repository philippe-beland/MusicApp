import Foundation

/// Discover section data store. Mirrors `DataProvider` but backed by the
/// independent `discover` schema. Injected app-wide and loaded on launch.
/// Status filter for browsing. No appreciation = still "to listen".
enum AlbumStatusFilter: Hashable {
    case value(SoundtrackAppreciation)
    case unlistened
}

enum DiscoverSort: String, CaseIterable, Identifiable, Hashable {
    case title
    case recentlyAdded

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .title: "Title (A–Z)"
        case .recentlyAdded: "Recently added"
        }
    }
}

struct MonthYear: Hashable {
    var year: Int
    var month: Int   // 1...12
}

/// Release-date window, inclusive on both ends; either end may be open.
struct DiscoverPeriod: Hashable {
    var from: MonthYear?
    var to: MonthYear?

    var isActive: Bool { from != nil || to != nil }

    /// First day of the `from` month, as a `date` column string.
    var startDay: String? {
        from.map { String(format: "%04d-%02d-01", $0.year, $0.month) }
    }

    /// Last day of the `to` month, as a `date` column string.
    var endDay: String? {
        guard let to else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        let first = calendar.date(from: DateComponents(year: to.year, month: to.month, day: 1))
        let days = first.flatMap { calendar.range(of: .day, in: .month, for: $0)?.count } ?? 31
        return String(format: "%04d-%02d-%02d", to.year, to.month, days)
    }
}

/// What the Discover list is currently showing. A non-empty `search` ignores
/// `status` and `period` (all of the genre is searched); genre and sort always apply.
struct DiscoverQuery: Hashable {
    var genre: SoundtrackGenre
    var status: AlbumStatusFilter
    var period: DiscoverPeriod
    var sort: DiscoverSort
    var search: String
}

@Observable
class DiscoverProvider {
    /// Albums are fetched a page at a time, filtered in the database.
    static let pageSize = 100

    private(set) var albums: [Album] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    /// True when the last page was full, i.e. more rows may exist.
    private(set) var hasMore = false
    var error: String?

    private var query: DiscoverQuery?
    /// Bumped on every (re)load so a slow, superseded response can't overwrite a newer one.
    private var generation = 0

    /// Replaces the list with the first page for `query`.
    func load(_ query: DiscoverQuery) async {
        self.query = query
        generation += 1
        let current = generation
        isLoading = true
        isLoadingMore = false
        error = nil

        do {
            let page = try await fetchPage(query, offset: 0)
            guard current == generation else { return }
            albums = page
            hasMore = page.count == Self.pageSize
        } catch is CancellationError {
            return
        } catch {
            guard current == generation else { return }
            albums = []
            hasMore = false
            self.error = error.localizedDescription
        }
        if current == generation { isLoading = false }
    }

    /// Re-runs the current query (after a save/delete or archive toggle).
    func reload() async {
        guard let query else { return }
        await load(query)
    }

    /// Kept for launch-time loading: refreshes whatever Discover is showing.
    func loadAll() async { await reload() }

    /// Appends the next page of the current query.
    func loadMore() async {
        guard let query, hasMore, !isLoading, !isLoadingMore else { return }
        let current = generation
        isLoadingMore = true
        defer { if current == generation { isLoadingMore = false } }
        do {
            let page = try await fetchPage(query, offset: albums.count)
            guard current == generation else { return }
            albums += page
            hasMore = page.count == Self.pageSize
        } catch {
            if current == generation { self.error = error.localizedDescription }
        }
    }

    private func fetchPage(_ query: DiscoverQuery, offset: Int) async throws -> [Album] {
        let text = query.search.trimmed
        if text.isEmpty {
            return try await fetchAlbums(
                genre: query.genre, status: query.status, period: query.period,
                sort: query.sort, offset: offset, limit: Self.pageSize
            )
        }
        return try await searchAlbums(
            text: text, genre: query.genre, sort: query.sort,
            offset: offset, limit: Self.pageSize
        )
    }

    func saveAlbum(_ album: Album) async throws {
        let update = AlbumUpdate(
            title: album.title,
            artist: album.artist,
            genre: album.genre?.rawValue,
            source: album.source,
            album_type: album.albumType,
            author: album.author,
            director: album.director,
            actors: album.actors,
            country: album.country,
            appreciation: album.appreciation?.rawValue,
            in_theaters: album.inTheaters,
            project_release_date: Discover.dayString(album.projectReleaseDate),
            release_date: Discover.dayString(album.releaseDate),
            spotify_url: album.spotifyURL?.absoluteString,
            apple_music_url: album.appleMusicURL?.absoluteString,
            soundtrack_net_url: album.soundtrackNetURL?.absoluteString,
            notion_url: album.notionURL?.absoluteString,
            updated_at: Discover.timestampString(Date())
        )
        try await updateAlbum(id: album.id, update: update)
        await reload()
    }

    func createAlbum(_ insert: AlbumInsert) async throws {
        try await insertAlbum(insert)
        await reload()
    }

    func removeAlbum(_ album: Album) async throws {
        try await deleteAlbum(id: album.id)
        await reload()
    }
}
