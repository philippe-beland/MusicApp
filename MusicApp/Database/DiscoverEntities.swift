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
    let archived: Bool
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
            archived: archived,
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

func fetchAlbums(includeArchived: Bool = false) async throws -> [Album] {
    // Filter archived rows in the request (not the client) so we don't pull the
    // whole table — PostgREST otherwise returns up to its 1000-row default cap.
    let base = supabase
        .schema("discover")
        .from("albums")
        .select()
    let filtered = includeArchived ? base : base.eq("archived", value: false)

    let rows: [AlbumRow] = try await filtered
        .order("title")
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
    var archived: Bool?
    var in_theaters: Bool?
    var project_release_date: String?
    var release_date: String?
    var spotify_url: String?
    var apple_music_url: String?
    var soundtrack_net_url: String?
    var notion_url: String?
    var updated_at: String?
}

/// `archived`/`in_theaters` are non-optional so the NOT NULL columns are always
/// present on insert; nullable text columns may be omitted (encoded as null).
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
    var archived: Bool = false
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
