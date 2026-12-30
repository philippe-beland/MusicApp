import Foundation
import Supabase

// MARK: - Database Row DTO (matches discover.albums exactly)

struct AlbumRow: Codable, Sendable {
    let id: UUID
    let title: String
    let artist: String?
    let genre: String?
    let source: String?
    let album_type: String?
    let author: String?
    let director: String?
    let actors: String?
    let country: String?
    let length_seconds: Int?
    let appreciation: String?
    let in_theaters: Bool
    let project_release_date: String?
    let release_date: String?
    let spotify_url: String?
    let apple_music_url: String?
    let soundtrack_net_url: String?
    let notion_url: String?
    let notion_created_at: String?
    let created_at: String?
    let updated_at: String?
}

// MARK: - Date helpers

/// Shared parsing/formatting for the Discover schema's `date` and `timestamptz`
/// columns, which PostgREST returns as strings.
enum Discover {
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    private static let isoWithFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// `date` column → Date.
    static func parseDay(_ s: String?) -> Date? {
        guard let s else { return nil }
        return dayFormatter.date(from: s)
    }

    /// `timestamptz` column → Date (best-effort; used for display/sort only).
    static func parseTimestamp(_ s: String?) -> Date? {
        guard let s else { return nil }
        return isoWithFraction.date(from: s) ?? isoPlain.date(from: s)
    }

    /// Date → `date` column string.
    static func dayString(_ date: Date?) -> String? {
        guard let date else { return nil }
        return dayFormatter.string(from: date)
    }

    /// Date → `timestamptz` column string.
    static func timestampString(_ date: Date) -> String {
        isoPlain.string(from: date)
    }
}

// MARK: - Row → Model Mapping

extension AlbumRow {
    func toAlbum() -> Album {
        Album(
            id: id,
            title: title,
            artist: artist,
            genre: genre.flatMap { SoundtrackGenre(rawValue: $0) },
            source: source,
            albumType: album_type,
            author: author,
            director: director,
            actors: actors,
            country: country,
            lengthSeconds: length_seconds,
            appreciation: appreciation.flatMap { SoundtrackAppreciation(rawValue: $0) },
            inTheaters: in_theaters,
            projectReleaseDate: Discover.parseDay(project_release_date),
            releaseDate: Discover.parseDay(release_date),
            spotifyURL: spotify_url.flatMap { URL(string: $0) },
            appleMusicURL: apple_music_url.flatMap { URL(string: $0) },
            soundtrackNetURL: soundtrack_net_url.flatMap { URL(string: $0) },
            notionURL: notion_url.flatMap { URL(string: $0) },
            notionCreatedAt: Discover.parseTimestamp(notion_created_at),
            createdAt: Discover.parseTimestamp(created_at),
            updatedAt: Discover.parseTimestamp(updated_at)
        )
    }
}

// MARK: - Fetch

/// Browses one page of a genre, optionally narrowed to a status. Filtering and
/// paging happen in the request, so we never depend on PostgREST's row cap.
func fetchAlbums(
    genre: SoundtrackGenre,
    status: AlbumStatusFilter,
    period: DiscoverPeriod,
    sort: DiscoverSort,
    offset: Int,
    limit: Int
) async throws -> [Album] {
    var query = supabase
        .schema("discover")
        .from("albums")
        .select()
        .eq("genre", value: genre.rawValue)
    switch status {
    case .unlistened:
        query = query.filter("appreciation", operator: "is", value: "null")
    case .value(let appreciation):
        query = query.eq("appreciation", value: appreciation.rawValue)
    }
    // Albums without a release date drop out while a period is active.
    if let start = period.startDay {
        query = query.gte("release_date", value: start)
    }
    if let end = period.endDay {
        query = query.lte("release_date", value: end)
    }

    var ordered: PostgrestTransformBuilder = query
    switch sort {
    case .title:
        ordered = ordered.order("title")
    case .recentlyAdded:
        // New albums have the latest created_at; rows imported in bulk share one, so
        // fall back to the original Notion creation date, then the title.
        ordered = ordered
            .order("created_at", ascending: false, nullsFirst: false)
            .order("notion_created_at", ascending: false, nullsFirst: false)
            .order("title")
    }

    let rows: [AlbumRow] = try await ordered
        .range(from: offset, to: offset + limit - 1)
        .execute()
        .value
    return rows.map { $0.toAlbum() }
}

private struct SearchAlbumsParams: Encodable, Sendable {
    let search: String
    let genre_filter: String
    let sort: String
    let row_offset: Int
    let row_limit: Int
}

/// Accent/case-insensitive search within a genre, across every status and period.
/// Runs the `discover.search_albums` function (see `Database/discover_search_albums.sql`).
func searchAlbums(
    text: String,
    genre: SoundtrackGenre,
    sort: DiscoverSort,
    offset: Int,
    limit: Int
) async throws -> [Album] {
    let params = SearchAlbumsParams(
        search: text,
        genre_filter: genre.rawValue,
        sort: sort.rawValue,
        row_offset: offset,
        row_limit: limit
    )
    let rows: [AlbumRow] = try await supabase
        .schema("discover")
        .rpc("search_albums", params: params)
        .execute()
        .value
    return rows.map { $0.toAlbum() }
}

// MARK: - Insert / Update DTOs

/// Full row is sent on every update (nils overwrite columns), matching the
/// `music` schema's save pattern in `DataProvider`.
struct AlbumUpdate: Codable, Sendable {
    var title: String?
    var artist: String?
    var genre: String?
    var source: String?
    var album_type: String?
    var author: String?
    var director: String?
    var actors: String?
    var country: String?
    var appreciation: String?
    var in_theaters: Bool?
    var project_release_date: String?
    var release_date: String?
    var spotify_url: String?
    var apple_music_url: String?
    var soundtrack_net_url: String?
    var notion_url: String?
    var updated_at: String?
}

/// `in_theaters` is non-optional so the NOT NULL column is always present on
/// insert; nullable text columns may be omitted (encoded as null).
struct AlbumInsert: Codable, Sendable {
    var title: String
    var artist: String?
    var genre: String?
    var source: String?
    var album_type: String?
    var author: String?
    var director: String?
    var actors: String?
    var country: String?
    var appreciation: String?
    var in_theaters: Bool = false
    var project_release_date: String?
    var release_date: String?
    var spotify_url: String?
    var apple_music_url: String?
    var soundtrack_net_url: String?
    var notion_url: String?
}

// MARK: - Mutation Functions

func insertAlbum(_ album: AlbumInsert) async throws {
    try await supabase
        .schema("discover")
        .from("albums")
        .insert(album)
        .execute()
}

func updateAlbum(id: UUID, update: AlbumUpdate) async throws {
    try await supabase
        .schema("discover")
        .from("albums")
        .update(update)
        .eq("id", value: id)
        .execute()
}

func deleteAlbum(id: UUID) async throws {
    try await supabase
        .schema("discover")
        .from("albums")
        .delete()
        .eq("id", value: id)
        .execute()
}
