import Foundation

/// Discover section data store. Mirrors `DataProvider` but backed by the
/// independent `discover` schema. Injected app-wide and loaded on launch.
@Observable
class DiscoverProvider {
    var albums: [Album] = []
    var isLoading = false
    var error: String?

    /// Archived albums are excluded from the fetch by default; toggle to include
    /// them (triggers a reload since the filter is applied server-side).
    var showArchived = false

    func loadAll() async {
        isLoading = true
        error = nil

        do {
            albums = try await fetchAlbums(includeArchived: showArchived)
        } catch {
            self.error = error.localizedDescription
        }

        isLoading = false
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
            archived: album.archived,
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
        await loadAll()
    }

    func createAlbum(_ insert: AlbumInsert) async throws {
        try await insertAlbum(insert)
        await loadAll()
    }

    func removeAlbum(_ album: Album) async throws {
        try await deleteAlbum(id: album.id)
        await loadAll()
    }
}
