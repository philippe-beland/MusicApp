import Foundation

/// A soundtrack album in the Discover section. Mirrors `discover.albums`.
/// Independent from the `music` schema for now; `author`/`director` are kept as
/// free text so it can eventually link to `music.artist` without a migration.
struct Album: Identifiable, Hashable {

    // MARK: - Identity
    var id: UUID

    // MARK: - Core Info
    var title: String
    var artist: String?
    var genre: SoundtrackGenre?
    var source: String?
    var albumType: String?
    var author: String?
    var director: String?
    var actors: String?
    var country: String?
    var lengthSeconds: Int?

    // MARK: - Classification
    var appreciation: SoundtrackAppreciation?
    var archived: Bool
    var inTheaters: Bool

    // MARK: - Dates
    var projectReleaseDate: Date?
    var releaseDate: Date?

    // MARK: - Links
    var spotifyURL: URL?
    var appleMusicURL: URL?
    var soundtrackNetURL: URL?
    var notionURL: URL?

    // MARK: - Bookkeeping (read-only)
    var notionCreatedAt: Date?
    var createdAt: Date?
    var updatedAt: Date?

    /// Total length formatted as "1h 12m" or "48 min"; nil when unknown.
    var formattedLength: String? {
        guard let lengthSeconds, lengthSeconds > 0 else { return nil }
        let totalMinutes = Int((Double(lengthSeconds) / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(max(minutes, 1)) min"
    }

    /// One-line subtitle for list rows: the artist/composer (falling back to
    /// director/author), paired with the genre.
    var subtitle: String? {
        let credit = artist ?? director ?? author
        switch (credit, genre?.displayName) {
        case let (c?, g?): return "\(c) · \(g)"
        case let (c?, nil): return c
        case let (nil, g?): return g
        default: return nil
        }
    }
}
